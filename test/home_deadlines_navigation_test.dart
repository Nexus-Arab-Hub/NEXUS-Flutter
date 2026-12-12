import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nexus/local_storage/daos/users_dao.dart';
import 'package:nexus/local_storage/models/user_row.dart';
import 'package:nexus/models/home_models.dart';
import 'package:nexus/models/workspace_model.dart';
import 'package:nexus/navigation/task_navigation.dart';
import 'package:nexus/services/app_data_events.dart';
import 'package:nexus/services/home_service.dart';
import 'package:nexus/services/user_service.dart';
import 'package:nexus/services/workspace_service.dart';

/// No SQLite under `flutter test`; the profile cache write is irrelevant here.
class NoopUsersDao extends Fake implements UsersDao {
  @override
  Future<void> upsertUser(UserRow user) async {}
}

/// Unsigned JWT so TokenStorage.getUserId() can read `sub`.
String jwt(String sub) {
  String part(Map<String, dynamic> m) =>
      base64Url.encode(utf8.encode(jsonEncode(m))).replaceAll('=', '');
  return '${part({'alg': 'none'})}.${part({'sub': sub, 'exp': 4102444800})}.s';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({'access_token': jwt('u1')});
  });

  group('ApiHomeService resolves workspace names without extra requests', () {
    test('every deadline carries its own workspace', () async {
      final requests = <String>[];
      final client = MockClient((request) async {
        final path = request.url.path;
        requests.add('${request.method} $path');
        if (path.endsWith('/users/u1')) {
          return http.Response(jsonEncode({'id': 'u1', 'display_name': 'Sara'}), 200);
        }
        if (path.endsWith('/workspaces')) {
          return http.Response(
            jsonEncode({
              'workspaces': [
                {'id': 'w1', 'name': 'Networks'},
                {'id': 'w2', 'name': 'Compilers'},
              ],
            }),
            200,
          );
        }
        if (path.endsWith('/w1/tasks')) {
          return http.Response(
            jsonEncode({
              'tasks': [
                {
                  'id': 't1',
                  'workspace_id': 'w1',
                  'title': 'Assignment 1',
                  'deadline': '2026-10-20T10:00:00Z',
                  'is_delivered': true,
                },
                {'id': 't-no-deadline', 'workspace_id': 'w1', 'title': 'Draft'},
              ],
            }),
            200,
          );
        }
        if (path.endsWith('/w2/tasks')) {
          return http.Response(
            jsonEncode({
              'tasks': [
                {
                  'id': 't2',
                  'workspace_id': 'w2',
                  'title': 'Assignment 1',
                  'deadline': '2026-10-18T10:00:00Z',
                  'is_delivered': true,
                },
              ],
            }),
            200,
          );
        }
        if (path.endsWith('/announcements')) {
          return http.Response(jsonEncode({'announcements': []}), 200);
        }
        return http.Response('{}', 404);
      });

      final service = ApiHomeService(
        userService: UserService(client: client, usersDao: NoopUsersDao()),
        workspaceService: WorkspaceService(client: client),
      );
      final data = await service.fetchHomeData();

      final byId = {for (final d in data.upcomingDeadlines) d.id: d};
      expect(byId.keys, unorderedEquals(['t1', 't2']));
      expect(byId['t1']!.workspaceName, 'Networks');
      expect(byId['t1']!.workspaceId, 'w1');
      expect(byId['t2']!.workspaceName, 'Compilers');
      expect(byId['t2']!.workspaceId, 'w2');
      expect(byId['t2']!.canOpen, isTrue);
      // Sorted by due date.
      expect(data.upcomingDeadlines.first.id, 't2');

      // 1 profile + 1 workspace list + (role + tasks + announcements) per
      // workspace (the list carries no role), plus the user's own
      // submission per delivered deadline — no per-deadline name or role
      // lookups.
      expect(requests, hasLength(1 + 1 + 3 * 2 + 2));
      expect(
        requests.where((r) => r.contains('/role')),
        unorderedEquals([
          'GET /api/v1/workspaces/w1/role',
          'GET /api/v1/workspaces/w2/role',
        ]),
      );
      expect(
        requests.where((r) => r.contains('/api/v1/tasks/')),
        unorderedEquals([
          'GET /api/v1/tasks/t1/submissions/me',
          'GET /api/v1/tasks/t2/submissions/me',
        ]),
      );
    });
  });

  group('Task routing rule (issue 2)', () {
    final matrix = <({WorkspaceRole role, bool delivered, TaskDestination to})>[
      (role: WorkspaceRole.admin, delivered: true, to: TaskDestination.submissionManagement),
      (role: WorkspaceRole.moderator, delivered: true, to: TaskDestination.submissionManagement),
      (role: WorkspaceRole.member, delivered: true, to: TaskDestination.taskDetails),
      (role: WorkspaceRole.admin, delivered: false, to: TaskDestination.taskDetails),
      (role: WorkspaceRole.moderator, delivered: false, to: TaskDestination.taskDetails),
      (role: WorkspaceRole.member, delivered: false, to: TaskDestination.taskDetails),
    ];
    for (final c in matrix) {
      test('${c.role.name}, delivered=${c.delivered} -> ${c.to.name}', () {
        expect(
          taskDestinationFor(role: c.role, isDelivered: c.delivered),
          c.to,
        );
      });
    }
  });

  group('resolveTaskTarget asks the backend for role and task', () {
    final workspace = WorkspaceModel.fromJson({'id': 'w1', 'name': 'Networks'});

    DeadlineItem deadline({String id = 't1', WorkspaceModel? ws}) => DeadlineItem(
          id: id,
          title: 'Assignment 1',
          dueDate: DateTime(2026, 10, 20),
          workspaceId: 'w1',
          workspaceName: 'Networks',
          workspace: ws ?? workspace,
        );

    WorkspaceService backend({
      required http.Response role,
      required http.Response task,
    }) =>
        WorkspaceService(
          client: MockClient((request) async {
            if (request.url.path.endsWith('/workspaces/w1/role')) return role;
            if (request.url.path.contains('/api/v1/tasks/')) return task;
            return http.Response('{}', 404);
          }),
        );

    http.Response taskJson({bool delivered = true, String ws = 'w1'}) =>
        http.Response(
          jsonEncode({
            'task': {
              'id': 't1',
              'workspace_id': ws,
              'title': 'Assignment 1',
              'is_delivered': delivered,
            },
          }),
          200,
        );

    test('admin on a delivered task -> grading, with the role applied',
        () async {
      final target = await resolveTaskTarget(
        backend(role: http.Response('{"role":"ADMIN"}', 200), task: taskJson()),
        deadline(),
      );
      expect(target.destination, TaskDestination.submissionManagement);
      expect(target.workspace.myRole, WorkspaceRole.admin);
      expect(target.workspace.id, 'w1');
      expect(target.task.id, 't1');
    });

    test('member (role omitted = enum zero) -> task details', () async {
      final target = await resolveTaskTarget(
        backend(role: http.Response('{}', 200), task: taskJson()),
        deadline(),
      );
      expect(target.destination, TaskDestination.taskDetails);
      expect(target.workspace.myRole, WorkspaceRole.member);
    });

    // C10: the user sees a plain message chosen by status, not the
    // server's raw wording ("permission denied", "task not found").
    test('removed from the workspace: a permission message is surfaced', () async {
      await expectLater(
        resolveTaskTarget(
          backend(
            role: http.Response('{"error":"permission denied"}', 403),
            task: taskJson(),
          ),
          deadline(),
        ),
        throwsA(isA<TaskTargetException>()
            .having((e) => e.message, 'message',
                'You don’t have permission to do that.')),
      );
    });

    test('deleted task: a not-found message is surfaced', () async {
      await expectLater(
        resolveTaskTarget(
          backend(
            role: http.Response('{"role":"ADMIN"}', 200),
            task: http.Response('{"error":"task not found"}', 404),
          ),
          deadline(),
        ),
        throwsA(isA<TaskTargetException>()
            .having((e) => e.message, 'message',
                'We couldn’t find that. It may have been removed.')),
      );
    });

    test('a task reported under another workspace is not opened', () async {
      await expectLater(
        resolveTaskTarget(
          backend(
            role: http.Response('{"role":"ADMIN"}', 200),
            task: taskJson(ws: 'w9'),
          ),
          deadline(),
        ),
        throwsA(isA<TaskTargetException>()),
      );
    });

    test('missing ids fail fast without any request', () async {
      var requests = 0;
      final service = WorkspaceService(
        client: MockClient((_) async {
          requests++;
          return http.Response('{}', 200);
        }),
      );
      final broken = DeadlineItem(
        id: 't1',
        title: 'x',
        dueDate: DateTime(2026),
      );
      expect(broken.canOpen, isFalse);
      await expectLater(
        resolveTaskTarget(service, broken),
        throwsA(isA<TaskTargetException>()),
      );
      expect(requests, 0);
    });
  });

  group('AppDataEvents classification', () {
    final cases = <(String, String, AppDataChange?)>[
      ('POST', '/api/v1/workspaces', AppDataChange.workspaces),
      ('POST', '/api/v1/workspaces/join', AppDataChange.workspaces),
      ('PUT', '/api/v1/workspaces/w1', AppDataChange.workspaces),
      ('DELETE', '/api/v1/workspaces/w1', AppDataChange.workspaces),
      ('POST', '/api/v1/workspaces/w1/archive', AppDataChange.workspaces),
      ('POST', '/api/v1/workspaces/w1/leave', AppDataChange.workspaces),
      ('POST', '/api/v1/workspaces/w1/tasks', AppDataChange.tasks),
      ('POST', '/api/v1/tasks/t1', AppDataChange.tasks),
      ('PUT', '/api/v1/tasks/t1', AppDataChange.tasks),
      ('DELETE', '/api/v1/tasks/t1', AppDataChange.tasks),
      ('POST', '/api/v1/workspaces/w1/announcements', AppDataChange.announcements),
      ('PUT', '/api/v1/announcements/a1', AppDataChange.announcements),
      ('DELETE', '/api/v1/announcements/a1', AppDataChange.announcements),
      ('POST', '/api/v1/announcements/a1/pin', AppDataChange.announcements),
      // The user's own submission changes what Home shows as due.
      ('POST', '/api/v1/tasks/t1/submissions', AppDataChange.tasks),
      ('PUT', '/api/v1/submissions/s1', AppDataChange.tasks),
      // Not Home-relevant / not mutations:
      ('GET', '/api/v1/workspaces', null),
      ('POST', '/api/v1/tasks/t1/comments', null),
      ('POST', '/api/v1/submissions/s1/grade', null),
      ('POST', '/api/v1/announcements/a1/comments', null),
      // Member changes have their own kind (the overview reloads on them;
      // Home ignores them).
      ('POST', '/api/v1/workspaces/w1/members', AppDataChange.members),
      ('PUT', '/api/v1/workspaces/w1/members/u1/role', AppDataChange.members),
      ('POST', '/api/v1/workspaces/w1/assets/upload', null),
      ('POST', '/api/v1/users/search', null),
    ];
    for (final (method, path, expected) in cases) {
      test('$method $path -> ${expected?.name}', () {
        expect(
          AppDataEvents.classifyMutation(
            method,
            Uri.parse('http://api.test:8080$path'),
          ),
          expected,
        );
      });
    }

    test('only successful mutations are announced', () async {
      final seen = <AppDataChange>[];
      final sub = AppDataEvents.changes.listen(seen.add);
      final client = ChangeNotifyingClient(MockClient((request) async {
        return http.Response('{}', request.url.path.endsWith('/t-bad') ? 403 : 200);
      }));

      await client.put(Uri.parse('http://api.test:8080/api/v1/tasks/t-ok'));
      await client.put(Uri.parse('http://api.test:8080/api/v1/tasks/t-bad'));
      await client.get(Uri.parse('http://api.test:8080/api/v1/tasks/t-ok'));
      await Future<void>.delayed(Duration.zero);

      expect(seen, [AppDataChange.tasks]);
      await sub.cancel();
    });
  });
}
