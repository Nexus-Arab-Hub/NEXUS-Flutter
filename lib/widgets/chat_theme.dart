import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'nexus_ui/nexus_ui.dart';

/// A chat colour theme: the gradient used for MY bubbles (and accents) in
/// one conversation. Chosen in Conversation info, remembered on this device
/// only — nothing is sent to the server.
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

/// Remembers the theme picked for each conversation (device only).
class ChatThemeStore {
  ChatThemeStore._();

  static const String _prefsKey = 'nexus_chat_themes';
  static final Map<String, int> _picked = {};
  static bool _loaded = false;
  static Future<void>? _loading;

  /// Bumps whenever a theme changes or the saved choices finish loading.
  static final ValueNotifier<int> version = ValueNotifier(0);

  static Future<void> ensureLoaded() {
    if (_loaded) return Future.value();
    return _loading ??= () async {
      try {
        final prefs = await SharedPreferences.getInstance();
        for (final entry in prefs.getStringList(_prefsKey) ?? const <String>[]) {
          final i = entry.lastIndexOf('=');
          if (i <= 0) continue;
          final idx = int.tryParse(entry.substring(i + 1));
          if (idx != null) _picked[entry.substring(0, i)] = idx;
        }
      } catch (_) {
        // Preferences unavailable (tests): default theme only.
      }
      _loaded = true;
      version.value++;
    }();
  }

  static ChatTheme themeFor(String conversationId) {
    if (!_loaded) unawaited(ensureLoaded());
    final idx = _picked[conversationId] ?? 0;
    return kChatThemes[idx.clamp(0, kChatThemes.length - 1)];
  }

  static int indexFor(String conversationId) => _picked[conversationId] ?? 0;

  static Future<void> pick(String conversationId, int index) async {
    await ensureLoaded();
    _picked[conversationId] = index;
    version.value++;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(
        _prefsKey,
        [for (final e in _picked.entries) '${e.key}=${e.value}'],
      );
    } catch (_) {}
  }
}

/// Row of colour swatches to pick the chat theme (Conversation info).
class ChatThemePicker extends StatelessWidget {
  const ChatThemePicker({super.key, required this.conversationId});

  final String conversationId;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    return ValueListenableBuilder<int>(
      valueListenable: ChatThemeStore.version,
      builder: (context, _, _) {
        final selected = ChatThemeStore.indexFor(conversationId);
        return GlassSurface(
          radius: 24,
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Chat theme',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        color: p.ink,
                      ),
                    ),
                  ),
                  Text(
                    kChatThemes[selected.clamp(0, kChatThemes.length - 1)]
                        .name,
                    style: NexusText.cap(p),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                'Only you see this colour, on this device.',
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
                      label: '${kChatThemes[i].name} theme',
                      child: PressScale(
                        pressedScale: .88,
                        child: GestureDetector(
                          onTap: () => ChatThemeStore.pick(conversationId, i),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 220),
                            width: 40,
                            height: 40,
                            padding: const EdgeInsets.all(3),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: i == selected
                                    ? p.ink
                                    : Colors.transparent,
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
      },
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

  static int _dayKey(DateTime d) {
    final l = d.toLocal();
    return l.year * 10000 + l.month * 100 + l.day;
  }

  static DateTime _fromKey(int k) =>
      DateTime(k ~/ 10000, (k ~/ 100) % 100, k % 100);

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
  static int streakFor(String conversationId) {
    if (!_loaded) unawaited(ensureLoaded());
    final s = _streaks[conversationId];
    if (s == null) return 0;
    final today = DateTime.now();
    final todayDay = DateTime(today.year, today.month, today.day);
    final gap = todayDay.difference(_fromKey(s.$2)).inDays;
    return gap <= 1 ? s.$1 : 0;
  }

  /// Recomputes the streak from the message dates of a conversation.
  /// Keeps a longer remembered streak when older messages aren't loaded.
  static void update(String conversationId, Iterable<DateTime> messageDates) {
    final days = <int>{for (final d in messageDates) _dayKey(d)};
    if (days.isEmpty) return;

    final now = DateTime.now();
    var cursor = DateTime(now.year, now.month, now.day);
    if (!days.contains(_dayKey(cursor))) {
      cursor = cursor.subtract(const Duration(days: 1));
      if (!days.contains(_dayKey(cursor))) {
        _store(conversationId, 0, _dayKey(cursor));
        return;
      }
    }
    final lastDay = _dayKey(cursor);
    var count = 0;
    var oldestCounted = cursor;
    while (days.contains(_dayKey(cursor))) {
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

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    return ValueListenableBuilder<int>(
      valueListenable: ChatStreakStore.version,
      builder: (context, _, _) {
        final n = ChatStreakStore.streakFor(conversationId);
        if (n < 2) return const SizedBox.shrink();
        return Container(
          margin: const EdgeInsets.only(left: 6),
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 6 : 8,
            vertical: compact ? 1 : 2,
          ),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            gradient: LinearGradient(
              colors: p.isDark
                  ? const [Color(0x33FF7A59), Color(0x33F2A93B)]
                  : const [Color(0xFFFFE4DA), Color(0xFFFCEFD6)],
            ),
          ),
          child: Text(
            '🔥 $n',
            style: TextStyle(
              fontSize: compact ? 11 : 12,
              fontWeight: FontWeight.w800,
              color: p.isDark ? const Color(0xFFFFC2B0) : const Color(0xFF5A1F0E),
            ),
          ),
        );
      },
    );
  }
}
