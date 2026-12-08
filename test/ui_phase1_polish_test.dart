import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/widgets/conversation_message_bubble.dart';
import 'package:nexus/widgets/nexus_ui/nexus_ui.dart';

double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final hi = la > lb ? la : lb;
  final lo = la > lb ? lb : la;
  return (hi + .05) / (lo + .05);
}

void main() {
  for (final p in [NexusPalette.light, NexusPalette.night]) {
    final mode = p.isDark ? 'dark' : 'light';

    test('$mode: received bubble edge separates from the chat ground', () {
      // The hairline is what separates the bubble; it must stand out from
      // both the ground and the bubble's own fill.
      expect(_contrast(receivedBubbleBorder(p), p.ground), greaterThan(1.4));
      expect(
        _contrast(receivedBubbleBorder(p), receivedBubbleFill(p)),
        greaterThan(1.4),
      );
    });

    test('$mode: card border is visible on the ground', () {
      expect(_contrast(p.glassBorder, p.ground), greaterThan(1.25));
    });

    test('$mode: selected chip text reads on soft maroon', () {
      expect(_contrast(p.softInk, p.soft), greaterThanOrEqualTo(4.5));
    });
  }
}
