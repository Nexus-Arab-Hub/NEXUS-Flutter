import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/l10n.dart';
import '../models/message_format.dart';
import '../utils/message_formatting.dart';
import 'nexus_ui/nexus_ui.dart';

/// The keyboard shortcuts of the formats: Ctrl, or Cmd on Apple devices.
/// Undo, redo, select all, copy, cut and paste are the field's own.
abstract final class FormatShortcuts {
  static bool get _apple =>
      defaultTargetPlatform == TargetPlatform.macOS ||
      defaultTargetPlatform == TargetPlatform.iOS;

  /// The format [event] asks for with the keys held now, or null.
  static TextFormat? of(KeyEvent event) {
    if (event is KeyUpEvent) return null;
    final keys = HardwareKeyboard.instance;
    // Ctrl+Alt is AltGr, which types characters.
    if (keys.isAltPressed ||
        keys.isMetaPressed != _apple ||
        keys.isControlPressed == _apple) {
      return null;
    }
    return switch ((_letter(event), keys.isShiftPressed)) {
      ('b', false) => TextFormat.bold,
      ('i', false) => TextFormat.italic,
      ('u', false) => TextFormat.underline,
      ('x', true) => TextFormat.strikethrough,
      ('c', true) => TextFormat.code,
      _ => null,
    };
  }

  /// The Latin letter of the key. With an Arabic layout the key names an
  /// Arabic letter, so its place on the keyboard is used.
  static String? _letter(KeyEvent event) {
    final label = event.logicalKey.keyLabel.toLowerCase();
    if (label.length == 1 && label.compareTo('a') >= 0 && label.compareTo('z') <= 0) {
      return label;
    }
    return switch (event.physicalKey) {
      PhysicalKeyboardKey.keyB => 'b',
      PhysicalKeyboardKey.keyI => 'i',
      PhysicalKeyboardKey.keyU => 'u',
      PhysicalKeyboardKey.keyX => 'x',
      PhysicalKeyboardKey.keyC => 'c',
      _ => null,
    };
  }

  static String? labelOf(TextFormat format) {
    final keys = switch (format) {
      TextFormat.bold => 'B',
      TextFormat.italic => 'I',
      TextFormat.underline => 'U',
      TextFormat.strikethrough => 'Shift+X',
      TextFormat.code => 'Shift+C',
      _ => null,
    };
    return keys == null ? null : '${_apple ? 'Cmd' : 'Ctrl'}+$keys';
  }
}

/// The formats, in a row above the field. The ones on at the cursor are lit.
class ComposerFormatBar extends StatelessWidget {
  const ComposerFormatBar({
    super.key,
    required this.value,
    required this.onFormat,
    required this.onClose,
  });

  final TextEditingValue value;
  final ValueChanged<TextFormat> onFormat;
  final VoidCallback onClose;

  static IconData _icon(TextFormat format) => switch (format) {
    TextFormat.bold => Icons.format_bold_rounded,
    TextFormat.italic => Icons.format_italic_rounded,
    TextFormat.underline => Icons.format_underlined_rounded,
    TextFormat.strikethrough => Icons.format_strikethrough_rounded,
    TextFormat.code => Icons.code_rounded,
    TextFormat.codeBlock => Icons.data_object_rounded,
    TextFormat.bulletList => Icons.format_list_bulleted_rounded,
    TextFormat.numberedList => Icons.format_list_numbered_rounded,
    TextFormat.quote => Icons.format_quote_rounded,
  };

  static String _name(AppLocalizations l10n, TextFormat format) =>
      switch (format) {
        TextFormat.bold => l10n.formatBold,
        TextFormat.italic => l10n.formatItalic,
        TextFormat.underline => l10n.formatUnderline,
        TextFormat.strikethrough => l10n.formatStrikethrough,
        TextFormat.code => l10n.formatCode,
        TextFormat.codeBlock => l10n.formatCodeBlock,
        TextFormat.bulletList => l10n.formatBulletedList,
        TextFormat.numberedList => l10n.formatNumberedList,
        TextFormat.quote => l10n.formatQuote,
      };

  /// Shortcuts are named only where there is a keyboard to press them on.
  static bool get _hasKeyboard => switch (defaultTargetPlatform) {
    TargetPlatform.windows ||
    TargetPlatform.linux ||
    TargetPlatform.macOS => true,
    _ => false,
  };

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    final l10n = context.l10n;
    final active = activeFormats(value);
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Material(
        color: Color.alphaBlend(p.soft, p.ground),
        borderRadius: BorderRadius.circular(NexusRadius.lg),
        clipBehavior: Clip.antiAlias,
        child: Row(
          children: [
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final format in TextFormat.values)
                      _button(p, l10n, format, active.contains(format)),
                  ],
                ),
              ),
            ),
            IconButton(
              onPressed: onClose,
              tooltip: l10n.closeTextFormatting,
              style: IconButton.styleFrom(minimumSize: const Size.square(48)),
              icon: Icon(Icons.close_rounded, size: 18, color: p.ink2),
            ),
          ],
        ),
      ),
    );
  }

  Widget _button(
    NexusPalette p,
    AppLocalizations l10n,
    TextFormat format,
    bool on,
  ) {
    final keys = _hasKeyboard ? FormatShortcuts.labelOf(format) : null;
    final name = _name(l10n, format);
    return Semantics(
      toggled: on,
      child: IconButton(
        key: ValueKey('format-${format.name}'),
        // Isolated, so that "Ctrl+B" reads the same in Arabic.
        tooltip: keys == null ? name : '$name (\u2066$keys\u2069)',
        isSelected: on,
        onPressed: () => onFormat(format),
        style: IconButton.styleFrom(
          minimumSize: const Size.square(48),
          foregroundColor: on ? Colors.white : p.ink2,
          backgroundColor: on ? p.primary : Colors.transparent,
        ),
        icon: Icon(_icon(format), size: 21),
      ),
    );
  }
}
