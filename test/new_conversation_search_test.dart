import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/models/chat_models.dart';
import 'package:nexus/screens/new_conversation_screen.dart';

ChatUserSummary user(String id, String display) =>
    ChatUserSummary(id: id, displayName: display, username: '@$id');

/// Controllable stand-in for ChatService.searchUsers / fetchUserAvatarBytes.
class Fakes {
  final List<String> queries = [];
  final Map<String, Completer<List<ChatUserSummary>>> pending = {};
  final List<String> photoRequests = [];

  Future<List<ChatUserSummary>> search(String query) {
    queries.add(query);
    return (pending[query] = Completer<List<ChatUserSummary>>()).future;
  }

  Future<Uint8List?> photo(String userId) async {
    photoRequests.add(userId);
    return null;
  }
}

void main() {
  late Fakes fakes;
  final searchField =
      find.widgetWithText(TextField, 'Search users by name or username...');

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    fakes = Fakes();
  });

  // The page background animates forever, so settle with bounded pumps.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  Future<void> open(WidgetTester tester, {ChatType? type}) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: NewConversationScreen(
        initialType: type,
        searchUsers: fakes.search,
        loadUserPhoto: fakes.photo,
        // No suggestions here: these tests pin the server search.
        loadSuggestions: () async => const <ChatUserSummary>[],
      ),
    ));
    await settle(tester);
  }

  Future<void> type(WidgetTester tester, String text) async {
    await tester.enterText(searchField, text);
    await tester.pump(const Duration(milliseconds: 400)); // past the debounce
  }

  Future<void> answer(
    WidgetTester tester,
    String query,
    List<ChatUserSummary> users,
  ) async {
    fakes.pending[query]!.complete(users);
    await settle(tester);
  }

  testWidgets('one character sends no request and explains why', (
    tester,
  ) async {
    await open(tester);

    await type(tester, 's');

    expect(fakes.queries, isEmpty);
    expect(find.text('Type at least 2 characters to search.'), findsOneWidget);
  });

  testWidgets('two characters send one debounced, trimmed request', (
    tester,
  ) async {
    await open(tester);

    for (final text in [' sa', ' sar', ' sara ']) {
      await tester.enterText(searchField, text);
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pump(const Duration(milliseconds: 400));

    expect(fakes.queries, ['sara']);
  });

  testWidgets('a slow older response never replaces newer results', (
    tester,
  ) async {
    await open(tester);

    await type(tester, 'sa'); // request 1 stays pending
    await type(tester, 'sam'); // request 2
    expect(fakes.queries, ['sa', 'sam']);

    await answer(tester, 'sam', [user('new', 'Sami Newer')]);
    expect(find.text('Sami Newer'), findsOneWidget);

    await answer(tester, 'sa', [user('old', 'Sara Older')]);
    expect(find.text('Sara Older'), findsNothing);
    expect(find.text('Sami Newer'), findsOneWidget);
  });

  testWidgets('shortening the query below 2 drops an in-flight search', (
    tester,
  ) async {
    await open(tester);

    await type(tester, 'sa');
    await tester.enterText(searchField, 's');
    await tester.pump();
    await answer(tester, 'sa', [user('x', 'Sara Late')]);

    expect(find.text('Sara Late'), findsNothing);
  });

  testWidgets('duplicate users are shown once', (tester) async {
    await open(tester);

    await type(tester, 'sa');
    await answer(tester, 'sa', [
      user('a', 'Sara Once'),
      user('a', 'Sara Once'),
    ]);

    expect(find.text('Sara Once'), findsOneWidget);
  });

  testWidgets('more than 10 matches: Show more reveals them, nothing hidden', (
    tester,
  ) async {
    await open(tester);

    await type(tester, 'sa');
    await answer(tester, 'sa', [
      for (var i = 0; i < 25; i++) user('u$i', 'Sam $i'),
    ]);

    expect(find.text('Sam 9'), findsOneWidget);
    expect(find.text('Sam 10'), findsNothing);
    expect(find.text('Show more (15)'), findsOneWidget);
    expect(fakes.photoRequests, [for (var i = 0; i < 10; i++) 'u$i'],
        reason: 'photos are fetched only for rows on screen');

    final more = find.byKey(const ValueKey('show-more-users'));
    await tester.ensureVisible(more);
    await tester.tap(more);
    await settle(tester);
    expect(find.text('Sam 19'), findsOneWidget);
    expect(find.text('Show more (5)'), findsOneWidget);

    await tester.ensureVisible(more);
    await tester.tap(more);
    await settle(tester);
    expect(find.text('Sam 24'), findsOneWidget);
    expect(more, findsNothing);
    expect(fakes.photoRequests.toSet().length, 25,
        reason: 'each user is fetched once');
  });

  // Round 4: in a direct chat a tap now opens the chat (no selection), so
  // selection is checked in group mode, where it still clears the box.
  testWidgets('selecting a user keeps a later in-flight response out', (
    tester,
  ) async {
    await open(tester, type: ChatType.group);

    await type(tester, 'sa');
    await answer(tester, 'sa', [user('a', 'Sara Pick')]);
    await type(tester, 'sam'); // second search pending

    await tester.tap(find.text('Sara Pick'));
    await settle(tester);
    await answer(tester, 'sam', [user('b', 'Sami Late')]);

    expect(find.text('Sami Late'), findsNothing);
    expect(find.byKey(const ValueKey('selected-strip')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('selected-strip')),
        matching: find.text('Sara'),
      ),
      findsOneWidget,
      reason: 'the picked face in the strip',
    );
  });
}
