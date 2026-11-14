import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/models/announcement_model.dart';
import 'package:nexus/models/workspace_model.dart';
import 'package:nexus/screens/announcements_screen.dart';

void main() {
  group('AnnouncementPermissions mirror the backend rules (F-7)', () {
    // Backend (announcement_ops.go): update/delete = creator or ADMIN,
    // pin = ADMIN only.
    final cases = <({
      WorkspaceRole role,
      bool isCreator,
      bool edit,
      bool delete,
      bool pin,
    })>[
      (role: WorkspaceRole.admin, isCreator: true, edit: true, delete: true, pin: true),
      (role: WorkspaceRole.admin, isCreator: false, edit: true, delete: true, pin: true),
      (role: WorkspaceRole.moderator, isCreator: true, edit: true, delete: true, pin: false),
      (role: WorkspaceRole.moderator, isCreator: false, edit: false, delete: false, pin: false),
      (role: WorkspaceRole.member, isCreator: true, edit: true, delete: true, pin: false),
      (role: WorkspaceRole.member, isCreator: false, edit: false, delete: false, pin: false),
    ];

    for (final c in cases) {
      test('${c.role.name} creator=${c.isCreator}', () {
        expect(
          AnnouncementPermissions.canEdit(role: c.role, isCreator: c.isCreator),
          c.edit,
        );
        expect(
          AnnouncementPermissions.canDelete(
            role: c.role,
            isCreator: c.isCreator,
          ),
          c.delete,
        );
        expect(
          AnnouncementPermissions.canPin(role: c.role, isPinned: false),
          c.pin,
        );
      });
    }

    test('nobody can "pin" an already pinned announcement (no unpin API)', () {
      for (final role in WorkspaceRole.values) {
        expect(
          AnnouncementPermissions.canPin(role: role, isPinned: true),
          isFalse,
        );
      }
    });
  });

  group('AnnouncementCard menu (F-6 / F-7)', () {
    AnnouncementModel announcement({bool pinned = false}) => AnnouncementModel(
          id: 'a1',
          workspaceId: 'ws1',
          title: 'Midterm',
          content: 'Room 4',
          createdBy: 'u1',
          isPinned: pinned,
        );

    Future<List<String>> menuEntries(
      WidgetTester tester, {
      required bool pinned,
      required bool canEdit,
      required bool canDelete,
      required bool canPin,
    }) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: AnnouncementCard(
            announcement: announcement(pinned: pinned),
            pinnedStyle: pinned,
            canEdit: canEdit,
            canDelete: canDelete,
            canPin: canPin,
            authorName: 'Dr Sara',
            onEdit: () {},
            onPin: () {},
            onDelete: () {},
            onComments: () {},
            onOpenAttachment: (_) {},
          ),
        ),
      ));
      final menu = find.byTooltip('More actions');
      if (menu.evaluate().isEmpty) return const [];
      await tester.tap(menu);
      // The NEXUS menu keeps animating while open, so pumpAndSettle would
      // never settle: pump bounded frames instead.
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      return [
        for (final label in ['Edit', 'Pin', 'Unpin', 'Delete'])
          if (find.text(label).evaluate().isNotEmpty) label,
      ];
    }

    testWidgets('pinned card never offers Unpin, even to an admin',
        (tester) async {
      final entries = await menuEntries(
        tester,
        pinned: true,
        canEdit: true,
        canDelete: true,
        canPin: AnnouncementPermissions.canPin(
          role: WorkspaceRole.admin,
          isPinned: true,
        ),
      );
      expect(entries, ['Edit', 'Delete']);
    });

    testWidgets('admin on a recent card sees Edit, Pin and Delete',
        (tester) async {
      final entries = await menuEntries(
        tester,
        pinned: false,
        canEdit: true,
        canDelete: true,
        canPin: true,
      );
      expect(entries, ['Edit', 'Pin', 'Delete']);
    });

    testWidgets('moderator creator sees Edit and Delete but not Pin',
        (tester) async {
      final entries = await menuEntries(
        tester,
        pinned: false,
        canEdit: AnnouncementPermissions.canEdit(
          role: WorkspaceRole.moderator,
          isCreator: true,
        ),
        canDelete: AnnouncementPermissions.canDelete(
          role: WorkspaceRole.moderator,
          isCreator: true,
        ),
        canPin: AnnouncementPermissions.canPin(
          role: WorkspaceRole.moderator,
          isPinned: false,
        ),
      );
      expect(entries, ['Edit', 'Delete']);
    });

    testWidgets("moderator on someone else's announcement gets no menu",
        (tester) async {
      final entries = await menuEntries(
        tester,
        pinned: false,
        canEdit: false,
        canDelete: false,
        canPin: false,
      );
      expect(entries, isEmpty);
      expect(find.byTooltip('More actions'), findsNothing);
    });
  });
}
