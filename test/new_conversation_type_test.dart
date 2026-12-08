import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/models/chat_models.dart';
import 'package:nexus/screens/new_conversation_screen.dart';
import 'package:nexus/widgets/nexus_ui/nexus_ui.dart';

/// Round 4: "New chat" opens one people picker. People from your
/// workspaces are listed before typing; tapping one returns a NewChatPick
/// (the caller opens the chat). "New group" turns the list into a
/// multi-select with a name field and "Create group · n".
void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  const people = [
    ChatUserSummary(id: 'u1', displayName: 'Sara Ali', roleHint: 'Networks'),
    ChatUserSummary(id: 'u2', displayName: 'Omar Haddad', roleHint: 'Networks'),
    ChatUserSummary(id: 'u3', displayName: 'Lina Saleh', roleHint: 'Algebra'),
  ];

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  Future<List<Object?>> open(WidgetTester tester, ChatType? type) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final results = <Object?>[];
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async {
              results.add(await Navigator.push<Object?>(
                context,
                MaterialPageRoute(
                  builder: (_) => NewConversationScreen(
                    initialType: type,
                    searchUsers: (_) async => const <ChatUserSummary>[],
                    loadUserPhoto: (_) async => null,
                    loadSuggestions: () async => people,
                  ),
                ),
              ));
            },
            child: const Text('go'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('go'));
    await settle(tester);
    return results;
  }

  testWidgets('New chat lists classmates before typing, with a New group row',
      (tester) async {
    await open(tester, null);
    expect(find.text('New chat'), findsOneWidget);
    expect(find.text('People from your workspaces'), findsOneWidget);
    expect(find.text('Sara Ali'), findsOneWidget);
    expect(find.text('Lina Saleh'), findsOneWidget);
    expect(find.byKey(const ValueKey('new-group-row')), findsOneWidget);
  });

  testWidgets('typing one letter narrows the classmates locally',
      (tester) async {
    await open(tester, null);
    await tester.enterText(find.byType(TextField).first, 'l');
    await settle(tester);
    expect(find.text('Lina Saleh'), findsOneWidget);
    expect(find.text('Sara Ali'), findsOneWidget, reason: '"Ali" has an l');
    expect(find.text('Omar Haddad'), findsNothing);
  });

  testWidgets('tapping a person returns them in one tap', (tester) async {
    final results = await open(tester, null);
    await tester.tap(find.text('Omar Haddad'));
    await settle(tester);
    expect(results, hasLength(1));
    final pick = results.single as NewChatPick;
    expect(pick.userId, 'u2');
    expect(pick.name, 'Omar Haddad');
  });

  testWidgets('New group: name + 2 people enable "Create group · 2"; '
      'Back returns to the people list', (tester) async {
    final results = await open(tester, null);
    await tester.tap(find.byKey(const ValueKey('new-group-row')));
    await settle(tester);
    expect(find.text('New group'), findsOneWidget);

    NexusButton create() => tester
        .widget<NexusButton>(find.byKey(const ValueKey('create-group')));
    expect(create().onPressed, isNull);

    await tester.tap(find.text('Sara Ali'));
    await tester.tap(find.text('Lina Saleh'));
    await settle(tester);
    expect(find.text('Create group · 2'), findsOneWidget);
    expect(create().onPressed, isNull, reason: 'no name yet');
    expect(find.text('2 selected'), findsOneWidget);

    await tester.enterText(
        find.byKey(const ValueKey('group-name')), 'Study group');
    await settle(tester);
    expect(create().onPressed, isNotNull);

    // Tapping a picked person again unpicks them.
    await tester.tap(find.text('Lina Saleh'));
    await settle(tester);
    expect(create().onPressed, isNull);

    // System back leaves group mode, not the page.
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(find.text('New chat'), findsOneWidget);
    expect(results, isEmpty);
  });

  testWidgets('opened as Group: name field and picker at once, no group row',
      (tester) async {
    await open(tester, ChatType.group);
    expect(find.text('New group'), findsOneWidget);
    expect(find.byKey(const ValueKey('group-name')), findsOneWidget);
    expect(find.byKey(const ValueKey('new-group-row')), findsNothing);
  });

  testWidgets('opened as Direct: titled "New direct chat", no group row',
      (tester) async {
    await open(tester, ChatType.direct);
    expect(find.text('New direct chat'), findsOneWidget);
    expect(find.byKey(const ValueKey('new-group-row')), findsNothing);
  });

  testWidgets('New group: "Select all" adds every classmate in one tap; '
      'direct chat shows no such button', (tester) async {
    await open(tester, null);
    expect(find.textContaining('Select all'), findsNothing,
        reason: 'a direct chat picks one person');

    await tester.tap(find.byKey(const ValueKey('new-group-row')));
    await settle(tester);
    await tester.tap(find.text('Select all (3)'));
    await settle(tester);
    expect(find.text('3 selected'), findsOneWidget);
    expect(find.text('Create group · 3'), findsOneWidget);

    // Unticking one brings "Select all" back; it adds only the missing one.
    await tester.tap(find.text('Omar Haddad'));
    await settle(tester);
    expect(find.text('2 selected'), findsOneWidget);
    await tester.tap(find.text('Select all (3)'));
    await settle(tester);
    expect(find.text('3 selected'), findsOneWidget);
  });
}
