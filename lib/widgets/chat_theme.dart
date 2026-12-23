import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'nexus_ui/nexus_ui.dart';
import '../l10n/l10n.dart';
import '../utils/text_direction.dart';

/// The device-wide appearance used in conversations.
class ChatTheme {
  const ChatTheme(this.name, this.colors);

  final String name;

  /// Light → deep. My bubbles use the last two.
  final List<Color> colors;

  Color get main => colors[1];
}

const List<ChatTheme> kChatThemes = [
  ChatTheme('Maroon', [Color(0xFFD05A74), Color(0xFFA3283D), Color(0xFF7A1426)]),
  ChatTheme('Berry', [Color(0xFFFF7EA0), Color(0xFFE0466A), Color(0xFF8A1E3A)]),
  ChatTheme('Ocean', [Color(0xFF8FB4FF), Color(0xFF5B8DEF), Color(0xFF2B4C9B)]),
  ChatTheme('Sunset', [Color(0xFFFFB36B), Color(0xFFFF7A59), Color(0xFFC2410C)]),
  ChatTheme('Mint', [Color(0xFF6FD3A4), Color(0xFF2F9E6B), Color(0xFF1B5E40)]),
  ChatTheme('Grape', [Color(0xFFB79BFF), Color(0xFF8E5BEF), Color(0xFF4A2A8F)]),
  ChatTheme('Lagoon', [Color(0xFF6FE0DA), Color(0xFF1FB5B0), Color(0xFF0E6764)]),
  ChatTheme('Honey', [Color(0xFFFFC56B), Color(0xFFF2A93B), Color(0xFFB45309)]),
  ChatTheme('Slate', [Color(0xFF8AA4C2), Color(0xFF4F6D8F), Color(0xFF233547)]),
  ChatTheme('Magenta', [Color(0xFFF0ABFC), Color(0xFFC026D3), Color(0xFF701A75)]),
];

/// The palette's name in the user's language ([ChatTheme.name] stays the
/// stable English id).
String chatThemeLabel(BuildContext context, int index) {
  final l = context.l10n;
  return switch (index) {
    0 => l.chatThemeMaroon,
    1 => l.chatThemeBerry,
    2 => l.chatThemeOcean,
    3 => l.chatThemeSunset,
    4 => l.chatThemeMint,
    5 => l.chatThemeGrape,
    6 => l.chatThemeLagoon,
    7 => l.chatThemeHoney,
    8 => l.chatThemeSlate,
    9 => l.chatThemeMagenta,
    _ => kChatThemes[index % kChatThemes.length].name,
  };
}

/// The calm chat palette shared by the Chats list and the conversation:
/// a soft paper canvas, white bubbles for others, a light tint of the
/// chosen colour (with dark text) for mine. Nothing saturated covers large
/// areas; the strong colour is kept for small accents (counts, send).
class ChatColors {
  const ChatColors._();

  /// The conversation background. Dark values are the app's warm neutrals
  /// (night ground / glass), not the cool blue-greys used before (N8).
  static Color canvas(NexusPalette p) =>
      p.isDark ? const Color(0xFF140E0F) : const Color(0xFFECEEF2);

  /// Header and composer bars.
  static Color bar(NexusPalette p) =>
      p.isDark ? const Color(0xFF1B1415) : Colors.white;

  static Color barLine(NexusPalette p) =>
      p.isDark ? const Color(0xFF3A2E30) : const Color(0xFFCBD0D7);

  static Color received(NexusPalette p) =>
      p.isDark ? const Color(0xFF2A2023) : Colors.white;

  /// My bubble for theme colour [main] (null = the app's maroon).
  static Color sent(NexusPalette p, [Color? main]) {
    final base = main ?? const Color(0xFFA3283D);
    return p.isDark
        ? Color.alphaBlend(base.withValues(alpha: .34), const Color(0xFF1F1719))
        : Color.alphaBlend(base.withValues(alpha: .13), Colors.white);
  }

  /// Text on either bubble.
  static Color text(NexusPalette p) =>
      p.isDark ? const Color(0xFFECEDEF) : const Color(0xFF1B1D21);

  static Color muted(NexusPalette p) =>
      p.isDark ? const Color(0xFFA5A8AF) : const Color(0xFF5F636A);

  /// Small strong accents: unread count, links, reply bar, send.
  static Color accent(NexusPalette p) =>
      p.isDark ? const Color(0xFFF08AA0) : const Color(0xFF8E1B30);

  static Color selectedRow(NexusPalette p) => p.isDark
      ? Colors.white.withValues(alpha: .07)
      : const Color(0xFF7A1426).withValues(alpha: .07);
}

/// Persists one appearance preference for the app's conversations.
class ChatThemeStore {
  ChatThemeStore._();

  static const _prefsKey = 'nexus_chat_theme';
  static final selected = ValueNotifier<int>(0);
  static Future<void>? _loading;

  static Future<void> ensureLoaded() => _loading ??= _load();

  /// Tests only: forget the loaded preference (and a load started in an
  /// earlier test's fake clock, which would otherwise never finish).
  @visibleForTesting
  static void resetForTesting() {
    _loading = null;
    selected.value = 0;
  }

  static Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      selected.value = (prefs.getInt(_prefsKey) ?? 0).clamp(0, kChatThemes.length - 1);
    } catch (_) {
      // The default appearance can be used without local preferences.
    }
  }

  static Future<void> pick(int index) async {
    await ensureLoaded();
    selected.value = index.clamp(0, kChatThemes.length - 1);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_prefsKey, selected.value);
    } catch (_) {
      // Keep the selection for the current session.
    }
  }
}

/// The two colours of my chat bubbles for theme [index]: what the bubble
/// draws (it adds its own opacity) and what Profile's swatch shows. Maroon
/// (0) keeps the app's original light and dark tones.
List<Color> chatBubbleColors(int index, {required bool dark}) {
  if (index <= 0 || index >= kChatThemes.length) {
    return dark
        ? const [Color(0xFFCF4561), Color(0xFFB8304A)]
        : const [Color(0xFFA3283D), Color(0xFF7A1426)];
  }
  final theme = kChatThemes[index];
  return [theme.colors[1], theme.colors.last];
}

/// What the chat screen passes to my bubbles for theme [index]: null keeps
/// the bubble's own Maroon light/dark tones.
List<Color>? chatBubbleThemeColors(int index) =>
    index <= 0 || index >= kChatThemes.length ? null : kChatThemes[index].colors;

/// Profile's chat bubble colour setting: one compact row showing the colour
/// in use. Tapping it opens the full chooser; choosing a colour closes it.
class ChatThemePicker extends StatefulWidget {
  const ChatThemePicker({super.key, this.initiallyExpanded = false});

  final bool initiallyExpanded;

  static const rowKey = ValueKey('chat-bubble-color-row');
  static const swatchKey = ValueKey('chat-bubble-color-swatch');

  @override
  State<ChatThemePicker> createState() => _ChatThemePickerState();
}

class _ChatThemePickerState extends State<ChatThemePicker> {
  late bool _expanded = widget.initiallyExpanded;

  @override
  void initState() {
    super.initState();
    unawaited(ChatThemeStore.ensureLoaded());
  }

  void _choose(int index) {
    unawaited(ChatThemeStore.pick(index));
    setState(() => _expanded = false);
  }

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    return ValueListenableBuilder<int>(
      valueListenable: ChatThemeStore.selected,
      builder: (context, selected, _) {
        final current = selected.clamp(0, kChatThemes.length - 1);
        return GlassSurface(
          flatInGroup: true,
          radius: 24,
          padding: EdgeInsets.zero,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildRow(p, current),
              AnimatedSize(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                alignment: Alignment.topCenter,
                child: _expanded
                    ? _buildChooser(p, current)
                    : const SizedBox(width: double.infinity),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildRow(NexusPalette p, int current) {
    final colors = chatBubbleColors(current, dark: p.isDark);
    return Semantics(
      button: true,
      expanded: _expanded,
      label: context.l10n.chatBubbleColorIs(chatThemeLabel(context, current)),
      excludeSemantics: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          key: ChatThemePicker.rowKey,
          borderRadius: BorderRadius.circular(NexusRadius.lg),
          onTap: () => setState(() => _expanded = !_expanded),
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 14, 14, 14),
            child: Row(
              children: [
                // A small "my message" bubble in the colours chats use.
                AnimatedContainer(
                  key: ChatThemePicker.swatchKey,
                  duration: const Duration(milliseconds: 220),
                  width: 34,
                  height: 26,
                  decoration: BoxDecoration(
                    borderRadius: const BorderRadius.only(
                      topLeft: Radius.circular(NexusRadius.md),
                      topRight: Radius.circular(NexusRadius.md),
                      bottomLeft: Radius.circular(NexusRadius.md),
                      bottomRight: Radius.circular(NexusRadius.xs),
                    ),
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: colors,
                    ),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: .25),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(context.l10n.chatBubbleColor, style: NexusText.strong(p)),
                      const SizedBox(height: 2),
                      Text(chatThemeLabel(context, current), style: NexusText.cap(p)),
                    ],
                  ),
                ),
                AnimatedRotation(
                  turns: _expanded ? .5 : 0,
                  duration: const Duration(milliseconds: 220),
                  child: Icon(Icons.expand_more_rounded, color: p.softInk),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildChooser(NexusPalette p, int selected) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            context.l10n.yourMessageBubblesInAllChats,
            style: NexusText.cap(p),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (var i = 0; i < kChatThemes.length; i++)
                Semantics(
                  button: true,
                  selected: i == selected,
                  label: context.l10n.chatThemeOption(chatThemeLabel(context, i)),
                  child: PressScale(
                    pressedScale: .88,
                    child: GestureDetector(
                      key: ValueKey('chat-theme-$i'),
                      onTap: () => _choose(i),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 220),
                        width: 48,
                        height: 48,
                        padding: const EdgeInsets.all(3),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: i == selected ? p.ink : Colors.transparent,
                            width: 2,
                          ),
                        ),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: kChatThemes[i].colors,
                            ),
                          ),
                          child: i == selected
                              ? const Icon(
                                  Icons.check_rounded,
                                  size: 18,
                                  color: Colors.white,
                                )
                              : null,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Chat streak 🔥: how many days in a row this conversation had messages.
/// Counted from the messages on this device and remembered here so the
/// Chats list can show it too. Grows by one each day you keep chatting and
/// resets when a whole day passes with no message.
class ChatStreakStore {
  ChatStreakStore._();

  static const String _prefsKey = 'nexus_chat_streaks';

  /// conversationId → (count, last day with a message as yyyymmdd).
  static final Map<String, (int, int)> _streaks = {};
  static bool _loaded = false;
  static Future<void>? _loading;

  static final ValueNotifier<int> version = ValueNotifier(0);

  static int _dayKey(DateTime d) => _keyOf(_dayOf(d));

  static int _keyOf(DateTime day) =>
      day.year * 10000 + day.month * 100 + day.day;

  /// The local calendar day of [d], held as a UTC date: every step between
  /// those is exactly 24 hours, while a local day has 23 or 25 when the
  /// clocks change and stepping back from it skips or repeats a day.
  static DateTime _dayOf(DateTime d) {
    final l = d.toLocal();
    return DateTime.utc(l.year, l.month, l.day);
  }

  static DateTime _fromKey(int k) =>
      DateTime.utc(k ~/ 10000, (k ~/ 100) % 100, k % 100);

  static Future<void> ensureLoaded() {
    if (_loaded) return Future.value();
    return _loading ??= () async {
      try {
        final prefs = await SharedPreferences.getInstance();
        for (final e in prefs.getStringList(_prefsKey) ?? const <String>[]) {
          final parts = e.split('=');
          if (parts.length != 2) continue;
          final v = parts[1].split(':');
          if (v.length != 2) continue;
          final count = int.tryParse(v[0]);
          final last = int.tryParse(v[1]);
          if (count != null && last != null) {
            _streaks[parts[0]] = (count, last);
          }
        }
      } catch (_) {}
      _loaded = true;
      version.value++;
    }();
  }

  /// Current streak (0 when it has expired: no message today or yesterday).
  static int streakFor(
    String conversationId, {
    @visibleForTesting DateTime? now,
  }) {
    if (!_loaded) unawaited(ensureLoaded());
    final s = _streaks[conversationId];
    if (s == null) return 0;
    final today = _dayOf(now ?? DateTime.now());
    final gap = today.difference(_fromKey(s.$2)).inDays;
    return gap <= 1 ? s.$1 : 0;
  }

  /// Recomputes the streak from the message dates of a conversation.
  /// Keeps a longer remembered streak when older messages aren't loaded.
  static void update(
    String conversationId,
    Iterable<DateTime> messageDates, {
    @visibleForTesting DateTime? now,
  }) {
    final days = <int>{for (final d in messageDates) _dayKey(d)};
    if (days.isEmpty) return;

    var cursor = _dayOf(now ?? DateTime.now());
    if (!days.contains(_keyOf(cursor))) {
      cursor = cursor.subtract(const Duration(days: 1));
      if (!days.contains(_keyOf(cursor))) {
        _store(conversationId, 0, _keyOf(cursor));
        return;
      }
    }
    final lastDay = _keyOf(cursor);
    var count = 0;
    var oldestCounted = cursor;
    while (days.contains(_keyOf(cursor))) {
      count++;
      oldestCounted = cursor;
      cursor = cursor.subtract(const Duration(days: 1));
    }

    // History may be paged: if the remembered streak reached the oldest day
    // we counted, continue it instead of restarting.
    final previous = _streaks[conversationId];
    if (previous != null) {
      final prevLast = _fromKey(previous.$2);
      final prevFirst = prevLast.subtract(Duration(days: previous.$1 - 1));
      if (!prevFirst.isAfter(oldestCounted) &&
          !prevLast.isBefore(oldestCounted.subtract(const Duration(days: 1)))) {
        final merged = _fromKey(lastDay).difference(prevFirst).inDays + 1;
        if (merged > count) count = merged;
      }
    }
    _store(conversationId, count, lastDay);
  }

  static void _store(String id, int count, int lastDay) {
    final old = _streaks[id];
    if (old != null && old.$1 == count && old.$2 == lastDay) return;
    _streaks[id] = (count, lastDay);
    version.value++;
    unawaited(() async {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setStringList(
          _prefsKey,
          [for (final e in _streaks.entries) '${e.key}=${e.value.$1}:${e.value.$2}'],
        );
      } catch (_) {}
    }());
  }
}

/// "🔥 5" pill shown next to a chat name (hidden under 2 days).
class ChatStreakBadge extends StatelessWidget {
  const ChatStreakBadge({
    super.key,
    required this.conversationId,
    this.compact = false,
  });

  final String conversationId;
  final bool compact;

  static String _label(int days) => '🔥 $days';

  static TextStyle _style(bool compact) => TextStyle(
    fontSize: compact ? 11 : 12,
    fontWeight: FontWeight.w700,
  );

  /// How wide the compact pill is, with its margin; 0 when it is hidden.
  static double compactWidth(BuildContext context, String conversationId) {
    final n = ChatStreakStore.streakFor(conversationId);
    if (n < 2) return 0;
    return singleLineWidth(context, _label(n), _style(true)) + 12 + 6;
  }

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    return ValueListenableBuilder<int>(
      valueListenable: ChatStreakStore.version,
      builder: (context, _, _) {
        final n = ChatStreakStore.streakFor(conversationId);
        if (n < 2) return const SizedBox.shrink();
        return Container(
          margin: const EdgeInsetsDirectional.only(start: 6),
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 6 : 8,
            vertical: compact ? 1 : 2,
          ),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(NexusRadius.full),
            gradient: LinearGradient(
              colors: p.isDark
                  ? const [Color(0x33FF7A59), Color(0x33F2A93B)]
                  : const [Color(0xFFFFE4DA), Color(0xFFFCEFD6)],
            ),
          ),
          child: Text(
            _label(n),
            style: _style(compact).copyWith(
              color: p.isDark ? const Color(0xFFFFC2B0) : const Color(0xFF5A1F0E),
            ),
          ),
        );
      },
    );
  }
}
