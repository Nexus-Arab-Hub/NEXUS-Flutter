import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../models/chat_models.dart';

/// In-chat search results and the active match, WhatsApp style.
///
/// Matches are cached per (query, message list) and recomputed only when
/// either changes; the chat replaces its message list on every update, so
/// list identity is the change signal. The active match is tracked by
/// message id, so it survives re-sorting, older messages being inserted and
/// new matches arriving. If it disappears (deleted), the match now at its
/// old position takes over.
class ChatSearchState {
  String _query = '';
  List<ChatMessage>? _source;
  List<ChatMessage> _matches = const [];
  String? _activeLocalId;
  int _activeIndex = -1;

  /// The query the results are for (trimmed).
  String get query => _query;

  bool get hasQuery => _query.isNotEmpty;

  /// Starts a new search: selects the newest match, or none.
  void setQuery(String query, List<ChatMessage> messages) {
    _query = query.trim();
    _recompute(messages);
    _select(initialSearchMatchIndex(_matches.length));
  }

  /// Clears the query and results.
  void clear() {
    _query = '';
    _source = null;
    _matches = const [];
    _select(-1);
  }

  /// Matches for [messages] (oldest first), recomputed only if they changed.
  List<ChatMessage> matchesFor(List<ChatMessage> messages) {
    if (!identical(messages, _source)) {
      _recompute(messages);
      _reattachActive();
    }
    return _matches;
  }

  /// Index of the active match in [matchesFor], or -1.
  int activeIndexFor(List<ChatMessage> messages) {
    matchesFor(messages);
    return _activeIndex;
  }

  /// The active match's message id, or null.
  String? activeLocalIdFor(List<ChatMessage> messages) {
    matchesFor(messages);
    return _activeLocalId;
  }

  bool canStepOlder(List<ChatMessage> messages) =>
      canStepToOlderMatch(activeIndexFor(messages), _matches.length);

  bool canStepNewer(List<ChatMessage> messages) =>
      canStepToNewerMatch(activeIndexFor(messages), _matches.length);

  /// Moves to the older (-1) or newer (+1) match; false at either end.
  bool step(int delta, List<ChatMessage> messages) {
    final next = stepSearchMatchIndex(
      activeIndexFor(messages),
      delta,
      _matches.length,
    );
    if (next == null) return false;
    _select(next);
    return true;
  }

  void _recompute(List<ChatMessage> messages) {
    _source = messages;
    _matches = _query.isEmpty
        ? const []
        : [for (final m in messages) if (m.matchesQuery(_query)) m];
  }

  void _reattachActive() {
    final id = _activeLocalId;
    if (id == null || _matches.isEmpty) {
      _select(_matches.isEmpty ? -1 : initialSearchMatchIndex(_matches.length));
      return;
    }
    final found = _matches.indexWhere((m) => m.localId == id);
    if (found != -1) {
      _activeIndex = found;
      return;
    }
    // The active message is gone: take the match now at its old position.
    _select(_activeIndex.clamp(0, _matches.length - 1).toInt());
  }

  void _select(int index) {
    if (index < 0 || index >= _matches.length) {
      _activeIndex = -1;
      _activeLocalId = null;
    } else {
      _activeIndex = index;
      _activeLocalId = _matches[index].localId;
    }
  }
}

// In-chat search navigation, WhatsApp style. Matches are in chat order
// (index 0 = oldest, at the top), so:
//  * a new search starts on the NEWEST match, nearest to where the user is;
//  * "up" steps to older matches, "down" to newer ones;
//  * there is no wrap-around: the arrow at either end is disabled.

/// Match to show first for [matchCount] matches: the newest one.
int initialSearchMatchIndex(int matchCount) =>
    matchCount <= 0 ? 0 : matchCount - 1;

/// Whether an older match exists before [current].
bool canStepToOlderMatch(int current, int matchCount) =>
    matchCount > 0 && current > 0;

/// Whether a newer match exists after [current].
bool canStepToNewerMatch(int current, int matchCount) =>
    matchCount > 0 && current < matchCount - 1;

/// [current] moved by [delta] (-1 = older, +1 = newer), or null at the end.
int? stepSearchMatchIndex(int current, int delta, int matchCount) {
  if (matchCount <= 0) return null;
  final next = current + delta;
  if (next < 0 || next >= matchCount) return null;
  return next;
}

/// Scrolls a lazily built list until item [index] is laid out, then brings
/// it into view at [alignment] (0 = top of the viewport, 1 = bottom).
///
/// An off-screen item of a `ListView.builder` has no context, so
/// `Scrollable.ensureVisible` alone can't reach it. This jumps to an estimate
/// based on the list's real average item height, then walks a viewport at a
/// time toward the item until it is built. Returns false if it never was,
/// or if [isCurrent] reports that a newer request has superseded this one.
Future<bool> revealListItem({
  required ScrollController controller,
  required int index,
  required int itemCount,
  required BuildContext? Function(int index) contextOf,
  double alignment = 0.35,
  Duration duration = const Duration(milliseconds: 260),
  int maxSteps = 40,
  bool Function()? isCurrent,
}) async {
  if (index < 0 || index >= itemCount) return false;

  for (var step = 0; step < maxSteps; step++) {
    if (isCurrent != null && !isCurrent()) return false;
    final target = contextOf(index);
    if (target != null && target.mounted) {
      await Scrollable.ensureVisible(
        target,
        alignment: alignment,
        duration: duration,
        curve: Curves.easeOutCubic,
      );
      return true;
    }
    if (!controller.hasClients) return false;

    final position = controller.position;
    final viewport = position.viewportDimension;

    // Which items are currently built (on screen or in the cache extent)?
    int? first;
    int? last;
    for (var i = 0; i < itemCount; i++) {
      if (contextOf(i) != null) {
        first ??= i;
        last = i;
      }
    }

    // Aim from the real position and average height of the built items, so
    // each jump corrects the previous estimate instead of crawling.
    final firstTop = first == null ? null : _scrollOffsetOf(contextOf(first));
    final lastTop = last == null ? null : _scrollOffsetOf(contextOf(last));
    final lastHeight = last == null ? null : _heightOf(contextOf(last));

    double offset;
    if (first == null ||
        last == null ||
        firstTop == null ||
        lastTop == null ||
        lastHeight == null) {
      final averageExtent =
          (position.maxScrollExtent + viewport) / itemCount;
      offset = index * averageExtent - viewport * alignment;
    } else if (index < first || index > last) {
      final builtCount = last - first + 1;
      final averageExtent = builtCount > 1
          ? (lastTop + lastHeight - firstTop) / builtCount
          : lastHeight;
      final estimatedTop = index < first
          ? firstTop - (first - index) * averageExtent
          : lastTop + (index - last) * averageExtent;
      offset = estimatedTop - viewport * alignment;
    } else {
      // Inside the built range but without a context: let a frame pass.
      offset = position.pixels;
    }

    final clamped = offset
        .clamp(position.minScrollExtent, position.maxScrollExtent)
        .toDouble();
    final stuck = clamped == position.pixels && step > 0;
    controller.jumpTo(clamped);
    await WidgetsBinding.instance.endOfFrame;
    if (stuck && contextOf(index) == null) return false;
  }
  return false;
}

/// Scroll offset at which the item for [context] starts, or null.
double? _scrollOffsetOf(BuildContext? context) {
  final box = context?.findRenderObject();
  if (box == null || !box.attached) return null;
  final viewport = RenderAbstractViewport.maybeOf(box);
  if (viewport == null) return null;
  return viewport.getOffsetToReveal(box, 0).offset;
}

double? _heightOf(BuildContext? context) {
  final box = context?.findRenderObject();
  return box is RenderBox && box.hasSize ? box.size.height : null;
}
