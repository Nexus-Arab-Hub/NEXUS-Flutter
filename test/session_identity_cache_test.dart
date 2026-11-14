import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/local_storage/app_database.dart';
import 'package:nexus/services/token_storage.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Unsigned JWT: TokenStorage only reads the `sub` claim.
String jwtFor(String sub) {
  String part(Map<String, Object> m) =>
      base64Url.encode(utf8.encode(jsonEncode(m))).replaceAll('=', '');
  return '${part({'alg': 'none'})}.${part({'sub': sub, 'exp': 4102444800})}.s';
}

void main() {
  late Database db;
  late Directory docs;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    // Where a real (re)open puts nexus_chat_<user>.db.
    docs = await Directory.systemTemp.createTemp('session_identity_test');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => docs.path,
    );
  });

  tearDownAll(() async {
    if (await docs.exists()) await docs.delete(recursive: true);
  });

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({'access_token': jwtFor('me')});
    db = await databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: AppDatabase.schemaVersion,
        onConfigure: AppDatabase.configureConnection,
        onCreate: (db, v) => AppDatabase.createSchema(db),
      ),
    );
    AppDatabase.instance.attachDatabaseForTesting(db, 'me');
  });

  tearDown(() async {
    await AppDatabase.instance.close();
  });

  test('once confirmed, DAO access does not re-read the stored token',
      () async {
    expect(await AppDatabase.instance.database, same(db));

    // Change the stored token behind TokenStorage's back. If the hot path
    // still read secure storage it would now see another user.
    FlutterSecureStorage.setMockInitialValues(
      {'access_token': jwtFor('someone-else')},
    );
    for (var i = 0; i < 20; i++) {
      expect(await AppDatabase.instance.database, same(db));
    }
  });

  test('the first access after attaching still confirms the owner', () async {
    FlutterSecureStorage.setMockInitialValues({'access_token': jwtFor('other')});
    // Owner mismatch: the "me" handle is never handed out; other's own
    // database is opened instead.
    final opened = await AppDatabase.instance.database;
    expect(opened, isNot(same(db)));
    expect(opened.path, endsWith('nexus_chat_other.db'));
  });

  test('logout (clearTokens) stops access to the open database', () async {
    expect(await AppDatabase.instance.database, same(db));

    await TokenStorage().clearTokens();

    await expectLater(
      AppDatabase.instance.database,
      throwsA(isA<StateError>()),
    );
  });

  test('switching account (saveTokens) re-checks the owner: the previous '
      "user's database is never returned", () async {
    expect(await AppDatabase.instance.database, same(db));

    await TokenStorage().saveTokens(
      accessToken: jwtFor('other'),
      refreshToken: 'r',
    );

    final opened = await AppDatabase.instance.database;
    expect(opened, isNot(same(db)));
    expect(opened.path, endsWith('nexus_chat_other.db'));
    expect(db.isOpen, isFalse, reason: "the previous user's handle is closed");
  });

  test('a token refresh for the same user keeps using the open database',
      () async {
    expect(await AppDatabase.instance.database, same(db));

    await TokenStorage().saveTokens(
      accessToken: jwtFor('me'),
      refreshToken: 'r2',
    );

    expect(await AppDatabase.instance.database, same(db));
  });
}
