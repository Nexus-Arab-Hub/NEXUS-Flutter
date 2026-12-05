import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/models/chat_models.dart';
import 'package:nexus/services/chat_service.dart';
import 'package:nexus/widgets/add_conversation_member_sheet.dart';
import 'package:nexus/widgets/nexus_ui/nexus_ui.dart';

ChatUserSummary user(String id, String display, String username) =>
    ChatUserSummary(id: id, displayName: display, username: '@$username');

const searchField = ValueKey('add-member-search');

/// Round 4: the sheet is a multi-select; one "Add n people" button sends
/// everyone picked in ONE request. The old per-person "Add member?"
/// confirmation is gone (picking is the choice, the button names it).
final submit = find.byKey(const ValueKey('add-members-submit'));

/// Controllable stand-in for ChatService.searchUsers / addUsers.
class Fakes {
  final List<String> queries = [];
  final Map<String, Completer<List<ChatUserSummary>>> pending = {};
  Future<List<ChatUserSummary>> Function(String query)? searchImpl;

  final List<ChatUserSummary> added = [];
  final List<List<String>> requests = [];
  Completer<void>? addGate;
  Object? addError;

  /// Stand-in for the shared avatar cache.
  final Map<String, Uint8List> photos = {};
  final List<String> photoRequests = [];

  Future<Uint8List?> loadPhoto(String userId) async {
    photoRequests.add(userId);
    return photos[userId];
  }

  Future<List<ChatUserSummary>> search(String query) {
    queries.add(query);
    final impl = searchImpl;
    if (impl != null) return impl(query);
    final completer = Completer<List<ChatUserSummary>>();
    pending[query] = completer;
    return completer.future;
  }

  Future<void> add(List<ChatUserSummary> users) async {
    requests.add([for (final u in users) u.id]);
    added.addAll(users);
    await addGate?.future;
    final error = addError;
    if (error != null) throw error;
  }
}

void main() {
  late Fakes fakes;
  List<ChatUserSummary>? sheetResult;
  var sheetClosed = false;

  setUp(() {
    fakes = Fakes();
    sheetResult = null;
    sheetClosed = false;
  });

  Future<void> openSheet(
    WidgetTester tester, {
    Set<String> existing = const {},
    String? currentUserId,
    List<ChatUserSummary>? suggestions,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async {
                sheetResult =
                    await showModalBottomSheet<List<ChatUserSummary>>(
                  context: context,
                  isScrollControlled: true,
                  backgroundColor: Colors.transparent,
                  builder: (_) => AddConversationMemberSheet(
                    search: fakes.search,
                    onAdd: fakes.add,
                    existingMemberIds: existing,
                    currentUserId: currentUserId,
                    loadUserPhoto: fakes.loadPhoto,
                    loadSuggestions: suggestions == null
                        ? null
                        : () async => suggestions,
                  ),
                );
                sheetClosed = true;
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> type(WidgetTester tester, String text) async {
    await tester.enterText(find.byKey(searchField), text);
    await tester.pump(const Duration(milliseconds: 400)); // past the debounce
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> completeSearch(
    WidgetTester tester,
    String query,
    List<ChatUserSummary> results,
  ) async {
    fakes.pending[query]!.complete(results);
    await settle(tester);
  }

  final sara = user('11111111-aaaa', 'Sara Ahmed', 'sara');
  final saraB = user('22222222-bbbb', 'Sara Bakr', 'sara_b');

  group('photos', () {
    testWidgets("results show the user's photo, or initials when they have "
        'none; each user is loaded once', (tester) async {
      // 1x1 transparent PNG.
      fakes.photos[sara.id] = Uint8List.fromList(const [
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00,
        0x0D, 0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00,
        0x00, 0x01, 0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89,
        0x00, 0x00, 0x00, 0x0D, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63,
        0x00, 0x01, 0x00, 0x00, 0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4,
        0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60,
        0x82,
      ]);
      await openSheet(tester);

      await type(tester, 'sara');
      await completeSearch(tester, 'sara', [sara, saraB]);

      final saraRow = find.byKey(ValueKey('add-member-${sara.id}'));
      final saraBRow = find.byKey(ValueKey('add-member-${saraB.id}'));
      expect(
        find.descendant(of: saraRow, matching: find.byType(Image)),
        findsOneWidget,
      );
      expect(
        find.descendant(of: saraBRow, matching: find.byType(Image)),
        findsNothing,
      );
      expect(find.descendant(of: saraBRow, matching: find.text('SB')),
          findsOneWidget);

      // A new query with the same people does not load them again.
      await type(tester, 'sar');
      await completeSearch(tester, 'sar', [sara, saraB]);
      expect(fakes.photoRequests, [sara.id, saraB.id]);
    });
  });

  group('search', () {
    testWidgets('by username shows the matching people', (tester) async {
      await openSheet(tester);
      expect(find.text('Search by username or email'), findsOneWidget);

      await type(tester, 'sara');
      expect(fakes.queries, ['sara']);
      await completeSearch(tester, 'sara', [sara]);

      expect(find.text('Sara Ahmed'), findsOneWidget);
      expect(find.text('@sara'), findsOneWidget);
    });

    testWidgets('by email sends the email as typed (trimmed)', (tester) async {
      await openSheet(tester);

      await type(tester, '  sara@uni.edu  ');
      expect(fakes.queries, ['sara@uni.edu']);
      await completeSearch(tester, 'sara@uni.edu', [sara]);

      expect(find.byKey(ValueKey('add-member-${sara.id}')), findsOneWidget);
    });

    testWidgets('a one-character query sends no request', (tester) async {
      await openSheet(tester);

      await type(tester, 's');

      expect(fakes.queries, isEmpty);
      expect(find.textContaining('Type at least 2 characters'), findsOneWidget);
    });

    testWidgets('typing quickly sends one debounced request', (tester) async {
      await openSheet(tester);

      for (final text in ['sa', 'sar', 'sara']) {
        await tester.enterText(find.byKey(searchField), text);
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.pump(const Duration(milliseconds: 400));

      expect(fakes.queries, ['sara']);
    });

    testWidgets('a slow OLD response can never overwrite newer results', (
      tester,
    ) async {
      await openSheet(tester);

      await type(tester, 'sara'); // request 1 (stays pending)
      await type(tester, 'sarab'); // request 2
      expect(fakes.queries, ['sara', 'sarab']);

      await completeSearch(tester, 'sarab', [saraB]); // newer arrives first
      expect(find.text('Sara Bakr'), findsOneWidget);

      await completeSearch(tester, 'sara', [sara]); // older arrives late
      expect(
        find.text('Sara Ahmed'),
        findsNothing,
        reason: 'stale response must be ignored',
      );
      expect(find.text('Sara Bakr'), findsOneWidget);
    });

    testWidgets('editing the box invalidates a request still in flight', (
      tester,
    ) async {
      await openSheet(tester);

      await type(tester, 'sara');
      await tester.enterText(find.byKey(searchField), '');
      await tester.pump();

      await completeSearch(tester, 'sara', [sara]);

      expect(find.text('Sara Ahmed'), findsNothing);
      expect(find.textContaining('Type at least 2 characters'), findsOneWidget);
    });

    testWidgets('no matches shows an explanation', (tester) async {
      await openSheet(tester);

      await type(tester, 'nobody');
      await completeSearch(tester, 'nobody', const []);

      expect(
        find.textContaining('No users found for "nobody"'),
        findsOneWidget,
      );
    });

    testWidgets('a failed search shows the error and Retry recovers', (
      tester,
    ) async {
      var attempts = 0;
      fakes.searchImpl = (query) async {
        attempts++;
        if (attempts == 1) {
          throw ChatServiceException('Could not connect to the server.');
        }
        return [sara];
      };
      await openSheet(tester);

      await type(tester, 'sara');
      await settle(tester);
      expect(find.text('Could not connect to the server.'), findsOneWidget);
      expect(find.text('Sara Ahmed'), findsNothing);

      await tester.tap(find.byKey(const ValueKey('add-member-retry')));
      await settle(tester);

      expect(attempts, 2);
      expect(find.text('Sara Ahmed'), findsOneWidget);
      expect(find.text('Could not connect to the server.'), findsNothing);
    });

    testWidgets('the signed-in user is never offered', (tester) async {
      await openSheet(tester, currentUserId: sara.id);

      await type(tester, 'sara');
      await completeSearch(tester, 'sara', [sara, saraB]);

      expect(find.byKey(ValueKey('add-member-${sara.id}')), findsNothing);
      expect(find.byKey(ValueKey('add-member-${saraB.id}')), findsOneWidget);
    });

    testWidgets('people already in the group are listed but cannot be chosen', (
      tester,
    ) async {
      await openSheet(tester, existing: {sara.id});

      await type(tester, 'sara');
      await completeSearch(tester, 'sara', [sara, saraB]);

      expect(find.text('Already in the group'), findsOneWidget);

      await tester.tap(find.byKey(ValueKey('add-member-${sara.id}')));
      await settle(tester);

      expect(
        tester.widget<NexusButton>(submit).onPressed,
        isNull,
        reason: 'an existing member cannot be picked',
      );
      expect(fakes.added, isEmpty);
    });
  });

  group('suggestions', () {
    testWidgets('classmates are listed before typing and narrowed locally',
        (tester) async {
      await openSheet(tester, suggestions: [sara, saraB], existing: {});
      expect(find.text('Sara Ahmed'), findsOneWidget);
      expect(find.text('Sara Bakr'), findsOneWidget);

      await type(tester, 'b');
      expect(fakes.queries, isEmpty, reason: 'one letter stays local');
      expect(find.text('Sara Bakr'), findsOneWidget);
      expect(find.text('Sara Ahmed'), findsNothing);
    });
  });

  group('pick several, add once', () {
    Future<void> findAndTap(
      WidgetTester tester,
      ChatUserSummary u,
      List<ChatUserSummary> results,
    ) async {
      await type(tester, 'sara');
      await completeSearch(tester, 'sara', results);
      await tester.tap(find.byKey(ValueKey('add-member-${u.id}')));
      await settle(tester);
    }

    testWidgets('two picks, one request with exactly their real ids', (
      tester,
    ) async {
      await openSheet(tester);
      expect(tester.widget<NexusButton>(submit).onPressed, isNull,
          reason: 'nothing picked yet');

      await findAndTap(tester, saraB, [sara, saraB]);
      await tester.tap(find.byKey(ValueKey('add-member-${sara.id}')));
      await settle(tester);
      expect(fakes.added, isEmpty, reason: 'nothing is sent while picking');
      expect(find.text('Add 2 people'), findsOneWidget);
      expect(find.byKey(const ValueKey('add-members-picked')), findsOneWidget);

      await tester.tap(submit);
      await settle(tester);

      expect(fakes.requests, [
        [saraB.id, sara.id],
      ], reason: 'one call, ids from the listed people');
      expect(sheetClosed, isTrue);
      expect(sheetResult?.map((u) => u.id), [saraB.id, sara.id]);
    });

    testWidgets('tapping a picked person again unpicks them', (tester) async {
      await openSheet(tester);

      await findAndTap(tester, sara, [sara]);
      expect(find.text('Add 1 person'), findsOneWidget);
      await tester.tap(find.byKey(ValueKey('add-member-${sara.id}')));
      await settle(tester);

      expect(tester.widget<NexusButton>(submit).onPressed, isNull);
      expect(fakes.added, isEmpty);
      expect(sheetClosed, isFalse);
    });

    testWidgets('dismissing the sheet without adding returns nothing', (
      tester,
    ) async {
      await openSheet(tester);
      await findAndTap(tester, sara, [sara]);

      await tester.tapAt(const Offset(10, 10)); // scrim
      await settle(tester);

      expect(sheetClosed, isTrue);
      expect(sheetResult, isNull);
      expect(fakes.added, isEmpty);
    });

    testWidgets(
      'a failed add shows the error, keeps the picks and allows retry',
      (tester) async {
        fakes.addError = ChatServiceException('You do not have permission.');
        await openSheet(tester);

        await findAndTap(tester, sara, [sara]);
        await tester.tap(submit);
        await settle(tester);

        expect(find.text('You do not have permission.'), findsOneWidget);
        expect(sheetClosed, isFalse);
        expect(sheetResult, isNull);
        expect(find.text('Add 1 person'), findsOneWidget,
            reason: 'the pick survives the error');

        fakes.addError = null;
        await tester.tap(submit);
        await settle(tester);

        expect(fakes.requests.length, 2);
        expect(sheetResult?.single.id, sara.id);
      },
    );

    testWidgets('repeated taps while adding send only one request', (
      tester,
    ) async {
      fakes.addGate = Completer<void>();
      await openSheet(tester);

      await findAndTap(tester, sara, [sara, saraB]);
      await tester.tap(submit);
      await settle(tester); // add is now in flight

      for (var i = 0; i < 3; i++) {
        await tester.tap(submit, warnIfMissed: false);
        await tester.tap(
          find.byKey(ValueKey('add-member-${saraB.id}')),
          warnIfMissed: false,
        );
        await settle(tester);
      }

      expect(fakes.requests.length, 1);
      expect(sheetClosed, isFalse, reason: 'waits for the server result');

      fakes.addGate!.complete();
      await settle(tester);

      expect(fakes.requests, [
        [sara.id],
      ], reason: 'saraB was not picked while adding');
      expect(sheetResult?.single.id, sara.id);
    });
  });
}
