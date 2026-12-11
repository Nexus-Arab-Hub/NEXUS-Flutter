import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/widgets/nexus_ui/text_with_meta.dart';

const _meta = SizedBox(key: ValueKey('meta'), width: 60, height: 14);

Future<RenderTextWithMeta> _pump(
  WidgetTester t,
  String text, {
  double width = 300,
  bool fill = false,
  TextDirection app = TextDirection.ltr,
  TextDirection? textDirection,
}) async {
  await t.pumpWidget(Directionality(
    textDirection: app,
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: width,
        child: Align(
          alignment: AlignmentDirectional.topStart,
          child: TextWithMeta(
            key: const ValueKey('twm'),
            text: TextSpan(
              text: text,
              style: const TextStyle(fontSize: 10, height: 1),
            ),
            textDirection: textDirection ?? app,
            meta: _meta,
            fill: fill,
          ),
        ),
      ),
    ),
  ));
  return t.renderObject<RenderTextWithMeta>(find.byKey(const ValueKey('twm')));
}

Rect _rect(WidgetTester t, Finder f) => t.getRect(f);

void main() {
  final meta = find.byKey(const ValueKey('meta'));
  final box = find.byKey(const ValueKey('twm'));

  testWidgets('a short message: time right after it, on the same line',
      (t) async {
    final r = await _pump(t, 'hello');
    expect(r.metaInline, isTrue);
    expect(r.size, const Size(50 + 8 + 60, 14));
    expect(_rect(t, meta).right, _rect(t, box).right);
  });

  testWidgets('a short last line keeps the time beside it', (t) async {
    // 30 chars wrap at 300 px; the last line is short.
    final r = await _pump(t, '${'a' * 29} bb');
    expect(r.metaInline, isTrue);
    expect(r.size.height, 20, reason: 'two text lines, no extra line');
    expect(_rect(t, meta).bottom, _rect(t, box).bottom);
  });

  testWidgets('a full last line puts the time on a line of its own',
      (t) async {
    final r = await _pump(t, '${'a' * 29} ${'b' * 28}');
    expect(r.metaInline, isFalse);
    expect(r.size.height, 20 + 14);
    expect(_rect(t, meta).right, _rect(t, box).right);
  });

  testWidgets('under a wider reply quote the time stays in the corner',
      (t) async {
    final r = await _pump(t, 'hi', fill: true);
    expect(r.metaInline, isTrue);
    expect(r.size.width, 300);
    expect(_rect(t, meta).right, _rect(t, box).right);
    expect(r.size.height, 14, reason: 'still one line');
  });

  testWidgets('Arabic app: the time is in the left corner', (t) async {
    final r = await _pump(t, 'hi', fill: true, app: TextDirection.rtl);
    expect(r.metaInline, isTrue);
    expect(_rect(t, meta).left, _rect(t, box).left);
  });

  testWidgets('Arabic text in the English app reads up to the time',
      (t) async {
    await _pump(t, 'abc', fill: true, textDirection: TextDirection.rtl);
    final text = find.byType(RichText);
    expect(_rect(t, meta).right, _rect(t, box).right);
    expect(_rect(t, text).right, _rect(t, meta).left - 8);
  });
}
