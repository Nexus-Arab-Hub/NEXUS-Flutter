// Regression tests for the Flutter-side audit fixes (C3, C6, C9, C10, C12,
// C13, C14, C20, C24). Widget-level checks are in audit_fixes_widget_test.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nexus/l10n/l10n.dart';
import 'package:nexus/models/task_status.dart';
import 'package:nexus/models/workspace_model.dart';
import 'package:nexus/services/chat_service.dart';
import 'package:nexus/services/workspace_service.dart';
import 'package:nexus/utils/date_formatting.dart';
import 'package:nexus/utils/log_redaction.dart';
import 'package:nexus/utils/user_messages.dart';
import 'package:nexus/widgets/join_workspace_sheet.dart';

final en = lookupAppLocalizations(const Locale('en'));
final ar = lookupAppLocalizations(const Locale('ar'));

WorkspaceTask task({
  String id = 't1',
  String createdBy = 'teacher',
  DateTime? deadline,
  bool delivered = true,
  String status = '',
}) =>
    WorkspaceTask(
      id: id,
      workspaceId: 'w1',
      title: 'Task',
      description: '',
      createdBy: createdBy,
      deadline: deadline,
      points: 10,
      visibility: 'PUBLIC',
      isDelivered: delivered,
      submissionStatus: status,
    );

void main() {
  final now = DateTime(2026, 11, 28, 12);

  group('C3 / C6: one task status for every screen', () {
    test('a task is never the deadline of who manages it', () {
      final t = task(createdBy: 'me');
      expect(managesTask(t, role: WorkspaceRole.member, userId: 'me'), isTrue,
          reason: 'the author');
      expect(managesTask(task(), role: WorkspaceRole.admin, userId: 'me'), isTrue);
      expect(managesTask(task(), role: WorkspaceRole.moderator, userId: 'me'),
          isTrue);
      expect(managesTask(task(), role: WorkspaceRole.member, userId: 'me'),
          isFalse);
    });

    test('staff see Draft / Published / Closed', () {
      expect(taskStage(task(delivered: false), manager: true, now: now),
          TaskStage.draft);
      expect(
          taskStage(task(deadline: now.add(const Duration(days: 2))),
              manager: true, now: now),
          TaskStage.published);
      expect(
          taskStage(task(deadline: now.subtract(const Duration(days: 5))),
              manager: true, now: now),
          TaskStage.closed,
          reason: 'the audit task: published, deadline passed');
    });

    test('members see To do / Due soon / Overdue / Submitted / Graded / Returned',
        () {
      TaskStage s(WorkspaceTask t) => taskStage(t, manager: false, now: now);
      expect(s(task()), TaskStage.todo, reason: 'no deadline');
      expect(s(task(deadline: now.add(const Duration(days: 3)))),
          TaskStage.dueSoon);
      expect(s(task(deadline: now.add(const Duration(days: 9)))), TaskStage.todo);
      expect(s(task(deadline: now.subtract(const Duration(days: 5)))),
          TaskStage.overdue);
      expect(s(task(status: 'SUBMITTED')), TaskStage.submitted);
      expect(s(task(status: 'GRADED')), TaskStage.graded);
      expect(s(task(status: 'RETURNED')), TaskStage.returned);
    });

    test('an overdue deadline is counted as overdue, never as "due soon"', () {
      final counts = DeadlineCounts.of([
        now.subtract(const Duration(days: 5)), // the audit's task1
        now.add(const Duration(hours: 3)),
        now.add(const Duration(days: 6)),
        now.add(const Duration(days: 20)),
      ], now: now);
      expect(counts.overdue, 1);
      expect(counts.dueSoon, 2);
      expect(counts.later, 1);
      expect(counts.open, 4);
    });
  });

  group('C10: messages for people, not servers', () {
    test('status codes map to plain text; raw server wording is not shown', () {
      expect(friendlyHttpError(404, 'workspace not found', en),
          'We couldn’t find that. It may have been removed.');
      expect(friendlyHttpError(403, 'permission denied', en),
          'You don’t have permission to do that.');
      expect(friendlyHttpError(500, 'rpc error: code = Unavailable', en),
          'The server ran into a problem. Please try again later.');
      expect(friendlyHttpError(413, '', en), 'This file is too large to upload.');
      expect(friendlyHttpError(401, '', en),
          'Your session has ended. Please sign in again.');
    });

    test('validation messages (400) are kept, tidied into a sentence', () {
      expect(friendlyHttpError(400, 'title is required', en),
          'Title is required.');
      expect(friendlyHttpError(400, 'rpc error: code = InvalidArgument desc = x', en),
          en.somethingWentWrongTryAgain,
          reason: 'internal plumbing is never shown');
    });

    test('caught errors never show their raw toString()', () {
      expect(userMessageFor(const SocketException('x'), l10n: en), en.errorNetwork);
      expect(userMessageFor(http.ClientException('x'), l10n: en), en.errorNetwork);
      expect(userMessageFor(StateError('Bad state: boom'), l10n: en),
          en.somethingWentWrongTryAgain);
      expect(userMessageFor(FormatException('Unexpected <'), l10n: en),
          en.somethingWentWrongTryAgain);
    });

    test('a wrong join code says what to do', () {
      expect(
        joinErrorMessage(
            WorkspaceServiceException('x', statusCode: 404), en),
        'No workspace uses this code. Check it with the workspace admin.',
      );
      expect(
        joinErrorMessage(
            WorkspaceServiceException('x', statusCode: 409), en),
        'You’re already a member of this workspace.',
      );
    });
  });

  group('C24: logs are redacted', () {
    test('emails, tokens, signatures and message text are masked', () {
      const body =
          '{"email":"manal0mahmoud1900@gmail.com","access_token":"eyJhbGciOi.eyJzdWIiOi.sig",'
          '"text":"my private message","upload_url":"https://h/media-uploads/a1?X-Amz-Signature=abc&X-Amz-Date=1"}';
      final out = redactForLog(body);
      expect(out, isNot(contains('manal0mahmoud1900')));
      expect(out, contains('m***@gmail.com'));
      expect(out, isNot(contains('eyJhbGciOi')));
      expect(out, isNot(contains('my private message')));
      expect(out, contains('"text":"[18 chars]"'));
      expect(out, isNot(contains('X-Amz-Signature')));
      expect(out, contains('https://h/media-uploads/a1?[signed]'));
      expect(redactForLog('Authorization: Bearer abc.def'),
          'Authorization: Bearer [redacted]');
    });

    test('ids and statuses stay readable', () {
      const frame = '{"type":"ACK_READ","conversation_id":"c-1","last_read_seq_id":20}';
      expect(redactForLog(frame), frame);
    });
  });

  group('C13 / C20: one date format per purpose', () {
    test('the Home date is short (it was cut off)', () {
      expect(formatShortDate(DateTime(2026, 11, 28), 'en'), 'Sat, Nov 28');
    });

    test('deadlines show date and time; other years show the year', () {
      // intl puts a narrow no-break space (U+202F) before AM/PM.
      String plain(String s) => s.replaceAll(' ', ' ');
      expect(
          plain(formatDeadlineDate(DateTime(2026, 11, 23, 23, 58), 'en', now: now)),
          'Mon, Nov 23 · 11:58 PM');
      expect(plain(formatDeadlineDate(DateTime(2025, 1, 5, 9, 0), 'en', now: now)),
          'Sun, Jan 5, 2025 · 9:00 AM');
    });

    test('activity is relative, then a date', () {
      String a(Duration ago) => formatActivityTime(now.subtract(ago), en, now: now);
      expect(a(const Duration(seconds: 20)), 'Just now');
      expect(a(const Duration(minutes: 5)), '5 min ago');
      expect(a(const Duration(hours: 1)), '1 hour ago');
      expect(a(const Duration(hours: 30)), 'Yesterday');
      expect(a(const Duration(days: 5)), '5 days ago');
      expect(a(const Duration(days: 40)), 'Oct 19');
    });

    test('time left', () {
      expect(formatTimeLeft(now.subtract(const Duration(days: 1)), en, now: now),
          'Overdue');
      expect(formatTimeLeft(now.add(const Duration(hours: 5)), en, now: now),
          '5 hours left');
      expect(formatTimeLeft(now.add(const Duration(days: 1, hours: 2)), en, now: now),
          '1 day left');
    });
  });

  group('C12 / C14: Arabic and English, with real plurals', () {
    test('every English string has an Arabic translation', () {
      Map<String, dynamic> arb(String lang) => jsonDecode(
          File('lib/l10n/app_$lang.arb').readAsStringSync()) as Map<String, dynamic>;
      final enKeys = arb('en').keys.where((k) => !k.startsWith('@')).toSet();
      final arKeys = arb('ar').keys.where((k) => !k.startsWith('@')).toSet();
      expect(enKeys.difference(arKeys), isEmpty);
      expect(enKeys.length, greaterThan(700));
    });

    test('English plurals (they read "1 items", "1 Instructors")', () {
      expect(en.itemsCount(1), '1 item');
      expect(en.itemsCount(3), '3 items');
      expect(en.instructorsCount(1), '1 manager');
      expect(en.announcementsCount(1), '1 announcement');
      expect(en.searchMatchPosition(1, 1), '1 of 1 match');
      expect(en.pointsCount(10), '10 points');
      expect(en.pointsCount(1), '1 point');
    });

    test('Arabic uses its own plural forms', () {
      expect(ar.pointsCount(1), 'درجة واحدة');
      expect(ar.pointsCount(2), 'درجتان');
      expect(ar.pointsCount(5), '5 درجات');
      expect(ar.pointsCount(11), '11 درجة');
      expect(ar.localeName, 'ar');
    });
  });

  group('C9: complete lists and fewer requests', () {
    test('every workspace and task page is read (Home stopped at 20 / 10)',
        () async {
      FlutterSecureStorage.setMockInitialValues({'access_token': 'x'});
      final seen = <String>[];
      final service = WorkspaceService(client: MockClient((r) async {
        seen.add(r.url.path + (r.url.hasQuery ? '?${r.url.query}' : ''));
        final page = int.parse(r.url.queryParameters['page'] ?? '1');
        if (r.url.path.endsWith('/workspaces')) {
          return http.Response(
              jsonEncode({
                'workspaces': [
                  {'id': 'w$page', 'name': 'W$page'}
                ],
                'has_more': page < 3,
              }),
              200);
        }
        return http.Response(
            jsonEncode({
              'tasks': [
                {'id': 't$page', 'title': 'T', 'workspace_id': 'w1'}
              ],
              'has_more': page < 2,
            }),
            200);
      }));
      final workspaces = await service.loadAllWorkspaces();
      expect(workspaces.map((w) => w.id), ['w1', 'w2', 'w3']);
      final tasks = await service.listAllTasks('w1');
      expect(tasks.map((t) => t.id), ['t1', 't2']);
      service.dispose();
    });

    test('names fetched a moment ago are not asked for again', () async {
      FlutterSecureStorage.setMockInitialValues({'access_token': 'x'});
      ChatService.debugClearUserNamesCache();
      var requests = 0;
      final client = MockClient((r) async {
        if (r.url.path.endsWith('/users/summaries')) {
          requests++;
          final ids = (jsonDecode(r.body) as Map)['userIds'] as List;
          return http.Response(
              jsonEncode([
                for (final id in ids) {'id': id, 'display_name': 'Name $id'}
              ]),
              200);
        }
        return http.Response('{}', 404);
      });
      final chat = ChatService(
        client: client,
        workspace: WorkspaceService(client: client),
      );
      // Opening the app asked once per conversation, mostly for the same ids.
      final results = await Future.wait([
        chat.getUserNamesBatch(['me', 'a']),
        chat.getUserNamesBatch(['me']),
        chat.getUserNamesBatch(['me', 'b']),
        chat.getUserNamesBatch(['me']),
      ]);
      expect(results[1], {'me': 'Name me'});
      expect(results[2], {'me': 'Name me', 'b': 'Name b'});
      expect(requests, 2, reason: 'one for me + a, one for b only');
      ChatService.debugClearUserNamesCache();
    });
  });
}
