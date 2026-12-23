import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/l10n.dart';
import '../utils/text_direction.dart';
import 'nexus_ui/nexus_ui.dart';

/// Emojis by subject. Only ones phones have had for years (Emoji 12 and
/// older), so none shows as an empty box.
const Map<String, String> kEmojiGroups = {
  'smileys':
      '😀 😃 😄 😁 😆 😅 🤣 😂 🙂 🙃 😉 😊 😇 🥰 😍 🤩 😘 😗 😚 😙 😋 😛 😜 🤪 😝 🤑 🤗 🤭 '
      '🤫 🤔 🤐 🤨 😐 😑 😶 😏 😒 🙄 😬 🤥 😌 😔 😪 🤤 😴 😷 🤒 🤕 🤢 🤮 🤧 🥵 🥶 🥴 😵 🤯 '
      '🤠 🥳 😎 🤓 🧐 😕 😟 🙁 😮 😯 😲 😳 🥺 😦 😧 😨 😰 😥 😢 😭 😱 😖 😣 😞 😓 😩 😫 🥱 '
      '😤 😡 😠 🤬 😈 💀 💩 🤡 👻 👽 🤖 😺 😸 😹 😻 😽 🙀 😿 😾 🙈 🙉 🙊',
  'people':
      '👋 🤚 🖐️ ✋ 🖖 👌 🤏 ✌️ 🤞 🤟 🤘 🤙 👈 👉 👆 👇 ☝️ 👍 👎 ✊ 👊 🤛 🤜 👏 🙌 👐 🤲 🤝 '
      '🙏 ✍️ 💅 🤳 💪 👂 👃 🧠 👀 👅 👄 👶 👦 👧 👨 👩 👴 👵 🙍 🙎 🙅 🙆 💁 🙋 🙇 🤦 🤷 👮 '
      '👷 👳 🧕 👰 🤵 👨‍🎓 👩‍🎓 👨‍🏫 👩‍🏫 👨‍💻 👩‍💻 👨‍⚕️ 👩‍⚕️ 👨‍🍳 👩‍🍳 🏃 🚶 💃 🕺 👫 👨‍👩‍👧 👨‍👩‍👧‍👦 🗣️ 👤 👥',
  'nature':
      '🐶 🐱 🐭 🐹 🐰 🦊 🐻 🐼 🐨 🐯 🦁 🐮 🐷 🐸 🐵 🐔 🐧 🐦 🐤 🦆 🦅 🦉 🐺 🐴 🦄 🐝 🦋 🐌 '
      '🐞 🐢 🐍 🐙 🐠 🐬 🐳 🦈 🐫 🐘 🐑 🐈 🐕 🌵 🎄 🌲 🌴 🌱 🌿 ☘️ 🍀 🍃 🍂 🍁 💐 🌷 🌹 🥀 '
      '🌺 🌸 🌼 🌻 🌙 🌍 ⭐ 🌟 ✨ ⚡ 🔥 🌈 ☀️ ⛅ ☁️ 🌧️ ⛈️ ❄️ ☃️ 💨 💧 💦 🌊',
  'food':
      '🍏 🍎 🍐 🍊 🍋 🍌 🍉 🍇 🍓 🍒 🍑 🥭 🍍 🥥 🥝 🍅 🍆 🥑 🥒 🌶️ 🌽 🥕 🥔 🍠 🥐 🍞 🥖 🧀 '
      '🥚 🍳 🥞 🍗 🍖 🌭 🍔 🍟 🍕 🥪 🧆 🌮 🌯 🥗 🍝 🍜 🍲 🍣 🍤 🍚 🍦 🍩 🍪 🎂 🍰 🧁 🍫 🍬 '
      '🍭 🍿 🍯 ☕ 🍵 🧃 🥤 🥛 🍽️ 🥄',
  'activities':
      '⚽ 🏀 🏈 ⚾ 🎾 🏐 🏉 🎱 🏓 🏸 🥅 ⛳ 🏹 🎣 🥊 🥋 🎽 🛹 ⛷️ 🏋️ 🤸 🤾 🧘 🏊 🚴 🏆 🥇 🥈 '
      '🥉 🏅 🎖️ 🎟️ 🎪 🎭 🎨 🎬 🎤 🎧 🎹 🥁 🎷 🎺 🎸 🎻 🎲 ♟️ 🎯 🎳 🎮 🧩 🎉 🎊 🎈 🎁 🎀',
  'travel':
      '🚗 🚕 🚌 🏎️ 🚓 🚑 🚒 🚚 🚜 🛴 🚲 🛵 🏍️ 🚨 🚆 🚇 🚄 ✈️ 🛫 🛬 🚀 🛸 🚁 ⛵ 🚤 🛳️ ⚓ ⛽ '
      '🚧 🚦 🗺️ 🗽 🗼 🏰 🏟️ 🎡 🎢 ⛲ 🏖️ 🏝️ 🏜️ ⛰️ 🏕️ 🏠 🏡 🏢 🏥 🏦 🏨 🏪 🏫 🕌 🕋 🌅 🌃 🌉',
  'objects':
      '⌚ 📱 💻 ⌨️ 🖥️ 🖨️ 🖱️ 💾 📷 📸 📹 🎥 📞 📺 📻 ⏰ ⌛ ⏳ 🔋 🔌 💡 🔦 💵 💰 💳 💎 🔧 🔨 '
      '⚙️ 🔬 🔭 💊 💉 🩺 🧬 🧪 🌡️ 🔑 🚪 🛏️ 🛒 ✉️ 📩 📧 📦 📝 📄 📊 📈 📉 📅 📌 📍 📎 📏 ✂️ '
      '📁 📚 📖 🔖 📓 ✏️ 🖊️ 🔍 🔒 🔓 🎓 🎒 👓 👑 👟 👕 👗 💍',
  'symbols':
      '❤️ 🧡 💛 💚 💙 💜 🖤 🤍 🤎 💔 ❣️ 💕 💞 💓 💗 💖 💘 💝 ✅ ❌ ❎ ⭕ 🚫 ⛔ ❗ ❓ ‼️ ⁉️ '
      '💯 ⚠️ ♻️ 🔔 🔕 🔇 🔊 📢 💬 💭 💤 ➕ ➖ ✖️ ➗ ♾️ ✔️ 🔄 ⬆️ ⬇️ ⬅️ ➡️ 🔝 🆕 🆗 🆒 🆓 🔴 '
      '🟠 🟡 🟢 🔵 🟣 ⚫ ⚪ 0️⃣ 1️⃣ 2️⃣ 3️⃣ 4️⃣ 5️⃣ 6️⃣ 7️⃣ 8️⃣ 9️⃣ 🔟 🇪🇬 🇵🇸 🇸🇦 🇦🇪 🏳️ 🏁 🚩',
};

/// Types [emoji] into [controller] where the cursor is (at the end when the
/// field was never touched), replacing a selection.
void insertEmoji(TextEditingController controller, String emoji) {
  final text = controller.text;
  final s = controller.selection;
  final start = s.isValid ? s.start.clamp(0, text.length) : text.length;
  final end = s.isValid ? s.end.clamp(0, text.length) : text.length;
  controller.value = TextEditingValue(
    text: text.replaceRange(start, end, emoji),
    selection: TextSelection.collapsed(offset: start + emoji.length),
  );
}

/// Deletes the selection or the one whole character before the cursor (a
/// family emoji is several code units but one character).
void deleteBeforeCursor(TextEditingController controller) {
  final text = controller.text;
  final s = controller.selection;
  final end = s.isValid ? s.end.clamp(0, text.length) : text.length;
  var start = s.isValid ? s.start.clamp(0, text.length) : text.length;
  if (start == end) {
    if (start == 0) return;
    start = text.substring(0, start).characters.skipLast(1).string.length;
  }
  controller.value = TextEditingValue(
    text: text.replaceRange(start, end, ''),
    selection: TextSelection.collapsed(offset: start),
  );
}

/// A grid of emojis by subject. A tap types into [controller]; the panel
/// stays open, so several can be picked, with the message so far on top.
class EmojiPicker extends StatefulWidget {
  const EmojiPicker({super.key, required this.controller, this.onSend});

  final TextEditingController controller;

  /// Sends the message typed so far; null leaves the send button out.
  final VoidCallback? onSend;

  static const recentsKey = 'recent_emojis';
  static const maxRecents = 32;

  @override
  State<EmojiPicker> createState() => _EmojiPickerState();
}

class _EmojiPickerState extends State<EmojiPicker> {
  static const _recent = 'recent';
  static final Map<String, List<String>> _groups = {
    for (final g in kEmojiGroups.entries) g.key: g.value.split(' '),
  };

  /// As they were when the panel opened: the grid must not move under the
  /// finger while several are picked.
  List<String> _recents = const [];
  List<String> _used = const [];
  String _group = 'smileys';

  @override
  void initState() {
    super.initState();
    unawaited(_loadRecents());
  }

  Future<void> _loadRecents() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getStringList(EmojiPicker.recentsKey) ?? const [];
      if (!mounted || saved.isEmpty) return;
      setState(() {
        _recents = saved;
        _used = [..._used, ...saved.where((e) => !_used.contains(e))];
        // Unless something was already chosen in the meantime.
        if (_group == 'smileys' && _used.length == saved.length) {
          _group = _recent;
        }
      });
    } catch (_) {
      // Only a shortcut: every emoji is still there.
    }
  }

  void _pick(String emoji) {
    insertEmoji(widget.controller, emoji);
    _used = [emoji, ..._used.where((e) => e != emoji)]
        .take(EmojiPicker.maxRecents)
        .toList();
    unawaited(_saveRecents(_used));
  }

  static Future<void> _saveRecents(List<String> used) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(EmojiPicker.recentsKey, used);
    } catch (_) {}
  }

  static const _icons = {
    _recent: Icons.history_rounded,
    'smileys': Icons.emoji_emotions_outlined,
    'people': Icons.emoji_people_rounded,
    'nature': Icons.eco_outlined,
    'food': Icons.restaurant_rounded,
    'activities': Icons.sports_soccer_rounded,
    'travel': Icons.directions_car_outlined,
    'objects': Icons.lightbulb_outline_rounded,
    'symbols': Icons.favorite_border_rounded,
  };

  String _name(BuildContext context, String group) {
    final l10n = context.l10n;
    return switch (group) {
      _recent => l10n.emojiRecent,
      'smileys' => l10n.emojiSmileys,
      'people' => l10n.emojiPeople,
      'nature' => l10n.emojiNature,
      'food' => l10n.emojiFood,
      'activities' => l10n.emojiActivities,
      'travel' => l10n.emojiTravel,
      'objects' => l10n.emojiObjects,
      _ => l10n.emojiSymbols,
    };
  }

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    final emojis = _group == _recent ? _recents : _groups[_group]!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _typedSoFar(p),
        SizedBox(
          height: 48,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            children: [
              for (final group in [if (_recents.isNotEmpty) _recent, ..._groups.keys])
                Semantics(
                  selected: group == _group,
                  child: IconButton(
                    key: ValueKey('emoji-group-$group'),
                    tooltip: _name(context, group),
                    style: IconButton.styleFrom(
                      minimumSize: const Size.square(48),
                      backgroundColor: group == _group ? p.soft : null,
                    ),
                    onPressed: () => setState(() => _group = group),
                    icon: Icon(
                      _icons[group],
                      color: group == _group ? p.softInk : p.ink2,
                    ),
                  ),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(20, 8, 20, 2),
          child: Text(_name(context, _group), style: NexusText.strong(p)),
        ),
        Expanded(
          child: GridView.builder(
            // Each subject starts at its top.
            key: ValueKey('emoji-grid-$_group'),
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 52,
              mainAxisExtent: 48,
            ),
            itemCount: emojis.length,
            itemBuilder: (context, i) => Semantics(
              button: true,
              child: InkResponse(
                key: ValueKey('emoji-${emojis[i]}'),
                radius: 24,
                onTap: () => _pick(emojis[i]),
                child: Center(
                  // Sized by its cell, not by the text setting.
                  child: Text(
                    emojis[i],
                    textScaler: TextScaler.noScaling,
                    style: const TextStyle(fontSize: 28),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// The message field is behind the panel: its text, a delete key and send.
  Widget _typedSoFar(NexusPalette p) {
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: widget.controller,
      builder: (context, value, _) {
        final empty = value.text.isEmpty;
        // One line, its end in view: that is where typing goes on.
        final line = value.text.replaceAll('\n', ' ');
        final field = DecoratedBox(
          decoration: BoxDecoration(
            color: p.inputFill,
            borderRadius: BorderRadius.circular(NexusRadius.full),
          ),
          child: SizedBox(
            height: 48,
            child: Row(
              children: [
                const SizedBox(width: 16),
                Expanded(
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      reverse: contentDirection(context, line) ==
                          Directionality.of(context),
                      child: Text(
                        empty ? context.l10n.message : line,
                        key: const ValueKey('emoji-typed'),
                        maxLines: 1,
                        textDirection: contentDirection(context, line),
                        style: NexusText.bodyL(p).copyWith(
                          color: empty ? p.ink3 : p.ink,
                        ),
                      ),
                    ),
                  ),
                ),
                IconButton(
                  key: const ValueKey('emoji-backspace'),
                  tooltip: context.l10n.emojiBackspace,
                  onPressed: empty
                      ? null
                      : () => deleteBeforeCursor(widget.controller),
                  icon: const Icon(Icons.backspace_outlined, size: 20),
                  color: p.ink2,
                ),
              ],
            ),
          ),
        );
        return Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(20, 0, 20, 8),
          child: widget.onSend == null
              ? field
              : Row(
                  children: [
                    Expanded(child: field),
                    const SizedBox(width: 6),
                    // The composer's own send button, which is covered.
                    IconButton.filled(
                      key: const ValueKey('emoji-send'),
                      tooltip: context.l10n.sendMessage,
                      style: IconButton.styleFrom(
                        minimumSize: const Size.square(48),
                        backgroundColor: p.primary,
                        foregroundColor: Colors.white,
                        disabledBackgroundColor: p.inputFill,
                        disabledForegroundColor: p.ink3,
                      ),
                      onPressed: value.text.trim().isEmpty
                          ? null
                          : widget.onSend,
                      icon: const Icon(Icons.send_rounded),
                    ),
                  ],
                ),
        );
      },
    );
  }
}
