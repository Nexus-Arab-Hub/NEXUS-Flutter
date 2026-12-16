import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/l10n/app_localizations.dart';
import 'package:nexus/models/task_status.dart';
import 'package:nexus/models/workspace_model.dart';
import 'package:nexus/utils/date_formatting.dart';

// Wednesday, Dec 16 2026, 10:00.
final now = DateTime(2026, 12, 16, 10);

WorkspaceTask task(String id, {DateTime? due, String status = ''}) =>
    WorkspaceTask(
      id: id,
      workspaceId: 'w',
      title: id,
      description: '',
      createdBy: 'dr',
      deadline: due,
      points: 20,
      visibility: 'PUBLIC',
      isDelivered: true,
      submissionStatus: status,
    );

void main() {
  final en = lookupAppLocalizations(const Locale('en'));
  final ar = lookupAppLocalizations(const Locale('ar'));

  group('dueDay', () {
    test('counts calendar days, not 24-hour blocks', () {
      expect(dueDay(DateTime(2026, 12, 16, 23, 59), now: now), DueDay.today);
      expect(dueDay(DateTime(2026, 12, 17, 0, 5), now: now), DueDay.tomorrow);
      expect(dueDay(DateTime(2026, 12, 15, 23), now: now), DueDay.yesterday);
      expect(dueDay(DateTime(2026, 12, 10), now: now), DueDay.earlier);
      expect(dueDay(DateTime(2026, 12, 22), now: now), DueDay.thisWeek);
      expect(dueDay(DateTime(2026, 12, 23), now: now), DueDay.later);
    });
  });

  group('formatRelativeDeadline', () {
    test('English', () {
      String f(DateTime d) => formatRelativeDeadline(d, en, now: now);
      expect(f(DateTime(2026, 12, 16, 23, 59)), 'Today · 11:59 PM');
      expect(f(DateTime(2026, 12, 17, 9)), 'Tomorrow · 9:00 AM');
      expect(f(DateTime(2026, 12, 15, 23, 59)), 'Yesterday · 11:59 PM');
      expect(f(DateTime(2026, 12, 18, 23, 59)), 'Fri · 11:59 PM');
      expect(f(DateTime(2027, 1, 5, 9)), startsWith('Tue, Jan 5, 2027'));
    });

    test('Arabic uses its own words', () {
      expect(
        formatRelativeDeadline(DateTime(2026, 12, 17, 9), ar, now: now),
        startsWith('غدًا · '),
      );
    });
  });

  group('groupMemberTasks', () {
    test('Classroom-style sections, in order, empty ones left out', () {
      final groups = groupMemberTasks([
        task('later', due: DateTime(2027, 1, 10)),
        task('soon2', due: DateTime(2026, 12, 20)),
        task('missed-old', due: DateTime(2026, 12, 1)),
        task('nodue'),
        task('soon1', due: DateTime(2026, 12, 17)),
        task('missed-new', due: DateTime(2026, 12, 14)),
        task('done', due: DateTime(2026, 12, 1), status: 'GRADED'),
      ], now: now);

      expect([for (final g in groups) g.$1], [
        TaskGroup.overdue,
        TaskGroup.next7Days,
        TaskGroup.later,
        TaskGroup.noDueDate,
        TaskGroup.done,
      ]);
      List<String> ids(TaskGroup g) => [
        for (final t in groups.firstWhere((e) => e.$1 == g).$2) t.id,
      ];
      expect(ids(TaskGroup.overdue), ['missed-new', 'missed-old']);
      expect(ids(TaskGroup.next7Days), ['soon1', 'soon2']);
      expect(ids(TaskGroup.done), ['done']);
    });

    test('a handed-in task is done even after its deadline', () {
      expect(
        memberTaskGroup(
          task('t', due: DateTime(2026, 12, 1), status: 'SUBMITTED'),
          now: now,
        ),
        TaskGroup.done,
      );
    });
  });
}
