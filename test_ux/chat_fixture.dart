// Chat fixture for the UX harness: a few direct and group conversations
// with realistic history, written into the in-memory local database so the
// chat list and the conversation render cache-first (the server and the
// socket stay unreachable).
import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nexus/local_storage/app_database.dart';
import 'package:nexus/services/auth_session.dart';
import 'package:nexus/services/chat_connection_manager.dart';
import 'package:nexus/services/chat_service.dart';
import 'package:nexus/services/workspace_service.dart';

class _Offline implements ConnectivitySource {
  @override
  Future<bool> isOnline() async => false;
  @override
  Stream<bool> get onlineChanges => const Stream.empty();
}

/// Server never answers: the screens show what is cached.
final MockClient _silent =
    MockClient((_) => Completer<http.Response>().future);

ChatService fixtureChatService() => ChatService(
      client: _silent,
      workspace: WorkspaceService(client: _silent),
      authSession: AuthSession(() async {}),
      connectivityFactory: () => _Offline(),
      webSocketConnector: (url, headers) =>
          Future<WebSocket>.error(const SocketException('offline')),
    );

bool _seeded = false;

Future<void> seedChats() async {
  if (_seeded) return;
  _seeded = true;
  final db = await AppDatabase.instance.database;
  final now = DateTime.now();
  String at(Duration ago) => now.subtract(ago).toUtc().toIso8601String();
  final fetched = now.toUtc().toIso8601String();

  final users = {
    'me': ('sara.k', 'Sara Khalil'),
    'lina': ('lina', 'Lina Saleh'),
    'omar': ('omar', 'Omar Haddad'),
    'rami': ('rami', 'Rami Khoury'),
    'yara': ('yara', 'Yara Nasser'),
    'dr': ('dr.mansour', 'Dr. Mansour'),
  };
  for (final e in users.entries) {
    await db.insert('users', {
      'id': e.key,
      'username': e.value.$1,
      'display_name': e.value.$2,
      'fetched_at': fetched,
    });
  }

  Future<void> conv(
    String id,
    String type,
    String title,
    List<String> members,
    List<(String sender, String text, Duration ago)> msgs, {
    int unread = 0,
  }) async {
    await db.insert('conversations', {
      'id': id,
      'type': type,
      'title': title,
      'created_at': at(const Duration(days: 30)),
    });
    for (final m in members) {
      await db.insert('conversation_members', {
        'conversation_id': id,
        'user_id': m,
        'role': m == 'me' ? 'OWNER' : 'MEMBER',
        'joined_at': at(const Duration(days: 30)),
        'last_read_seq_id': m == 'me' ? msgs.length - unread : msgs.length,
        'last_synced_seq_id': msgs.length,
      });
    }
    for (var i = 0; i < msgs.length; i++) {
      final (sender, text, ago) = msgs[i];
      await db.insert('messages', {
        'local_id': '$id-m$i',
        'conversation_id': id,
        'sender_id': sender,
        'seq_id': i + 1,
        'text': text,
        'status': sender == 'me' ? 'READ' : 'DELIVERED',
        'created_at': at(ago),
        'updated_at': at(ago),
      });
    }
  }

  const m = Duration(minutes: 1);
  await conv('c-lina', 'DIRECT', 'Lina Saleh', ['me', 'lina'], [
    ('lina', 'Hey! Did you finish the subnetting worksheet?', m * 95),
    ('me', 'Almost, stuck on question 4', m * 93),
    ('me', 'The /27 one with 6 subnets', m * 93),
    ('lina', 'Oh that one is tricky', m * 90),
    ('lina', 'You need to borrow 3 bits, so the block size is 32. '
        'Start from .0 and count up: .0, .32, .64…', m * 90),
    ('me', 'Ahh that makes sense now, thank you 🙏', m * 60),
    ('lina', 'Want to go over the rest together tomorrow before the lab?',
        m * 12),
    ('lina', 'Library, 10am?', m * 11),
  ], unread: 2);
  await conv('c-study', 'GROUP', 'Networks study group',
      ['me', 'lina', 'omar', 'yara'], [
    ('omar', 'I uploaded last year\'s midterm to the drive', m * 300),
    ('yara', 'Lifesaver 🙌', m * 290),
    ('me', 'Does anyone have the solutions for Q3?', m * 200),
    ('omar', 'Not yet, I\'ll ask Dr. Mansour in office hours', m * 190),
    ('yara', 'Meeting Thursday at 6 in library room 2?', m * 40),
    ('lina', 'Works for me', m * 35),
  ], unread: 3);
  await conv('c-dr', 'DIRECT', 'Dr. Mansour', ['me', 'dr'], [
    ('me', 'Good morning Doctor, could I submit the lab report on Sunday?',
        const Duration(days: 1, hours: 3)),
    ('dr', 'Yes, Sunday before noon is fine.',
        const Duration(days: 1, hours: 2)),
  ]);
  await conv('c-rami', 'DIRECT', 'Rami Khoury', ['me', 'rami'], [
    ('rami', 'Are you joining the SE project team?',
        const Duration(days: 2)),
    ('me', 'Yes! Count me in', const Duration(days: 2)),
  ]);
  await conv('c-se', 'GROUP', 'SE project · Team 4',
      ['me', 'rami', 'yara', 'omar'], [
    ('rami', 'Proposal draft is in the doc, please review by Friday',
        const Duration(days: 4)),
  ]);
}
