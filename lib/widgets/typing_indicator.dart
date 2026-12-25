import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import 'conversation_message_bubble.dart' show receivedBubbleFill, receivedBubbleBorder;
import 'nexus_ui/nexus_ui.dart';

/// One person typing: their id, a name to show, and their photo if known.
class Typer {
  const Typer({required this.id, required this.name, this.photo});
  final String id;
  final String name;
  final Uint8List? photo;
}

/// The words for who is typing (as in WhatsApp): "typing…" in a direct
/// chat; in a group "Sara is typing…", "Sara and Ali are typing…" or
/// "Sara, Ali and 2 more are typing…". Null when nobody is.
String? typingText(
  BuildContext context, {
  required bool isGroup,
  required List<String> names,
}) {
  final l10n = context.l10n;
  if (names.isEmpty) return null;
  if (!isGroup) return l10n.typingIndicator;
  final known = [for (final n in names) if (n.trim().isNotEmpty) n.trim()];
  if (known.length < names.length && known.isEmpty) {
    return names.length == 1
        ? l10n.typingIndicator
        : l10n.peopleAreTyping(names.length);
  }
  if (names.length == 1) return l10n.userIsTyping(known.first);
  if (known.length < 2) return l10n.peopleAreTyping(names.length);
  if (names.length == 2) return l10n.twoAreTyping(known[0], known[1]);
  return l10n.manyAreTyping(known[0], known[1], names.length - 2);
}

/// Three dots rising one after another (WhatsApp's typing animation).
class TypingDots extends StatelessWidget {
  const TypingDots({super.key, required this.color, this.size = 7});
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return LoopAnimation(
      duration: const Duration(milliseconds: 1200),
      active: !reduce,
      builder: (context, t, _) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < 3; i++) ...[
            if (i > 0) SizedBox(width: size * .55),
            Builder(builder: (_) {
              // Each dot's own wave, a third of a beat after the last.
              final phase = (t - i * .18) % 1.0;
              final up = phase < .5 ? math.sin(phase / .5 * math.pi) : 0.0;
              return Transform.translate(
                offset: Offset(0, -up * size * .6),
                child: Container(
                  width: size,
                  height: size,
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: .45 + .55 * up),
                    shape: BoxShape.circle,
                  ),
                ),
              );
            }),
          ],
        ],
      ),
    );
  }
}

/// The typing bubble at the bottom of a chat (as in WhatsApp): a received
/// bubble with moving dots; in a group, the faces of who is typing beside
/// it (up to three) and their names above.
class ChatTypingBubble extends StatelessWidget {
  const ChatTypingBubble({
    super.key,
    required this.typers,
    required this.isGroup,
  });

  final List<Typer> typers;
  final bool isGroup;

  @override
  Widget build(BuildContext context) {
    final p = NexusScope.of(context);
    final faces = typers.take(3).toList();
    final label = isGroup
        ? typingText(
            context,
            isGroup: true,
            names: [for (final t in typers) t.name],
          )
        : null;
    Widget face(Typer t) => Container(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: p.ground, width: 2),
          ),
          child: NexusPersonAvatar(
            size: 26,
            initials: nexusInitials(t.name.isEmpty ? '?' : t.name),
            tone: nexusToneFor(t.id),
            image: t.photo == null
                ? null
                : Image.memory(
                    t.photo!,
                    fit: BoxFit.cover,
                    gaplessPlayback: true,
                    errorBuilder: (_, _, _) => NexusPersonAvatar(
                      size: 26,
                      initials: nexusInitials(t.name.isEmpty ? '?' : t.name),
                      tone: nexusToneFor(t.id),
                    ),
                  ),
          ),
        );

    return Semantics(
      liveRegion: true,
      label: label ?? context.l10n.someoneIsTyping,
      child: ExcludeSemantics(
        child: Padding(
          key: const ValueKey('chat-typing-bubble'),
          padding: const EdgeInsets.only(top: 4, bottom: 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (isGroup && faces.isNotEmpty) ...[
                // Overlapping faces, newest typer in front.
                SizedBox(
                  width: 30.0 + (faces.length - 1) * 14,
                  height: 30,
                  child: Stack(
                    children: [
                      for (var i = faces.length - 1; i >= 0; i--)
                        PositionedDirectional(
                          start: i * 14.0,
                          child: KeyedSubtree(
                            key: ValueKey('typing-face-${faces[i].id}'),
                            child: face(faces[i]),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
              ],
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (label != null)
                      Padding(
                        padding: const EdgeInsetsDirectional.only(start: 6, bottom: 3),
                        child: Text(
                          label,
                          key: const ValueKey('chat-typing-names'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: NexusText.cap(p).copyWith(
                            color: p.accent,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: receivedBubbleFill(p),
                        border: Border.all(color: receivedBubbleBorder(p)),
                        borderRadius: const BorderRadiusDirectional.only(
                          topStart: Radius.circular(NexusRadius.lg),
                          topEnd: Radius.circular(NexusRadius.lg),
                          bottomEnd: Radius.circular(NexusRadius.lg),
                          bottomStart: Radius.circular(NexusRadius.xs),
                        ).resolve(Directionality.of(context)),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 13,
                        ),
                        child: TypingDots(color: p.ink2),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
