import 'package:flutter/material.dart';

import '../../core/theme/app_typography.dart';
import '../../l10n/l10n.dart';
import '../../utils/date_formatting.dart';
import '../../utils/text_direction.dart';
import 'nexus_glass.dart';
import 'nexus_kit.dart';
import 'nexus_palette.dart';
import 'nexus_tokens.dart';

// =============================================================================
// Round 7 building blocks (docs/ux-redesign): workspace tints, the date
// stamp, grouped lists. Visual only: they take values and callbacks.
// =============================================================================

/// A workspace's identity colour: a soft fill and its ink, light and dark.
@immutable
class NexusWorkspaceTint {
  const NexusWorkspaceTint(
    this.name,
    this.light,
    this.lightInk,
    this.dark,
    this.darkInk,
  );

  final String name;
  final Color light;
  final Color lightInk;
  final Color dark;
  final Color darkInk;

  Color fill(NexusPalette p) => p.isDark ? dark : light;
  Color ink(NexusPalette p) => p.isDark ? darkInk : lightInk;

  /// A small solid dot in the workspace's colour (lists, Home rows).
  Color dot(NexusPalette p) =>
      Color.lerp(fill(p), ink(p), p.isDark ? .85 : .6)!;
}

/// Eight muted tones, all softer than the burgundy brand. Each ink is at
/// least 6.5:1 on its fill. Shown only on monogram tiles and small dots,
/// never as a banner or a whole card.
const List<NexusWorkspaceTint> nexusWorkspaceTints = [
  NexusWorkspaceTint(
    'rose',
    Color(0xFFF7E4E7),
    Color(0xFF7A2333),
    Color(0xFF3B1C21),
    Color(0xFFF3B9C3),
  ),
  NexusWorkspaceTint(
    'clay',
    Color(0xFFF7E6DE),
    Color(0xFF7C3A1E),
    Color(0xFF3A2219),
    Color(0xFFF1BFA6),
  ),
  NexusWorkspaceTint(
    'ochre',
    Color(0xFFF5EBD6),
    Color(0xFF6B4E12),
    Color(0xFF352A15),
    Color(0xFFE6C98C),
  ),
  NexusWorkspaceTint(
    'olive',
    Color(0xFFE9EEDB),
    Color(0xFF45541C),
    Color(0xFF252B18),
    Color(0xFFC3D39A),
  ),
  NexusWorkspaceTint(
    'teal',
    Color(0xFFDDEFEC),
    Color(0xFF1D5A52),
    Color(0xFF16302C),
    Color(0xFF9DD6CC),
  ),
  NexusWorkspaceTint(
    'slate',
    Color(0xFFE2EAF2),
    Color(0xFF2C4D6E),
    Color(0xFF1A2633),
    Color(0xFFABC6E2),
  ),
  NexusWorkspaceTint(
    'indigo',
    Color(0xFFE6E5F5),
    Color(0xFF3E3F86),
    Color(0xFF211F38),
    Color(0xFFC2C1F0),
  ),
  NexusWorkspaceTint(
    'plum',
    Color(0xFFF0E3F0),
    Color(0xFF653066),
    Color(0xFF2F1C30),
    Color(0xFFDDB4DE),
  ),
];

/// The same tint for the same workspace everywhere (stable hash of [key],
/// usually the workspace id).
NexusWorkspaceTint nexusWorkspaceTint(String key) {
  var h = 0;
  for (final c in key.codeUnits) {
    h = (h * 31 + c) & 0x7fffffff;
  }
  return nexusWorkspaceTints[h % nexusWorkspaceTints.length];
}

/// Up to two letters for a monogram: the first letters of the first two
/// words ("Computer Networks" → "CN"), or the first two letters of one word.
String nexusMonogram(String name) {
  final words = name
      .trim()
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .toList();
  if (words.isEmpty) return '';
  String first(String w) => String.fromCharCode(w.runes.first);
  if (words.length == 1) {
    final r = words.first.runes.take(2);
    return String.fromCharCodes(r).toUpperCase();
  }
  return (first(words[0]) + first(words[1])).toUpperCase();
}

/// A workspace's monogram on its tint: the one place its colour appears.
class NexusWorkspaceTile extends StatelessWidget {
  const NexusWorkspaceTile({
    super.key,
    required this.name,
    required this.tintKey,
    this.size = 52,
    this.tint,
    this.radius,
  });

  final String name;

  /// Picks the tint (usually the workspace id) when [tint] is not given.
  final String tintKey;
  final double size;

  /// An already-assigned tint (e.g. the workspace's saved colour).
  final NexusWorkspaceTint? tint;

  /// Corner radius; defaults to 30% of [size].
  final double? radius;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    final tint = this.tint ?? nexusWorkspaceTint(tintKey);
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: tint.fill(p),
          // Rounder than a field, squarer than an avatar: 30% of the side.
          borderRadius: BorderRadius.circular(radius ?? size * .3),
        ),
        child: Text(
          nexusMonogram(name),
          maxLines: 1,
          style: AppTypography.asSans(
            TextStyle(
              fontSize: size * .33,
              fontWeight: FontWeight.w700,
              height: 1,
              color: tint.ink(p),
            ),
          ),
        ),
      ),
    );
  }
}

/// Urgency tone for a deadline: overdue red, today / tomorrow amber, this
/// week blue, later neutral. Done work is neutral whatever the date.
NexusTone nexusDeadlineTone(
  DateTime deadline, {
  DateTime? now,
  bool done = false,
}) {
  if (done) return NexusTone.neutral;
  final at = now ?? DateTime.now();
  if (deadline.isBefore(at)) return NexusTone.danger;
  switch (dueDay(deadline, now: at)) {
    case DueDay.today:
    case DueDay.tomorrow:
      return NexusTone.amber;
    case DueDay.thisWeek:
    case DueDay.earlier:
    case DueDay.yesterday:
    case DueDay.later:
      return NexusTone.neutral;
  }
}

/// The signature "date stamp": a small printed-timetable tile in front of a
/// deadline. Top line: "Today", a weekday within the week, else the month;
/// bottom line: the day of the month. Its colour is the urgency
/// ([nexusDeadlineTone]) unless [tone] is given.
///
/// Read by screen readers as the full date.
class NexusDateStamp extends StatelessWidget {
  const NexusDateStamp({
    super.key,
    required this.date,
    this.tone,
    this.now,
    this.done = false,
  });

  final DateTime date;
  final NexusTone? tone;
  final DateTime? now;
  final bool done;

  static const double width = 52;
  static const double height = 56;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    final l10n = context.l10n;
    final locale = l10n.localeName;
    final at = now ?? DateTime.now();
    final local = date.toLocal();
    final c = nexusToneColors(
      tone ?? nexusDeadlineTone(date, now: at, done: done),
      p,
    );
    final day = dueDay(local, now: at);
    final String top;
    if (day == DueDay.today) {
      top = l10n.today;
    } else if (day == DueDay.yesterday ||
        day == DueDay.tomorrow ||
        day == DueDay.thisWeek ||
        (day == DueDay.earlier && at.difference(local).inDays < 6)) {
      top = formatWeekdayShort(local, locale);
    } else {
      top = formatMonthAbbrev(local, locale);
    }
    final full = formatFullDate(local, locale);
    return Semantics(
      label: full,
      excludeSemantics: true,
      child: Container(
        key: const ValueKey('date-stamp'),
        width: width,
        // A minimum, not a fixed height: it grows with the system text
        // size (the top label shrinks to fit the width instead).
        constraints: const BoxConstraints(minHeight: height),
        decoration: BoxDecoration(
          color: c.bg,
          borderRadius: BorderRadius.circular(NexusRadius.md),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                top,
                maxLines: 1,
                style: AppTypography.asSans(
                  TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    height: 1.2,
                    color: c.fg,
                  ),
                ),
              ),
            ),
            Text(
              '${local.day}',
              maxLines: 1,
              style: AppTypography.asMono(
                AppTypography.asSans(
                  TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    height: 1.2,
                    color: c.fg,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Related rows in one card, divided by hairlines that start where the
/// rows' text starts ([dividerInset] from the start edge, so they flip in
/// right-to-left). Replaces a stack of identical separate cards.
class NexusListGroup extends StatelessWidget {
  const NexusListGroup({
    super.key,
    required this.children,
    this.dividerInset = 76,
  });

  final List<Widget> children;
  final double dividerInset;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: p.glassTop,
        borderRadius: BorderRadius.circular(NexusRadius.lg),
        border: Border.all(color: p.glassBorder),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(NexusRadius.lg - 1),
        child: Material(
          type: MaterialType.transparency,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < children.length; i++) ...[
                if (i > 0)
                  Padding(
                    key: ValueKey('list-group-divider-$i'),
                    padding: EdgeInsetsDirectional.only(start: dividerInset),
                    child: Divider(
                      height: 1,
                      thickness: 1,
                      color: p.glassBorder,
                    ),
                  ),
                NexusGroupedScope(grouped: true, child: children[i]),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// A section title over a group ("Overdue · 1", "This week" + "See all").
/// Marked as a header for screen readers; the action is a 48 dp target.
class NexusGroupHeader extends StatelessWidget {
  const NexusGroupHeader({
    super.key,
    required this.title,
    this.count,
    this.danger = false,
    this.actionLabel,
    this.onAction,
  });

  final String title;
  final int? count;
  final bool danger;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    final color = danger ? p.danger : p.ink;
    return Row(
      children: [
        Expanded(
          child: Semantics(
            header: true,
            child: Text.rich(
              TextSpan(
                text: title,
                children: [
                  if (count != null)
                    TextSpan(
                      text: ' · $count',
                      style: const TextStyle(fontWeight: FontWeight.w500),
                    ),
                ],
              ),
              style: NexusText.titleS(p).copyWith(color: color),
            ),
          ),
        ),
        if (actionLabel != null && onAction != null)
          TextButton(onPressed: onAction, child: Text(actionLabel!)),
      ],
    );
  }
}

/// The one live search field: a sunk pill (input fill, no outline until
/// focused, then a 2 px focus ring), 48 dp tall, search glyph at the start
/// and a clear button once there is text. Typing direction follows the
/// text, so Arabic queries read right to left inside an English UI.
class NexusSearchField extends StatelessWidget {
  const NexusSearchField({
    super.key,
    required this.controller,
    required this.hint,
    this.onChanged,
    this.focusNode,
    this.fieldKey,
    this.busy = false,
  });

  final TextEditingController controller;
  final String hint;

  /// Results are on their way: a small spinner takes the clear button's place.
  final bool busy;

  /// Called with the raw text on every change, and with '' on clear.
  final ValueChanged<String>? onChanged;
  final FocusNode? focusNode;

  /// Key for the inner [TextField] (tests and existing finders).
  final Key? fieldKey;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    OutlineInputBorder border(BorderSide side) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(NexusRadius.full),
      borderSide: side,
    );
    return SizedBox(
      height: NexusSize.target,
      child: TypingDirection(
        controller: controller,
        builder: (context, typingDirection) => TextField(
          key: fieldKey,
          controller: controller,
          focusNode: focusNode,
          textDirection: typingDirection,
          textInputAction: TextInputAction.search,
          onChanged: onChanged,
          cursorColor: p.focusBorder,
          style: NexusText.bodyL(p).copyWith(height: 1.3),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: NexusText.bodyL(p).copyWith(color: p.ink3, height: 1.3),
            prefixIcon: Icon(Icons.search_rounded, color: p.ink3),
            suffixIcon: ValueListenableBuilder<TextEditingValue>(
              valueListenable: controller,
              builder: (context, value, _) => busy
                  ? Center(
                      widthFactor: 1,
                      child: SizedBox.square(
                        dimension: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: p.accent,
                        ),
                      ),
                    )
                  : value.text.isEmpty
                  ? const SizedBox.shrink()
                  : IconButton(
                      tooltip: context.l10n.clearSearch,
                      icon: Icon(Icons.close_rounded, color: p.ink3),
                      onPressed: () {
                        controller.clear();
                        onChanged?.call('');
                      },
                    ),
            ),
            filled: true,
            fillColor: p.inputFill,
            contentPadding: EdgeInsets.zero,
            border: border(BorderSide.none),
            enabledBorder: border(BorderSide.none),
            focusedBorder: border(BorderSide(color: p.focusBorder, width: 2)),
          ),
        ),
      ),
    );
  }
}
