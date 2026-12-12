import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nexus/models/chat_models.dart';
import 'package:nexus/models/workspace_model.dart';
import 'package:nexus/screens/members_screen.dart';
import 'package:nexus/services/workspace_service.dart';
import 'package:nexus/widgets/nexus_ui/nexus_controls.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<String> addedUserIds;
  late List<String> searchedQueries;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({'access_token': 'token'});
    addedUserIds = [];
    searchedQueries = [];
  });

  WorkspaceService serviceWithMatches(List<Map<String, dynamic>> users) {
    return WorkspaceService(
      client: MockClient((request) async {
        final path = request.url.path;
        if (path.endsWith('/users/search')) {
          searchedQueries.add(
            (jsonDecode(request.body) as Map<String, dynamic>)['query'] as String,
          );
          return http.Response(jsonEncode({'users': users}), 200);
        }
        if (path.endsWith('/members') && request.method == 'POST') {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          addedUserIds.add(body['user_id'] as String);
          return http.Response(
            jsonEncode({
              'member': {
                'id': 'm1',
                'workspace_id': 'ws1',
                'user_id': body['user_id'],
                'role': 'MEMBER',
              },
            }),
            200,
          );
        }
        return http.Response('{}', 404);
      }),
    );
  }

  /// The add dialog keeps a spinner animating while the picker is open, so
  /// pumpAndSettle would never settle — pump bounded frames instead.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> pumpDialog(
    WidgetTester tester,
    WorkspaceService service, {
    Set<String> existing = const {},
    List<ChatUserSummary>? known,
  }) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showDialog<void>(
              context: context,
              builder: (_) =>
                  AddMemberDialog(
                workspaceId: 'ws1',
                service: service,
                existingUserIds: existing,
                knownPeople: known == null ? null : Future.value(known),
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await settle(tester);
  }

  Future<void> searchFor(WidgetTester tester, String email) async {
    await tester.enterText(find.byType(TextField), email);
    await tester.tap(find.widgetWithText(NexusButton, 'Add').first);
    await settle(tester);
  }

  Finder pickerAdd() => find.descendant(
        of: find.byType(MemberCandidatePicker),
        matching: find.widgetWithText(NexusButton, 'Add'),
      );

  const ali = {'id': 'u-ali', 'username': 'ali', 'display_name': 'Ali Hassan'};
  const bali = {'id': 'u-bali', 'username': 'bali', 'display_name': 'Bali M'};

  group('Add member by email requires explicit confirmation (F-5)', () {
    testWidgets('multiple fuzzy matches: nothing is added before a choice',
        (tester) async {
      await pumpDialog(tester, serviceWithMatches([bali, ali]));
      await searchFor(tester, 'ali@uni.edu');

      expect(find.byType(MemberCandidatePicker), findsOneWidget);
      expect(find.text('Bali M'), findsOneWidget);
      expect(find.text('Ali Hassan'), findsOneWidget);
      expect(addedUserIds, isEmpty);
      // No candidate preselected when several match.
      expect(tester.widget<NexusButton>(pickerAdd()).onPressed, isNull);

      await tester.tap(find.byKey(const ValueKey('candidate-u-ali')));
      await tester.pump();
      await tester.tap(pickerAdd());
      await settle(tester);

      // The chosen user — not the first search result — is added.
      expect(addedUserIds, ['u-ali']);
    });

    testWidgets('cancelling the confirmation adds nobody', (tester) async {
      await pumpDialog(tester, serviceWithMatches([bali, ali]));
      await searchFor(tester, 'ali@uni.edu');

      await tester.tap(find.descendant(
        of: find.byType(MemberCandidatePicker),
        matching: find.widgetWithText(NexusButton, 'Cancel'),
      ));
      await settle(tester);

      expect(find.byType(MemberCandidatePicker), findsNothing);
      expect(addedUserIds, isEmpty);
      // The add dialog is usable again.
      expect(
        tester
            .widget<NexusButton>(find.widgetWithText(NexusButton, 'Add').first)
            .onPressed,
        isNotNull,
      );
    });

    testWidgets('a single match is preselected but still needs confirming',
        (tester) async {
      await pumpDialog(tester, serviceWithMatches([ali]));
      await searchFor(tester, 'ali@uni.edu');

      expect(find.byType(MemberCandidatePicker), findsOneWidget);
      expect(addedUserIds, isEmpty);
      expect(tester.widget<NexusButton>(pickerAdd()).onPressed, isNotNull);

      await tester.tap(pickerAdd());
      await settle(tester);
      expect(addedUserIds, ['u-ali']);
    });

    testWidgets('no match shows an error and adds nobody', (tester) async {
      await pumpDialog(tester, serviceWithMatches(const []));
      await searchFor(tester, 'nobody@uni.edu');

      expect(find.byType(MemberCandidatePicker), findsNothing);
      expect(find.textContaining('No one found for “nobody@uni.edu”'),
          findsOneWidget);
      expect(addedUserIds, isEmpty);
    });
  });

  group('Invite by name, username or email', () {
    testWidgets('a name finds people', (tester) async {
      await pumpDialog(tester, serviceWithMatches([ali]));
      await searchFor(tester, 'Ali Has');
      expect(searchedQueries, ['Ali Has']);
      expect(find.byType(MemberCandidatePicker), findsOneWidget);
      expect(find.text('Ali Hassan'), findsOneWidget);
      expect(find.text('@ali'), findsOneWidget);
    });

    testWidgets('an @username is searched without the @', (tester) async {
      await pumpDialog(tester, serviceWithMatches([ali]));
      await searchFor(tester, '@ali');
      expect(searchedQueries, ['ali']);
      expect(find.byType(MemberCandidatePicker), findsOneWidget);
    });

    testWidgets('one character is not searched', (tester) async {
      await pumpDialog(tester, serviceWithMatches([ali]));
      await searchFor(tester, '@a');
      expect(searchedQueries, isEmpty);
      expect(find.text('Type at least 2 characters.'), findsOneWidget);
    });

    testWidgets('people already in the workspace are left out', (tester) async {
      await pumpDialog(tester, serviceWithMatches([bali, ali]),
          existing: {'u-bali'});
      await searchFor(tester, 'ali');
      expect(find.text('Bali M'), findsNothing);
      expect(find.text('Ali Hassan'), findsOneWidget);
    });

    testWidgets('when everyone found is already a member, it says so',
        (tester) async {
      await pumpDialog(tester, serviceWithMatches([ali]), existing: {'u-ali'});
      await searchFor(tester, 'ali');
      expect(find.byType(MemberCandidatePicker), findsNothing);
      expect(find.textContaining('already in this workspace'), findsOneWidget);
      expect(addedUserIds, isEmpty);
    });
  });

  group('Live results while typing', () {
    final mona = ChatUserSummary.fromJson(
        {'id': 'u-mona', 'username': 'mona', 'display_name': 'Mona Adel'});

    testWidgets('people you know show at once, the server adds the rest '
        'after a pause', (tester) async {
      await pumpDialog(tester, serviceWithMatches([ali]), known: [mona]);
      await tester.enterText(find.byType(TextField), 'mo');
      await tester.pump();
      // Instant: no server request yet.
      expect(find.byKey(const ValueKey('live-candidate-u-mona')), findsOneWidget);
      expect(searchedQueries, isEmpty);
      expect(find.byKey(const ValueKey('live-searching')), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      expect(searchedQueries, ['mo']);
      expect(find.byKey(const ValueKey('live-candidate-u-ali')), findsOneWidget);
      expect(find.byKey(const ValueKey('live-searching')), findsNothing);
    });

    testWidgets('typing fast sends one request, for the last text',
        (tester) async {
      await pumpDialog(tester, serviceWithMatches([ali]));
      for (final text in ['a', 'al', 'ali', 'ali h']) {
        await tester.enterText(find.byType(TextField), text);
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      expect(searchedQueries, ['ali h']);
    });

    testWidgets('tap a result, then Add: added with no second step',
        (tester) async {
      await pumpDialog(tester, serviceWithMatches([bali, ali]));
      await tester.enterText(find.byType(TextField), 'ali');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('live-candidate-u-ali')));
      await tester.pump();
      await tester.tap(find.widgetWithText(NexusButton, 'Add').first);
      await settle(tester);
      expect(find.byType(MemberCandidatePicker), findsNothing);
      expect(addedUserIds, ['u-ali']);
    });

    testWidgets('members of the workspace are not suggested', (tester) async {
      await pumpDialog(tester, serviceWithMatches([bali, ali]),
          existing: {'u-bali'}, known: [mona]);
      await tester.enterText(find.byType(TextField), 'li');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      expect(find.byKey(const ValueKey('live-candidate-u-bali')), findsNothing);
      expect(find.byKey(const ValueKey('live-candidate-u-ali')), findsOneWidget);
    });

    testWidgets('nothing found says so under the field', (tester) async {
      await pumpDialog(tester, serviceWithMatches(const []));
      await tester.enterText(find.byType(TextField), 'zz');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      expect(find.byKey(const ValueKey('live-none')), findsOneWidget);
    });
  });

  group('findUserCandidatesByEmail', () {
    test('returns every match, deduplicated, without picking one', () async {
      final service = serviceWithMatches([bali, ali, bali, {'username': 'x'}]);
      final candidates = await service.findUserCandidatesByEmail('ali@uni.edu');
      expect(candidates.map((c) => c.id), ['u-bali', 'u-ali']);
    });

    test('a non-email query is not searched', () async {
      final service = serviceWithMatches([ali]);
      expect(await service.findUserCandidatesByEmail('ali'), isEmpty);
    });
  });

  test('UserSearchCandidate labels', () {
    final full = UserSearchCandidate.fromJson(Map<String, dynamic>.from(ali))!;
    expect(full.title, 'Ali Hassan');
    expect(full.subtitle, '@ali');
    const bare = UserSearchCandidate(id: 'u1', username: 'ali');
    expect(bare.title, '@ali');
    expect(bare.subtitle, '');
  });
}
