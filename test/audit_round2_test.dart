import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nexus/l10n/app_localizations_ar.dart';
import 'package:nexus/local_storage/app_database.dart';
import 'package:nexus/l10n/app_localizations_en.dart';
import 'package:nexus/models/workspace_model.dart';
import 'package:nexus/screens/workspace_overview_screen.dart';
import 'package:nexus/services/workspace_service.dart';
import 'package:nexus/utils/date_formatting.dart';
import 'package:nexus/widgets/chat_theme.dart';
import 'package:nexus/widgets/current_user_avatar.dart';
import 'package:nexus/widgets/locked_next_step.dart';
import 'package:nexus/widgets/nexus_ui/nexus_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

String _jwt(String sub) {
  String part(Map<String, dynamic> m) =>
      base64Url.encode(utf8.encode(jsonEncode(m))).replaceAll('=', '');
  return '${part({'alg': 'none'})}.${part({'sub': sub, 'exp': 4102444800})}.s';
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('ar');
    await initializeDateFormatting('en');
  });

  group('N2: chat list time is localized', () {
    final now = DateTime(2026, 12, 16, 18);
    final en = AppLocalizationsEn();
    final ar = AppLocalizationsAr();

    test('yesterday and weekdays follow the language', () {
      final yesterday = DateTime(2026, 12, 15, 9);
      final friday = DateTime(2026, 12, 11, 9);
      expect(formatChatListTime(yesterday, en, now: now), 'Yesterday');
      expect(formatChatListTime(yesterday, ar, now: now), 'أمس');
      expect(formatChatListTime(friday, en, now: now), 'Fri');
      expect(formatChatListTime(friday, ar, now: now), isNot('Fri'));
      expect(
        formatChatListTime(friday, ar, now: now),
        isNot(contains(RegExp('[A-Za-z]'))),
      );
    });

    test('today shows the time; older dates show the date', () {
      // intl puts a narrow no-break space before AM/PM.
      expect(
        formatChatListTime(
          DateTime(2026, 12, 16, 9, 5),
          en,
          now: now,
        ).replaceAll('\u202f', ' '),
        '9:05 AM',
      );
      expect(formatChatListTime(DateTime(2026, 12, 1), en, now: now), 'Dec 1');
    });
  });

  group('N3: one digit style', () {
    test('Arabic dates use 0-9, like counts and the chat clock', () {
      final text = formatDeadlineDate(
        DateTime(2026, 12, 23, 19, 59),
        'ar',
        now: DateTime(2026, 12, 16),
      );
      expect(text, contains('23'));
      expect(text, contains('7:59'));
      expect(text, isNot(contains(RegExp('[٠-٩۰-۹]'))));
    });

    test('latinDigits maps Arabic-Indic and Persian digits only', () {
      expect(latinDigits('١٦ ديسمبر ۲۰۲۶'), '16 ديسمبر 2026');
      expect(latinDigits('Dec 16'), 'Dec 16');
    });
  });

  group('N4: one deadline tone rule', () {
    final now = DateTime(2026, 12, 16, 12);
    test('urgency only: red overdue, amber within two days, else neutral', () {
      expect(
        nexusDeadlineTone(DateTime(2026, 12, 15), now: now),
        NexusTone.danger,
      );
      expect(
        nexusDeadlineTone(DateTime(2026, 12, 17, 9), now: now),
        NexusTone.amber,
      );
      // Later this week: no extra blue "this week" colour any more.
      expect(
        nexusDeadlineTone(DateTime(2026, 12, 19, 9), now: now),
        NexusTone.neutral,
      );
      expect(
        nexusDeadlineTone(DateTime(2026, 12, 30), now: now),
        NexusTone.neutral,
      );
    });
  });

  group('N1: people preview faces', () {
    setUp(() async {
      FlutterSecureStorage.setMockInitialValues({'access_token': _jwt('me')});
      SharedPreferences.setMockInitialValues({});
      // The names lookup also caches the users locally.
      sqfliteFfiInit();
      final db = await databaseFactoryFfi.openDatabase(
        inMemoryDatabasePath,
        options: OpenDatabaseOptions(
          version: AppDatabase.schemaVersion,
          singleInstance: false,
          onConfigure: AppDatabase.configureConnection,
          onCreate: (db, v) => AppDatabase.createSchema(db),
        ),
      );
      AppDatabase.instance.attachDatabaseForTesting(db, 'me');
    });
    tearDown(() async {
      await AppDatabase.instance.close();
    });

    Future<void> pump(
      WidgetTester tester, {
      required bool namesKnown,
      double height = 1600,
    }) async {
      final service = WorkspaceService(
        client: MockClient((request) async {
          final path = request.url.path;
          if (path == '/api/v1/workspaces/w1') {
            return http.Response(
              jsonEncode({
                'workspace': {'id': 'w1', 'name': 'Networks', 'owner_id': 'b'},
                'caller_role': 'MEMBER',
              }),
              200,
            );
          }
          if (path.endsWith('/role')) {
            return http.Response(jsonEncode({'role': 'MEMBER'}), 200);
          }
          if (path.endsWith('/members')) {
            // The member list carries ids and roles, but no names.
            return http.Response(
              jsonEncode({
                'members': [
                  for (final id in ['u1', 'u2', 'u3'])
                    {'id': 'm$id', 'user_id': id, 'role': 'MEMBER'},
                ],
              }),
              200,
            );
          }
          if (path.endsWith('/users/summaries') && namesKnown) {
            return http.Response(
              jsonEncode({
                'users': [
                  {'id': 'u1', 'display_name': 'Gamal Asran'},
                  {'id': 'u2', 'display_name': 'Sandy'},
                  {'id': 'u3', 'display_name': 'Amgad'},
                ],
              }),
              200,
            );
          }
          if (path.endsWith('/tasks')) {
            return http.Response(jsonEncode({'tasks': []}), 200);
          }
          if (path.endsWith('/announcements')) {
            return http.Response(jsonEncode({'announcements': []}), 200);
          }
          return http.Response('{}', 404);
        }),
      );
      tester.view.devicePixelRatio = 2;
      tester.view.physicalSize = Size(390, height) * 2;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: WorkspaceOverviewScreen(
            workspace: WorkspaceModel.fromJson({
              'id': 'w1',
              'name': 'Networks',
            }),
            service: service,
          ),
        ),
      );
      // Real async work (secure storage, JSON) needs real time to finish.
      for (var i = 0; i < 20; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    Future<void> close(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 2));
    }

    testWidgets('names from the batch become real initials', (tester) async {
      await pump(tester, namesKnown: true);
      final faces = find.byKey(const ValueKey('ws-people-students'));
      expect(faces, findsOneWidget);
      for (final initials in ['GA', 'SA', 'AM']) {
        expect(
          find.descendant(of: faces, matching: find.text(initials)),
          findsOneWidget,
          reason: initials,
        );
      }
      expect(
        find.descendant(of: faces, matching: find.text('ME')),
        findsNothing,
      );
      await close(tester);
    });

    testWidgets('N7: header title waits until the band scrolls away', (
      tester,
    ) async {
      await pump(tester, namesKnown: true, height: 640);
      double opacity() => tester
          .widget<AnimatedOpacity>(
            find.byKey(const ValueKey('ws-topbar-title')),
          )
          .opacity;
      expect(opacity(), 0, reason: 'the band shows the name');
      await tester.drag(
        find.byKey(const PageStorageKey('ws-overview')),
        const Offset(0, -400),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(opacity(), 1);
      await tester.drag(
        find.byKey(const PageStorageKey('ws-overview')),
        const Offset(0, 600),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(opacity(), 0);
      await close(tester);
    });

    testWidgets('no name known: a person glyph, never "ME"', (tester) async {
      await pump(tester, namesKnown: false);
      final faces = find.byKey(const ValueKey('ws-people-students'));
      expect(
        find.descendant(of: faces, matching: find.text('ME')),
        findsNothing,
      );
      expect(
        find.descendant(of: faces, matching: find.byIcon(Icons.person_rounded)),
        findsNWidgets(3),
      );
      await close(tester);
    });
  });

  testWidgets('N5: the search field is one sunk pill with a clear button', (
    tester,
  ) async {
    final controller = TextEditingController();
    final changes = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: NexusSearchField(
            controller: controller,
            hint: 'Search',
            onChanged: changes.add,
          ),
        ),
      ),
    );
    expect(tester.getSize(find.byType(NexusSearchField)).height, 48);
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.decoration!.filled, isTrue);
    expect(field.decoration!.enabledBorder!.borderSide, BorderSide.none);
    expect(find.byIcon(Icons.close_rounded), findsNothing);
    await tester.enterText(find.byType(TextField), 'net');
    await tester.pump();
    await tester.tap(find.byIcon(Icons.close_rounded));
    await tester.pump();
    expect(controller.text, '');
    expect(changes.last, '');
  });

  testWidgets('N11: rows inside a NexusListGroup draw flat, others keep '
      'their card', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: NexusScope(
            palette: NexusPalette.light,
            child: Column(
              children: [
                NexusListGroup(
                  children: [
                    NexusActionRow(icon: Icons.translate_rounded, title: 'A'),
                    NexusActionRow(icon: Icons.translate_rounded, title: 'B'),
                  ],
                ),
                const NexusActionRow(icon: Icons.translate_rounded, title: 'C'),
              ],
            ),
          ),
        ),
      ),
    );
    final group = find.byType(NexusListGroup);
    // A flat GlassSurface builds straight into a reset NexusGroupedScope.
    bool hasCard(String title) {
      final glass = find
          .ancestor(of: find.text(title), matching: find.byType(GlassSurface))
          .evaluate()
          .last;
      Widget? built;
      glass.visitChildren((child) => built = child.widget);
      return built is! NexusGroupedScope;
    }

    expect(
      find.descendant(of: group, matching: find.text('A')),
      findsOneWidget,
    );
    expect(hasCard('A'), isFalse);
    expect(hasCard('B'), isFalse);
    expect(hasCard('C'), isTrue);
    expect(find.byKey(const ValueKey('list-group-divider-1')), findsOneWidget);
  });

  test('N8: dark chat surfaces are the warm night neutrals', () {
    const p = NexusPalette.night;
    final received = ChatColors.received(p);
    // Warm = red channel at least the blue channel (the old grey was blue).
    expect(
      (received.r * 255).round(),
      greaterThanOrEqualTo((received.b * 255).round()),
    );
    expect(ChatColors.barLine(p), p.glassBorder);
  });

  testWidgets('N13: the header avatar is a 48 dp Profile button', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: Center(child: CurrentUserAvatar(radius: 20))),
      ),
    );
    final node = find.bySemanticsLabel('Profile');
    expect(node, findsOneWidget);
    expect(
      tester.getSemantics(node),
      matchesSemantics(label: 'Profile', isButton: true, hasTapAction: true),
    );
    final size = tester.getSize(find.byType(CurrentUserAvatar));
    expect(size.width, greaterThanOrEqualTo(48));
    expect(size.height, greaterThanOrEqualTo(48));
    handle.dispose();
  });

  testWidgets('C3: a locked submission offers the next step', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: LockedNextStep(instructorId: 'teacher-1')),
      ),
    );
    expect(find.text(AppLocalizationsEn().lockedNextStep), findsOneWidget);
    expect(
      find.byKey(const ValueKey('locked-message-instructor')),
      findsOneWidget,
    );

    // No known instructor: the advice stays, the button does not.
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: LockedNextStep(instructorId: ' ')),
      ),
    );
    expect(find.text(AppLocalizationsEn().lockedNextStep), findsOneWidget);
    expect(
      find.byKey(const ValueKey('locked-message-instructor')),
      findsNothing,
    );
  });

  testWidgets('B4: the header avatar is the same 48 dp ringed circle as '
      'the bell', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: Center(child: CurrentUserAvatar(radius: 20))),
      ),
    );
    final ring = tester
        .widgetList<Container>(
          find.descendant(
            of: find.byType(CurrentUserAvatar),
            matching: find.byType(Container),
          ),
        )
        .map((c) => c.foregroundDecoration)
        .whereType<BoxDecoration>()
        .single;
    expect(ring.shape, BoxShape.circle);
    expect(ring.border, isNotNull);
    expect(tester.getSize(find.byType(ClipOval)), const Size(48, 48));
  });

  testWidgets('C3: Message the instructor opens that instructor\'s chat, '
      'under their real name', (tester) async {
    final opened = <(String, String)>[];
    Future<void> recorder(
      BuildContext context, {
      required String userId,
      required String name,
    }) async => opened.add((userId, name));

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LockedNextStep(
            instructorId: 'teacher-1',
            resolveName: (id) async =>
                id == 'teacher-1' ? 'Ahmed Bayoumi' : null,
            openChat: recorder,
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('locked-message-instructor')));
    await tester.pumpAndSettle();
    expect(opened, [('teacher-1', 'Ahmed Bayoumi')]);

    // The lookup fails: the chat still opens, with the generic label.
    opened.clear();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LockedNextStep(
            instructorId: 'teacher-1',
            resolveName: (_) async => throw Exception('offline'),
            openChat: recorder,
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('locked-message-instructor')));
    await tester.pumpAndSettle();
    expect(opened, [('teacher-1', AppLocalizationsEn().instructor)]);
  });

  testWidgets('large text (2.0x): segmented filters share one scale and '
      'never cut labels', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 200);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(360, 200),
            textScaler: TextScaler.linear(2),
          ),
          child: Scaffold(
            body: NexusScope(
              palette: NexusPalette.light,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: NexusSegmentedTabs(
                  labels: const ['Active', 'Archived', 'All'],
                  counts: const [2, 0, 2],
                  selected: 0,
                  onChanged: (_) {},
                ),
              ),
            ),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    // Full labels, no ellipsis.
    for (final label in ['Active', 'Archived', 'All']) {
      final text = tester.widget<Text>(find.text(label));
      expect(text.overflow, isNot(TextOverflow.ellipsis));
    }
    // One shared scale, above normal size, below the requested 2.0.
    final scales = [
      for (final label in ['Active', 'Archived', 'All'])
        MediaQuery.textScalerOf(tester.element(find.text(label))).scale(1),
    ];
    expect(scales.toSet(), hasLength(1));
    expect(scales.first, greaterThanOrEqualTo(1));
    expect(scales.first, lessThan(2));
  });
}
