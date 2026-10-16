import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/models/chat_models.dart';
import 'package:nexus/screens/conversation_management.dart';

ChatMember target(ConversationRole role, {bool isMe = false}) => ChatMember(
      userId: 'target',
      username: 'target',
      displayName: 'Target',
      avatarUrl: '',
      role: role,
      isMe: isMe,
    );

void main() {
  const owner = ConversationRole.owner;
  const admin = ConversationRole.admin;
  const member = ConversationRole.member;

  group('Chat role-change controls mirror UpdateMemberRole (F-12)', () {
    // (actor, target role) -> allowed, per messaging-service rules.
    final matrix = <({ConversationRole actor, ConversationRole target, bool ok})>[
      (actor: owner, target: owner, ok: true),
      (actor: owner, target: admin, ok: true),
      (actor: owner, target: member, ok: true),
      (actor: admin, target: owner, ok: false),
      (actor: admin, target: admin, ok: false),
      (actor: admin, target: member, ok: true),
      (actor: member, target: owner, ok: false),
      (actor: member, target: admin, ok: false),
      (actor: member, target: member, ok: false),
    ];

    for (final c in matrix) {
      test('${c.actor.name} changing ${c.target.name}: ${c.ok}', () {
        expect(
          ConversationRolePermissions.canChangeRole(
            isGroup: true,
            actor: c.actor,
            target: target(c.target),
          ),
          c.ok,
        );
      });
    }

    test('nobody changes their own role', () {
      for (final role in ConversationRole.values) {
        expect(
          ConversationRolePermissions.canChangeRole(
            isGroup: true,
            actor: role,
            target: target(role, isMe: true),
          ),
          isFalse,
        );
      }
    });

    test('direct conversations never allow role changes', () {
      expect(
        ConversationRolePermissions.canChangeRole(
          isGroup: false,
          actor: owner,
          target: target(member),
        ),
        isFalse,
      );
    });
  });
}
