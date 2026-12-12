import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nexus/local_storage/daos/users_dao.dart';
import 'package:nexus/local_storage/models/user_row.dart';
import 'package:nexus/services/app_data_events.dart';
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

Map<String, dynamic> task(String id) => {
      'id': id,
      'workspace_id': 'w1',
      'title': 'Task $id',
      'deadline': '2026-12-30T10:00:00Z',
      'is_delivered': true,
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({'access_token': jwt('u1')});
  });

  test('roles and handed-in tasks are reused between refreshes, and asked '
      'again after a change or after 10 minutes', () async {
    var now = DateTime(2026, 12, 12, 10);
    final requests = <String>[];
    final client = MockClient((request) async {
      final path = request.url.path;
      requests.add(path);
      if (path.endsWith('/users/u1')) {
        return http.Response(jsonEncode({'id': 'u1', 'display_name': 'Sara'}), 200);
      }
      if (path.endsWith('/workspaces')) {
        return http.Response(
          jsonEncode({'workspaces': [{'id': 'w1', 'name': 'Networks'}]}),
          200,
        );
      }
      if (path.endsWith('/workspaces/w1/role')) {
        return http.Response(jsonEncode({'role': 'MEMBER'}), 200);
      }
      if (path.endsWith('/w1/tasks')) {
        return http.Response(jsonEncode({'tasks': [task('done'), task('todo')]}), 200);
      }
      if (path.endsWith('/announcements')) {
        return http.Response(jsonEncode({'announcements': []}), 200);
      }
      if (path.endsWith('/tasks/done/submissions/me')) {
        return http.Response(
          jsonEncode({'id': 's1', 'task_id': 'done', 'status': 'SUBMITTED'}),
          200,
        );
      }
      return http.Response('{"error":"not found"}', 404);
    });
    final service = ApiHomeService(
      userService: UserService(client: client, usersDao: NoopUsersDao()),
      workspaceService: WorkspaceService(client: client),
      clock: () => now,
    );

    int count(String suffix) => requests.where((p) => p.endsWith(suffix)).length;

    final first = await service.fetchHomeData();
    expect(first.upcomingDeadlines.map((d) => d.id), ['todo']);
    expect(count('/role'), 1);
    expect(count('/done/submissions/me'), 1);
    expect(count('/todo/submissions/me'), 1);

    // A refresh a minute later: no role lookup, no re-check of the task
    // already handed in; the open one is still checked.
    now = now.add(const Duration(minutes: 1));
    final second = await service.fetchHomeData();
    expect(second.upcomingDeadlines.map((d) => d.id), ['todo']);
    expect(count('/role'), 1);
    expect(count('/done/submissions/me'), 1);
    expect(count('/todo/submissions/me'), 2);

    // A submission changed in this app: handed-in answers are asked again.
    service.forgetCachedState(AppDataChange.tasks);
    await service.fetchHomeData();
    expect(count('/done/submissions/me'), 2);
    expect(count('/role'), 1);

    // A workspace change, or 10 minutes, asks for the role again.
    service.forgetCachedState(AppDataChange.workspaces);
    await service.fetchHomeData();
    expect(count('/role'), 2);
    now = now.add(const Duration(minutes: 11));
    await service.fetchHomeData();
    expect(count('/role'), 3);
    expect(count('/done/submissions/me'), 3);
  });
}
