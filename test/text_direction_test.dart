import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/utils/text_direction.dart';

void main() {
  test('direction comes from the first letter', () {
    expect(textDirectionOf('احنا هنقابل بكره بعد محاضره ال new trend'),
        TextDirection.rtl);
    expect(textDirectionOf('Meeting بكرة الساعة 8'), TextDirection.ltr);
    expect(textDirectionOf('7 عندنا ميتينج'), TextDirection.rtl);
    expect(textDirectionOf('https://x.com'), TextDirection.ltr);
    expect(textDirectionOf('😂 12:30'), isNull);
    expect(textDirectionOf(''), isNull);
  });

  testWidgets('Arabic content keeps RTL order in the English app',
      (tester) async {
    await tester.pumpWidget(const Directionality(
      textDirection: TextDirection.ltr,
      child: ContentText('احنا هنقابل new trend'),
    ));
    final text = tester.widget<Text>(find.byType(Text));
    expect(text.textDirection, TextDirection.rtl);
    // Still lined up with the English UI's start edge.
    expect(text.textAlign, TextAlign.left);
  });

  testWidgets('English content keeps LTR order in the Arabic app',
      (tester) async {
    await tester.pumpWidget(const Directionality(
      textDirection: TextDirection.rtl,
      child: ContentText('Next lab quiz يوم الاحد'),
    ));
    final text = tester.widget<Text>(find.byType(Text));
    expect(text.textDirection, TextDirection.ltr);
    expect(text.textAlign, TextAlign.right);
  });

  testWidgets('emoji-only text follows the app', (tester) async {
    await tester.pumpWidget(const Directionality(
      textDirection: TextDirection.rtl,
      child: ContentText('👍'),
    ));
    expect(tester.widget<Text>(find.byType(Text)).textDirection,
        TextDirection.rtl);
  });
}
