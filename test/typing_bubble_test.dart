import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/l10n/l10n.dart';
import 'package:nexus/widgets/typing_indicator.dart';

Widget app(Widget child, {Locale locale = const Locale('en')}) => MaterialApp(
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: child),
    );

void main() {
  Future<String? Function(bool, List<String>)> words(
    WidgetTester tester, {
    Locale locale = const Locale('en'),
  }) async {
    late BuildContext ctx;
    await tester.pumpWidget(app(
      Builder(builder: (c) {
        ctx = c;
        return const SizedBox();
      }),
      locale: locale,
    ));
    return (group, names) => typingText(ctx, isGroup: group, names: names);
  }

  testWidgets('who is typing, in words (as WhatsApp says it)', (tester) async {
    final t = await words(tester);
    expect(t(false, []), isNull);
    expect(t(false, ['Sara']), 'typing…');
    expect(t(true, ['Sara']), 'Sara is typing…');
    expect(t(true, ['Sara', 'Ali']), 'Sara and Ali are typing…');
    expect(t(true, ['Sara', 'Ali', 'Mona', 'Omar']),
        'Sara, Ali and 2 more are typing…');
    expect(t(true, ['', '']), '2 people are typing…');
  });

  testWidgets('in Arabic too', (tester) async {
    final t = await words(tester, locale: const Locale('ar'));
    expect(t(true, ['سارة', 'علي']), 'سارة وعلي بيكتبوا…');
  });

  testWidgets('a direct chat: just the bubble with the dots', (tester) async {
    await tester.pumpWidget(app(const ChatTypingBubble(
      isGroup: false,
      typers: [Typer(id: 'u1', name: 'Sara')],
    )));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('chat-typing-bubble')), findsOneWidget);
    expect(find.byType(TypingDots), findsOneWidget);
    expect(find.byKey(const ValueKey('chat-typing-names')), findsNothing);
    expect(find.byKey(const ValueKey('typing-face-u1')), findsNothing);
  });

  testWidgets('a group: faces of who is typing (up to three) and names',
      (tester) async {
    await tester.pumpWidget(app(const ChatTypingBubble(
      isGroup: true,
      typers: [
        Typer(id: 'u1', name: 'Sara'),
        Typer(id: 'u2', name: 'Ali'),
        Typer(id: 'u3', name: 'Mona'),
        Typer(id: 'u4', name: 'Omar'),
      ],
    )));
    await tester.pump(const Duration(milliseconds: 300));
    for (final id in ['u1', 'u2', 'u3']) {
      expect(find.byKey(ValueKey('typing-face-$id')), findsOneWidget);
    }
    expect(find.byKey(const ValueKey('typing-face-u4')), findsNothing);
    expect(find.text('Sara, Ali and 2 more are typing…'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the dots stand still when animations are off', (tester) async {
    await tester.pumpWidget(MediaQuery(
      data: const MediaQueryData(disableAnimations: true),
      child: app(const TypingDots(color: Colors.black)),
    ));
    await tester.pumpAndSettle(); // would time out if it kept animating
    expect(find.byType(TypingDots), findsOneWidget);
  });
}
