import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nexus/local_storage/daos/users_dao.dart';
import 'package:nexus/local_storage/models/user_row.dart';
import 'package:nexus/services/home_service.dart';
import 'package:nexus/services/user_service.dart';
import 'package:nexus/services/workspace_service.dart';

class NoopUsersDao extends Fake implements UsersDao {
  @override
  Future<void> upsertUser(UserRow user) async {}
}

String jwt(String sub) {
  String part(Map<String, dynamic> m) =>
      base64Url.encode(utf8.encode(jsonEncode(m))).replaceAll('=', '');
  return '${part({'alg': 'none'})}.${part({'sub': sub, 'exp': 4102444800})}.s';
}

Map<String, dynamic> task(String id, {Map<String, dynamic> extra = const {}}) =>
    {
      'id': id,
      'workspace_id': 'w1',
      'title': 'Task $id',
      'deadline': '2026-11-30T10:00:00Z',
      'is_delivered': true,
      ...extra,
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({'access_token': jwt('u1')});
  });

  /// Home over one workspace with [tasks]; [mine] answers
  /// GET /tasks/{id}/submissions/me per task id.
  Future<({List<String> ids, List<String> requests})> load({
    required List<Map<String, dynamic>> tasks,
    Map<String, dynamic> workspace = const {'id': 'w1', 'name': 'Networks'},
    required Future<http.Response> Function(String taskId) mine,
    String? roleFromServer,
  }) async {
    final requests = <String>[];
    final client = MockClient((request) async {
      final path = request.url.path;
      requests.add('${request.method} $path');
      if (path.endsWith('/users/u1')) {
        return http.Response(jsonEncode({'id': 'u1', 'display_name': 'Sara'}), 200);
      }
      if (path.endsWith('/workspaces')) {
        return http.Response(jsonEncode({'workspaces': [workspace]}), 200);
      }
      if (path.endsWith('/workspaces/w1/role') && roleFromServer != null) {
        return http.Response(jsonEncode({'role': roleFromServer}), 200);
      }
      if (path.endsWith('/w1/tasks')) {
        return http.Response(jsonEncode({'tasks': tasks}), 200);
      }
      if (path.endsWith('/announcements')) {
        return http.Response(jsonEncode({'announcements': []}), 200);
      }
      final m = RegExp(r'/tasks/([^/]+)/submissions/me$').firstMatch(path);
      if (m != null) return mine(m.group(1)!);
      return http.Response('{}', 404);
    });
    final data = await ApiHomeService(
      userService: UserService(client: client, usersDao: NoopUsersDao()),
      workspaceService: WorkspaceService(client: client),
    ).fetchHomeData();
    return (
      ids: data.upcomingDeadlines.map((d) => d.id).toList(),
      requests: requests,
    );
  }

  http.Response submission(String taskId, String status) => http.Response(
        jsonEncode({
          'id': 's-$taskId',
          'task_id': taskId,
          'user_id': 'u1',
          'status': status,
          'submitted_at': '2026-11-21T10:00:00Z',
        }),
        200,
      );

  test('a task the user submitted leaves their upcoming deadlines; the '
      'others stay', () async {
    final r = await load(
      tasks: [task('done'), task('graded'), task('returned'), task('todo')],
      mine: (id) async => switch (id) {
        'done' => submission(id, 'SUBMITTED'),
        'graded' => submission(id, 'GRADED'),
        'returned' => submission(id, 'RETURNED'),
        _ => http.Response('{"error":"not found"}', 404),
      },
    );
    expect(r.ids, ['todo']);
  });

  test('a draft is not a submission: the deadline stays', () async {
    final r = await load(
      tasks: [task('draft')],
      mine: (id) async => submission(id, 'DRAFT'),
    );
    expect(r.ids, ['draft']);
  });

  test('submission state in the task list is used without asking again',
      () async {
    final r = await load(
      tasks: [
        task('listed-done', extra: {'submitted': true}),
        task('listed-graded', extra: {'status': 'GRADED'}),
      ],
      mine: (id) async => fail('no lookup expected for $id'),
    );
    expect(r.ids, isEmpty);
    expect(r.requests.where((q) => q.contains('/submissions/me')), isEmpty);
  });

  test('if the submission cannot be checked, the deadline stays', () async {
    final r = await load(
      tasks: [task('offline'), task('server-error')],
      mine: (id) async => id == 'offline'
          ? throw http.ClientException('offline')
          : http.Response('{"error":"boom"}', 500),
    );
    expect(r.ids, unorderedEquals(['offline', 'server-error']));
  });

  // C3: staff grade tasks, they don't hand them in, so a workspace's tasks
  // are never an admin's or moderator's deadlines (Home used to list them,
  // overdue ones as "due this week").
  test('staff (admin / moderator) get no deadlines and are not looked up',
      () async {
    for (final role in ['ADMIN', 'MODERATOR']) {
      final r = await load(
        workspace: {'id': 'w1', 'name': 'Networks', 'role': role},
        tasks: [task('t1')],
        mine: (id) async => fail('staff do not submit ($id)'),
      );
      expect(r.ids, isEmpty, reason: role);
    }
  });

  // The real workspace list has no role: it comes from /workspaces/{id}/role.
  test('staff known only from the role endpoint get no deadlines', () async {
    for (final role in ['ADMIN', 'MODERATOR']) {
      final r = await load(
        tasks: [task('t1')],
        roleFromServer: role,
        mine: (id) async => fail('staff do not submit ($id)'),
      );
      expect(r.ids, isEmpty, reason: role);
      expect(r.requests, contains('GET /api/v1/workspaces/w1/role'));
    }
  });

  test('a member from the role endpoint still gets their deadlines',
      () async {
    final r = await load(
      tasks: [task('t1')],
      roleFromServer: 'MEMBER',
      mine: (id) async => http.Response('{"error":"not found"}', 404),
    );
    expect(r.ids, ['t1']);
  });
}
