// Widget-level regression tests for the Flutter-side audit fixes
// (C5, C7, C12, C16, C18, C19, C22).
import 'dart:convert';


import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nexus/l10n/l10n.dart';
import 'package:nexus/models/chat_models.dart';
import 'package:nexus/models/workspace_model.dart';
import 'package:nexus/screens/members_screen.dart';
import 'package:nexus/screens/new_conversation_screen.dart';
import 'package:nexus/screens/submission_management_screen.dart';
import 'package:nexus/services/workspace_service.dart';
import 'package:nexus/widgets/create_workspace_sheet.dart';
import 'package:nexus/widgets/join_workspace_sheet.dart';
import 'package:nexus/widgets/nexus_ui/nexus_ui.dart';

String jwtFor(String sub) {
  String part(Map<String, Object> m) =>
      base64Url.encode(utf8.encode(jsonEncode(m))).replaceAll('=', '');
  return '${part({'alg': 'none'})}.${part({'sub': sub, 'exp': 4102444800})}.s';
}

/// The pages animate their backdrop: settle with bounded pumps.
Future<void> settle(WidgetTester tester, [int frames = 12]) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 60));
  }
}

Widget app(Widget home, {Locale? locale}) => MaterialApp(
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: home,
    );

/// A screen that opens [sheet] and records what it closes with.
class SheetHost extends StatefulWidget {
  const SheetHost({super.key, required this.sheet, required this.onResult});
  final Widget sheet;
  final ValueChanged<Object?> onResult;
  @override
  State<SheetHost> createState() => _SheetHostState();
}

class _SheetHostState extends State<SheetHost> {
  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: TextButton(
            onPressed: () async {
              final r = await showModalBottomSheet<Object>(
                context: context,
                isScrollControlled: true,
                builder: (_) => widget.sheet,
              );
              widget.onResult(r);
            },
            child: const Text('open'),
          ),
        ),
      );
}

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({'access_token': jwtFor('me')});
  });

  group('C5: Join keeps the sheet, the code and shows why it failed', () {
    testWidgets('a wrong code: inline message, code kept, sheet stays open',
        (tester) async {
      Object? result = 'not closed';
      var calls = 0;
      await tester.pumpWidget(app(SheetHost(
        sheet: JoinWorkspaceSheet(onJoin: (code) async {
          calls++;
          throw WorkspaceServiceException('workspace not found', statusCode: 404);
        }),
        onResult: (r) => result = r,
      )));
      await tester.tap(find.text('open'));
      await settle(tester);
      await tester.enterText(find.byType(TextField), 'ZZZZ9999');
      await tester.pump();
      await tester.tap(find.text('Join'));
      await settle(tester);

      expect(calls, 1);
      expect(find.byType(JoinWorkspaceSheet), findsOneWidget, reason: 'still open');
      expect(find.byKey(const ValueKey('join-error')), findsOneWidget);
      expect(find.text('No workspace uses this code. Check it with the workspace admin.'),
          findsOneWidget);
      expect(find.text('workspace not found'), findsNothing,
          reason: 'never the raw server text');
      expect(tester.widget<TextField>(find.byType(TextField)).controller!.text,
          'ZZZZ9999');
      expect(result, 'not closed');
    });

    testWidgets('while joining the button shows progress; success closes with '
        'the workspace', (tester) async {
      Object? result;
      final joined = WorkspaceModel.fromJson({'id': 'w9', 'name': 'Physics'});
      await tester.pumpWidget(app(SheetHost(
        sheet: JoinWorkspaceSheet(onJoin: (code) async {
          await Future<void>.delayed(const Duration(milliseconds: 300));
          return joined;
        }),
        onResult: (r) => result = r,
      )));
      await tester.tap(find.text('open'));
      await settle(tester);
      await tester.enterText(find.byType(TextField), 'ABCD1234');
      await tester.pump();
      await tester.tap(find.text('Join'));
      await tester.pump(const Duration(milliseconds: 50));
      final button = tester.widget<NexusButton>(
          find.widgetWithText(NexusButton, 'Join').hitTestable().evaluate().isEmpty
              ? find.byType(NexusButton)
              : find.widgetWithText(NexusButton, 'Join'));
      expect(button.loading, isTrue);
      await settle(tester, 20);
      expect(result, same(joined));
    });
  });

  testWidgets('C5: Create keeps the form and shows why it failed',
      (tester) async {
    await tester.pumpWidget(app(SheetHost(
      sheet: CreateWorkspaceSheet(onCreate: (form) async {
        throw WorkspaceServiceException(
          'You don’t have permission to do that.',
          statusCode: 403,
        );
      }),
      onResult: (_) {},
    )));
    await tester.tap(find.text('open'));
    await settle(tester);
    await tester.enterText(find.byType(TextField).first, 'Advanced Physics');
    await tester.pump();
    await tester.ensureVisible(find.text('Create workspace').last);
    await tester.tap(find.text('Create workspace').last);
    await settle(tester);
    expect(find.byType(CreateWorkspaceSheet), findsOneWidget);
    expect(find.byKey(const ValueKey('create-error')), findsOneWidget);
    expect(find.text('Advanced Physics'), findsOneWidget, reason: 'name kept');
  });

  testWidgets('C22: points read as points, not a star rating', (tester) async {
    await tester.pumpWidget(app(const Scaffold(
      body: Center(child: NexusPointsChip(points: 10)),
    )));
    expect(find.text('10 points'), findsOneWidget);
    expect(find.byIcon(Icons.star_border_rounded), findsNothing);
  });

  testWidgets('C16: an icon button keeps its own accessibility node',
      (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(app(Scaffold(
      body: Column(children: [
        const Expanded(child: Text('Page')),
        NexusBrandIconButton(
          icon: Icons.add,
          tooltip: 'New conversation',
          onPressed: () {},
        ),
      ]),
    )));
    final labelled = find.bySemanticsLabel('New conversation');
    expect(labelled, findsOneWidget,
        reason: 'announced once (the tooltip no longer repeats it)');
    final node = tester.getSemantics(labelled);
    expect(node.label, 'New conversation');
    // Its own node with the button's bounds, not merged into the page.
    expect(node.rect.width, lessThan(100));
    expect(node.flagsCollection.isButton, isTrue);
    handle.dispose();
  });

  testWidgets('C12: Arabic is right-to-left with Arabic text', (tester) async {
    await tester.pumpWidget(app(
      SheetHost(sheet: const JoinWorkspaceSheet(), onResult: (_) {}),
      locale: const Locale('ar'),
    ));
    await tester.tap(find.text('open'));
    await settle(tester);
    expect(find.text('الانضمام إلى مساحة عمل'), findsOneWidget);
    expect(
      Directionality.of(tester.element(find.byType(JoinWorkspaceSheet))),
      TextDirection.rtl,
    );
  });

  // Round 4: a direct chat has no Create step any more (tapping a person
  // opens it), so C19 is pinned on the group picker: "Create group" stays
  // disabled until two people and a name are there.
  testWidgets('C19: Create group is disabled until it can succeed',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app(NewConversationScreen(
      initialType: ChatType.group,
      searchUsers: (q) async => [
        ChatUserSummary(id: 'u1', displayName: 'Gamal', username: '@gamal'),
        ChatUserSummary(id: 'u2', displayName: 'Hala', username: '@hala'),
      ],
      loadUserPhoto: (_) async => null,
      loadSuggestions: () async => const <ChatUserSummary>[],
    )));
    await settle(tester);
    NexusButton create() => tester
        .widget<NexusButton>(find.byKey(const ValueKey('create-group')));
    expect(create().onPressed, isNull, reason: 'nobody selected yet');

    Future<void> pick(String name) async {
      await tester.enterText(find.byType(TextField).at(1), 'ga');
      await tester.pump(const Duration(milliseconds: 400));
      await settle(tester);
      await tester.tap(find.text(name));
      await settle(tester);
    }

    await pick('Gamal');
    await pick('Hala');
    expect(create().onPressed, isNull, reason: 'no name yet');
    await tester.enterText(find.byType(TextField).first, 'Study group');
    await settle(tester);
    expect(create().onPressed, isNotNull);
  });

  testWidgets('C18: the only admin is told to promote someone instead of '
      'being offered Leave', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final service = WorkspaceService(client: MockClient((r) async {
      if (r.url.path.endsWith('/members')) {
        return http.Response(
            jsonEncode({
              'members': [
                {'user_id': 'me', 'role': 'ADMIN', 'name': 'Aline', 'email': 'a@x.edu'},
                {'user_id': 'u2', 'role': 'MEMBER', 'name': 'Gamal', 'email': 'g@x.edu'},
              ],
              'has_more': false,
            }),
            200);
      }
      return http.Response('{}', 404);
    }));
    await tester.pumpWidget(app(MembersScreen(
      workspace: WorkspaceModel.fromJson(
          {'id': 'w1', 'name': 'Networks', 'role': 'ADMIN'}),
      service: service,
    )));
    await settle(tester, 20);
    await tester.ensureVisible(find.text('Leave workspace'));
    await tester.tap(find.text('Leave workspace'));
    await settle(tester);
    expect(find.text('Promote an admin first'), findsOneWidget);
    expect(find.text('Leave'), findsNothing, reason: 'no Leave to press');
  });

  Future<void> openSubmissions(WidgetTester tester,
      {DateTime? deadline, Size size = const Size(1080, 2400)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final service = WorkspaceService(client: MockClient((r) async {
      final path = r.url.path;
      if (path.endsWith('/submissions')) {
        return http.Response(
            jsonEncode({
              'submissions': [
                {'id': 's1', 'task_id': 't1', 'user_id': 'u1', 'status': 'GRADED', 'grade': 10,
                  'feedback': 'good job',
                  'attachments': [
                    {'id': 'a1', 'asset_id': 'x1', 'file_name': 'Gmail - JAC-ECC2026 final report.pdf', 'file_type': 'application/pdf'},
                  ]},
              ],
              'has_more': false,
            }),
            200);
      }
      if (path.endsWith('/members')) {
        return http.Response(
            jsonEncode({
              'members': [
                {'user_id': 'me', 'role': 'ADMIN', 'name': 'Aline'},
                {'user_id': 'u1', 'role': 'MEMBER', 'name': 'Gamal'},
                {'user_id': 'u2', 'role': 'MEMBER', 'name': 'Mona'},
                {'user_id': 'u3', 'role': 'MEMBER', 'name': 'Mo'},
              ],
              'has_more': false,
            }),
            200);
      }
      return http.Response('{}', 404);
    }));
    await tester.pumpWidget(app(SubmissionManagementScreen(
      workspace: WorkspaceModel.fromJson({'id': 'w1', 'name': 'Networks'}),
      task: WorkspaceTask(
        id: 't1',
        workspaceId: 'w1',
        title: 'task1',
        description: '',
        createdBy: 'me',
        points: 10,
        visibility: 'PUBLIC',
        isDelivered: true,
        deadline: deadline,
      ),
      service: service,
    )));
    await settle(tester, 25);
  }

  testWidgets('C7: submission stats count students; after the deadline who '
      'has not submitted is Missing', (tester) async {
    await openSubmissions(tester,
        deadline: DateTime.now().subtract(const Duration(days: 1)));

    // It said "100%" (1 of 1 submissions graded) with 2 students missing.
    expect(find.text('33%'), findsOneWidget);
    expect(find.text('1 of 3'), findsOneWidget);
    expect(find.text('100%'), findsNothing);

    // Three tabs (no "All"), opening on "To review".
    expect(find.text('All'), findsNothing);
    expect(find.text('To review'), findsOneWidget);
    await tester.tap(find.text('Missing'));
    await settle(tester);
    expect(find.text('Mona'), findsOneWidget, reason: 'a name, not "Member"');
    expect(find.text('Mo'), findsOneWidget);
    expect(find.byKey(const ValueKey('not-submitted-u1')), findsNothing);
    expect(find.byKey(const ValueKey('not-yet-hint')), findsNothing);
  });

  testWidgets('C7: a long attachment name fits beside Review again on a '
      'narrow phone', (tester) async {
    // 345 dp wide, as in the reported screenshot (the chip overflowed).
    await openSubmissions(tester,
        deadline: DateTime.now().subtract(const Duration(days: 1)),
        size: const Size(1035, 2400));
    await tester.tap(find.text('Reviewed').last);
    await settle(tester);
    expect(find.text('Review again'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final (label, deadline) in [
    ('before the deadline', DateTime.now().add(const Duration(days: 2))),
    ('with no deadline', null),
  ]) {
    testWidgets('C7: $label nobody is Missing yet', (tester) async {
      await openSubmissions(tester, deadline: deadline);
      expect(find.text('Missing'), findsNothing);
      await tester.tap(find.text('Not yet'));
      await settle(tester);
      expect(find.text('Mona'), findsOneWidget);
      expect(find.text('Not handed in yet'), findsNWidgets(2));
      expect(find.byKey(const ValueKey('not-yet-hint')), findsOneWidget);
    });
  }
}
