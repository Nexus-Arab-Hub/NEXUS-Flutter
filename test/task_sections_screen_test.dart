import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nexus/l10n/l10n.dart';
import 'package:nexus/models/workspace_model.dart';
import 'package:nexus/screens/tasks_screen.dart';
import 'package:nexus/widgets/nexus_ui/nexus_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _workspace = WorkspaceModel.fromJson({'id': 'w1', 'name': 'Finance'});

Map<String, Object?> _task(String id, Duration? dueIn, {String status = ''}) => {
  'id': id,
  'workspace_id': 'w1',
  'title': id,
  'is_delivered': true,
  if (dueIn != null)
    'deadline': DateTime.now().add(dueIn).toUtc().toIso8601String(),
  if (status.isNotEmpty) 'status': status,
};

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({'access_token': 't'});
    SharedPreferences.setMockInitialValues({});
  });

  Future<void> pump(WidgetTester t, WorkspaceRole role) async {
    t.view.physicalSize = const Size(390, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final client = MockClient((r) async {
      if (r.url.path.endsWith('/w1/tasks')) {
        return http.Response(
          jsonEncode({
            'tasks': [
              _task('Essay', const Duration(days: 3)),
              _task('Lab report', const Duration(days: -2)),
              _task('Project', const Duration(days: 30)),
              _task('Reading', null),
              _task('Quiz 1', const Duration(days: -5), status: 'GRADED'),
            ],
          }),
          200,
        );
      }
      return http.Response('{}', 404);
    });
    await http.runWithClient(() async {
      await t.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: NexusBackdrop(
              child: TasksScreen(
                workspace: _workspace.copyWith(myRole: role),
                embedded: true,
              ),
            ),
          ),
        ),
      );
      for (var i = 0; i < 12; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    }, () => client);
  }

  testWidgets('a member sees Classroom-style sections, in order', (t) async {
    await pump(t, WorkspaceRole.member);
    final keys = [
      'overdue',
      'next7Days',
      'later',
      'noDueDate',
      'done',
    ].map((g) => find.byKey(ValueKey('task-group-$g'))).toList();
    for (final k in keys) {
      expect(k, findsOneWidget);
    }
    final ys = [for (final k in keys) t.getTopLeft(k).dy];
    expect(ys, orderedEquals([...ys]..sort()));

    // Each task sits under its own section.
    double y(String title) => t.getTopLeft(find.text(title).first).dy;
    expect(y('Lab report'), lessThan(t.getTopLeft(keys[1]).dy));
    expect(y('Essay'), greaterThan(t.getTopLeft(keys[1]).dy));
    expect(y('Essay'), lessThan(t.getTopLeft(keys[2]).dy));
    expect(y('Quiz 1'), greaterThan(t.getTopLeft(keys[4]).dy));
  });

  testWidgets('staff keep one list without sections', (t) async {
    await pump(t, WorkspaceRole.admin);
    expect(find.text('Essay'), findsOneWidget);
    expect(find.byKey(const ValueKey('task-group-overdue')), findsNothing);
  });
}
