// UX snapshot harness: renders real Nexus screens with a fake backend and
// real fonts, so every screen can be reviewed as an image. Not part of the
// regular suite (lives outside test/). Run:
//   flutter test test_ux --update-goldens
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:nexus/widgets/nexus_ui/nexus_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nexus/l10n/app_localizations.dart';
import 'package:nexus/local_storage/app_database.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _sdkFonts = 'C:/flutter/bin/cache/artifacts/material_fonts';
const _winFonts = 'C:/Windows/Fonts';

Future<void> _load(String family, List<String> paths) async {
  final loader = FontLoader(family);
  var any = false;
  for (final p in paths) {
    final f = File(p);
    if (!f.existsSync()) continue;
    loader.addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())));
    any = true;
  }
  if (any) await loader.load();
}

/// In-memory local database (the app's SQLite cache) for the screens.
Future<void> attachMemoryDb() async {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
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
}

/// Real glyphs instead of the test font's boxes.
Future<void> loadUxFonts() async {
  final roboto = [
    '$_sdkFonts/roboto-regular.ttf',
    '$_sdkFonts/roboto-medium.ttf',
    '$_sdkFonts/roboto-bold.ttf',
    '$_sdkFonts/roboto-black.ttf',
    '$_sdkFonts/roboto-light.ttf',
  ];
  await _load('Roboto', roboto);
  // Stand-in for the runtime-downloaded Source Serif 4 (same genre).
  await _load('Source Serif 4', [
    '$_winFonts/georgia.ttf',
    '$_winFonts/georgiab.ttf',
  ]);
  await _load('MaterialIcons', ['$_sdkFonts/materialicons-regular.otf']);
  // Bundled UI faces (if the app ships them).
  for (final dir in [Directory('assets/fonts')]) {
    if (!dir.existsSync()) continue;
    final byFamily = <String, List<String>>{};
    for (final f in dir.listSync().whereType<File>()) {
      final name = f.uri.pathSegments.last;
      if (!name.endsWith('.ttf') && !name.endsWith('.otf')) continue;
      final family = name.split('-').first;
      byFamily.putIfAbsent(family, () => []).add(f.path);
    }
    for (final e in byFamily.entries) {
      await _load(e.key, e.value);
    }
  }
}

/// Phone viewport (iPhone 14-ish) at 2x.
void phone(WidgetTester tester, {Size size = const Size(390, 844)}) {
  tester.view.devicePixelRatio = 2;
  tester.view.physicalSize = size * 2;
  tester.view.padding = const FakeViewPadding(top: 47 * 2, bottom: 34 * 2);
  addTearDown(tester.view.reset);
}

Widget app(Widget home, {Locale locale = const Locale('en')}) => MaterialApp(
      debugShowCheckedModeBanner: false,
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      // Same Material theme as the app (palette-derived), Roboto for the
      // renderer.
      theme: NexusMaterialTheme.of(NexusPalette.light).copyWith(
        textTheme: NexusMaterialTheme.of(NexusPalette.light)
            .textTheme
            .apply(fontFamily: 'Roboto'),
      ),
      home: home,
    );

Future<void> settle(WidgetTester tester, [int frames = 25]) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 80));
  }
}

Future<void> snap(WidgetTester tester, String name) async {
  debugDisableShadows = false;
  await settle(tester, 4);
  await expectLater(
    find.byType(MaterialApp).first,
    matchesGoldenFile('shots/$name.png'),
  );
  debugDisableShadows = true;
}

String jwtFor(String sub) {
  String part(Map<String, Object> m) =>
      base64Url.encode(utf8.encode(jsonEncode(m))).replaceAll('=', '');
  return '${part({'alg': 'none'})}.${part({'sub': sub, 'exp': 4102444800})}.s';
}

final _now = DateTime.now();
String _iso(Duration d) => _now.add(d).toUtc().toIso8601String();

/// One fake backend for every service.
final MockClient fakeBackend = MockClient((request) async {
  final path = request.url.path;
  http.Response ok(Object body) => http.Response(jsonEncode(body), 200,
      headers: {'content-type': 'application/json'});

  if (path.endsWith('/api/v1/workspaces') && request.method == 'GET') {
    return ok({
      'workspaces': [
        {
          'id': 'w1',
          'name': 'Computer Networks',
          'description': 'Layers, routing and subnetting, with weekly labs.',
          'members_count': 48,
          'owner_id': 'u9',
          'role': 'MEMBER',
        },
        {
          'id': 'w2',
          'name': 'Software Engineering',
          'description': 'A semester-long team project: plan, build and ship.',
          'members_count': 32,
          'owner_id': 'me',
          'role': 'ADMIN',
        },
        {
          'id': 'w4',
          'name': 'Linear Algebra',
          'description': 'Vectors, matrices and their applications.',
          'members_count': 64,
          'owner_id': 'u5',
          'role': 'MEMBER',
        },
        {
          'id': 'w5',
          'name': 'Study group: Algorithms',
          'description': 'Weekly problem sets and mock interviews.',
          'members_count': 9,
          'owner_id': 'me',
          'role': 'ADMIN',
        },
        {
          'id': 'w3',
          'name': 'Arabic Literature',
          'description': '',
          'members_count': 21,
          'owner_id': 'u7',
          'role': 'MEMBER',
        },
      ],
    });
  }
  if (path.contains('/tasks') && request.method == 'GET') {
    return ok({
      'tasks': [
        {
          'id': 't1',
          'workspace_id': 'w1',
          'title': 'Lab 4 — Subnetting worksheet',
          'description': 'Solve the 12 subnetting exercises.',
          'deadline': _iso(const Duration(hours: 20)),
          'points': 10,
          'created_by': 'u9',
          'is_delivered': true,
        },
        {
          'id': 't2',
          'workspace_id': 'w1',
          'title': 'Project proposal',
          'description': 'Two pages, PDF.',
          'deadline': _iso(const Duration(days: 4)),
          'points': 20,
          'created_by': 'u9',
          'is_delivered': true,
        },
        {
          'id': 't3',
          'workspace_id': 'w1',
          'title': 'Reading quiz 2',
          'deadline': _iso(const Duration(days: -2)),
          'points': 5,
          'created_by': 'u9',
          'is_delivered': true,
        },
      ],
    });
  }
  if (path.contains('/announcements') && request.method == 'GET') {
    return ok({
      'announcements': [
        {
          'id': 'a1',
          'workspace_id': 'w1',
          'title': 'Midterm moved to Thursday',
          'content': 'Room B-204, 10:00. Bring your student ID.',
          'created_at': _iso(const Duration(hours: -3)),
          'is_pinned': true,
          'created_by_name': 'Dr. Omar Haddad',
        },
        {
          'id': 'a2',
          'workspace_id': 'w1',
          'title': 'Slides for week 6 uploaded',
          'content': 'See the Materials section.',
          'created_by_name': 'Lina Mansour',
          'created_at': _iso(const Duration(days: -1)),
        },
      ],
    });
  }
  if (path.contains('/members')) {
    return ok({
      'members': [
        {'id': 'm1', 'user_id': 'u9', 'name': 'Dr. Omar Haddad', 'role': 'ADMIN', 'email': 'omar@uni.edu'},
        {'id': 'm2', 'user_id': 'me', 'name': 'Sara Khalil', 'role': 'MEMBER', 'email': 'sara@uni.edu'},
        {'id': 'm3', 'user_id': 'u3', 'name': 'Lina Mansour', 'role': 'MODERATOR', 'email': 'lina@uni.edu'},
        {'id': 'm4', 'user_id': 'u4', 'name': 'Yousef Amr', 'role': 'MEMBER', 'email': 'yousef@uni.edu'},
        {'id': 'm5', 'user_id': 'u5', 'name': 'Maya Saleh', 'role': 'MEMBER', 'email': 'maya@uni.edu'},
        {'id': 'm6', 'user_id': 'u6', 'name': 'Karim Nassar', 'role': 'MEMBER', 'email': 'karim@uni.edu'},
        {'id': 'm7', 'user_id': 'u7', 'name': 'Huda Ali', 'role': 'MEMBER', 'email': 'huda@uni.edu'},
        {'id': 'm8', 'user_id': 'u8', 'name': 'Omar Zaki', 'role': 'MEMBER', 'email': 'zaki@uni.edu'},
        {'id': 'm9', 'user_id': 'u10', 'name': 'Rana Fares', 'role': 'MEMBER', 'email': 'rana@uni.edu'},
      ],
    });
  }
  if (path.endsWith('/role')) return ok({'role': 'MEMBER'});
  if (RegExp(r'/api/v1/workspaces/w\d$').hasMatch(path)) {
    return ok({
      'workspace': {
        'id': path.split('/').last,
        'name': 'Computer Networks',
        'description': 'CS 341 · Spring',
        'members_count': 48,
        'invite_code': 'NET-4821',
      },
      'caller_role': 'MEMBER',
    });
  }
  if (path.contains('/users/privacy-settings')) {
    return ok({'last_seen': 'EVERYONE', 'profile_photo': 'EVERYONE'});
  }
  if (path.contains('/api/v1/users')) {
    return ok({
      'id': 'me',
      'username': 'sara.k',
      'display_name': 'Sara Khalil',
      'email': 'sara@uni.edu',
      'bio': 'CS junior, networks and distributed systems',
    });
  }
  if (path.contains('/conversations')) {
    return ok({'conversations': []});
  }
  return http.Response('{}', 404);
});
