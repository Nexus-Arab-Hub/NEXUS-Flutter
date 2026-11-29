import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/models/chat_models.dart';
import 'package:nexus/screens/new_conversation_screen.dart';

/// Chats' "New Conversation" sheet picks Direct or Group first; the create
/// page then opens already set to that type, without the type switch.
void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  Future<void> open(WidgetTester tester, ChatType? type) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: NewConversationScreen(
        initialType: type,
        searchUsers: (_) async => const <ChatUserSummary>[],
        loadUserPhoto: (_) async => null,
      ),
    ));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  testWidgets('chosen Group: titled "New group", no type switch',
      (tester) async {
    await open(tester, ChatType.group);
    expect(find.text('New group'), findsOneWidget);
    expect(find.text('Direct'), findsNothing);
    // Group fields (name) are shown right away.
    expect(find.byType(TextFormField), findsWidgets);
  });

  testWidgets('chosen Direct: titled "New direct chat", no type switch',
      (tester) async {
    await open(tester, ChatType.direct);
    expect(find.text('New direct chat'), findsOneWidget);
    expect(find.text('Group'), findsNothing);
  });

  testWidgets('opened without a choice: the Direct / Group switch stays',
      (tester) async {
    await open(tester, null);
    expect(find.text('Direct'), findsOneWidget);
    expect(find.text('Group'), findsOneWidget);
  });
}
