import 'package:flutter/widgets.dart';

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

    double offset;
    if (step == 0 || first == null || last == null) {
      final averageExtent =
          (position.maxScrollExtent + viewport) / itemCount;
      offset = index * averageExtent - viewport * alignment;
    } else if (index < first) {
      offset = position.pixels - viewport * 0.9;
    } else if (index > last) {
      offset = position.pixels + viewport * 0.9;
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
