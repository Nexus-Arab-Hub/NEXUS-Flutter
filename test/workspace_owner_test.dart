import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/models/workspace_model.dart';

void main() {
  test('an empty cover URL falls back to the saved workspace asset', () {
    const asset = 'a0eebc99-9c0b-4ef8-bb6d-6bb9bd380a11';
    final workspace = WorkspaceModel.fromJson({
      'id': 'ws1',
      'cover_url': '',
      'cover_image_id': asset,
    });
    expect(workspace.imageUrl, asset);
    expect(workspace.hasAssetCover, isTrue);
  });

  group('Workspace ownership for Delete (F-8)', () {
    // Shape of GetWorkspaceResponse.workspace (protojson, proto names).
    Map<String, dynamic> workspaceJson({String? ownerId, String? role}) => {
          'id': 'ws1',
          'name': 'Algorithms',
          'code': 'ABCD1234',
          'owner_id': ?ownerId,
          'caller_role': ?role,
        };

    test('owner_id from the backend is parsed', () {
      final ws = WorkspaceModel.fromJson(workspaceJson(ownerId: 'owner-1'));
      expect(ws.ownerId, 'owner-1');
    });

    test('camelCase ownerId is accepted too', () {
      final ws = WorkspaceModel.fromJson({'id': 'ws1', 'ownerId': 'owner-1'});
      expect(ws.ownerId, 'owner-1');
    });

    test('missing owner_id yields an unknown owner', () {
      final ws = WorkspaceModel.fromJson(workspaceJson());
      expect(ws.ownerId, isEmpty);
      expect(ws.isOwnedBy('anyone'), isFalse);
    });

    test('copyWith keeps the owner (overview rebuilds via copyWith)', () {
      final ws = WorkspaceModel.fromJson(workspaceJson(ownerId: 'owner-1'))
          .copyWith(myRole: WorkspaceRole.admin, studentsCount: 3);
      expect(ws.ownerId, 'owner-1');
    });

    final cases = <({String label, String? user, String role, bool canDelete})>[
      (label: 'owner (admin)', user: 'owner-1', role: 'ADMIN', canDelete: true),
      (label: 'owner demoted to member', user: 'owner-1', role: 'MEMBER', canDelete: true),
      (label: 'other admin', user: 'admin-2', role: 'ADMIN', canDelete: false),
      (label: 'moderator', user: 'mod-3', role: 'MODERATOR', canDelete: false),
      (label: 'member', user: 'member-4', role: 'MEMBER', canDelete: false),
      (label: 'unknown current user', user: null, role: 'ADMIN', canDelete: false),
      (label: 'blank current user', user: '  ', role: 'ADMIN', canDelete: false),
    ];

    for (final c in cases) {
      test('${c.label}: Delete ${c.canDelete ? 'shown' : 'hidden'}', () {
        final ws = WorkspaceModel.fromJson(
          workspaceJson(ownerId: 'owner-1', role: c.role),
        );
        expect(ws.isOwnedBy(c.user), c.canDelete);
      });
    }
  });
}
