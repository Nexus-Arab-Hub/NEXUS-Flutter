import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:nexus/models/chat_models.dart';
import 'package:nexus/models/home_models.dart';
import 'package:nexus/screens/conversation_management.dart';
import 'package:nexus/screens/new_conversation_screen.dart';
import 'package:nexus/widgets/add_conversation_member_sheet.dart';
import 'package:nexus/models/workspace_model.dart';
import 'package:nexus/screens/home_screen.dart';
import 'package:nexus/screens/login_screen.dart';
import 'package:nexus/screens/main_layout.dart';
import 'package:nexus/screens/members_screen.dart';
import 'package:nexus/screens/notifications_screen.dart';
import 'package:nexus/screens/otp_screen.dart';
import 'package:nexus/screens/profile_screen.dart';
import 'package:nexus/screens/tasks_screen.dart';
import 'package:nexus/screens/workspace_overview_screen.dart';
import 'package:nexus/screens/workspace_screen.dart';
import 'package:nexus/services/home_service.dart';
import 'package:nexus/services/user_service.dart';
import 'package:nexus/services/workspace_service.dart';
import 'package:nexus/widgets/nexus_ui/nexus_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:nexus/screens/chat_detail_screen.dart';
import 'package:nexus/screens/chat_screen.dart';

import 'chat_fixture.dart';
import 'harness.dart';

class FixedHome implements HomeService {
  FixedHome(this.data);
  final HomeData data;
  @override
  Future<HomeData> fetchHomeData() async => data;
}

final now = DateTime.now();
final networks = WorkspaceModel.fromJson({
  'id': 'w1',
  'name': 'Computer Networks',
  'description': 'CS 341 · Spring',
  'members_count': 48,
});
final soft = WorkspaceModel.fromJson({
  'id': 'w2',
  'name': 'Software Engineering',
  'members_count': 32,
});

HomeData homeData({bool empty = false}) => HomeData(
      userName: 'Sara',
      avatarUrl: '',
      hasUnreadNotifications: true,
      workspaces: empty ? const [] : [networks, soft],
      upcomingDeadlines: empty
          ? const []
          : [
              DeadlineItem(
                id: 't1',
                title: 'Lab 4 — Subnetting worksheet',
                dueDate: now.add(const Duration(hours: 20)),
                workspaceId: 'w1',
                workspaceName: 'Computer Networks',
                workspace: networks,
              ),
              DeadlineItem(
                id: 't2',
                title: 'Project proposal',
                dueDate: now.add(const Duration(days: 4)),
                workspaceId: 'w2',
                workspaceName: 'Software Engineering',
                workspace: soft,
              ),
              DeadlineItem(
                id: 't3',
                title: 'Reading quiz 2',
                dueDate: now.subtract(const Duration(days: 2)),
                workspaceId: 'w1',
                workspaceName: 'Computer Networks',
                workspace: networks,
              ),
            ],
      announcements: empty
          ? const []
          : [
              Announcement(
                category: 'Computer Networks',
                title: 'Midterm moved to Thursday',
                body: 'Room B-204, 10:00. Bring your student ID.',
                postedAt: now.subtract(const Duration(hours: 3)),
                id: 'a1',
                workspaceId: 'w1',
                workspace: networks,
              ),
            ],
    );

/// A tab as MainLayout shows it: the shell's floating bar over the page.
Widget shell(Widget page, int index) => NexusBackdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        extendBody: true,
        body: page,
        bottomNavigationBar: ChatTabBar(
          page: index.toDouble(),
          selectedIndex: index,
          onTap: (_) {},
        ),
      ),
    );

void main() {
  setUpAll(() async {
    await loadUxFonts();
    await attachMemoryDb();
  });
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({
      'access_token': jwtFor('me'),
      'user_id': 'me',
    });
    SharedPreferences.setMockInitialValues({});
  });

  final prefix = const String.fromEnvironment('SHOT', defaultValue: 'before');

  Future<void> run(
    WidgetTester tester,
    String name,
    Widget home, {
    Locale locale = const Locale('en'),
    Size size = const Size(390, 844),
    Future<void> Function()? after,
  }) async {
    await http.runWithClient(() async {
      phone(tester, size: size);
      await tester.pumpWidget(app(home, locale: locale));
      await settle(tester);
      if (after != null) await after();
      await snap(tester, '${prefix}_$name');
    }, () => fakeBackend);
  }

  WorkspaceService ws() => WorkspaceService(client: fakeBackend);

  testWidgets('login', (t) => run(t, 'login', const LoginScreen()));
  testWidgets('login_ar', (t) =>
      run(t, 'login_ar', const LoginScreen(), locale: const Locale('ar')));
  testWidgets('otp', (t) => run(t, 'otp', const OtpScreen(email: 'sara@uni.edu')));
  testWidgets('home', (t) => run(
      t,
      'home',
      shell(
        HomeScreen(
          service: FixedHome(homeData()),
          workspaceService: ws(),
          useParentBackdrop: true,
        ),
        0,
      )));
  testWidgets('home_empty', (t) => run(
      t,
      'home_empty',
      shell(
        HomeScreen(
          service: FixedHome(homeData(empty: true)),
          workspaceService: ws(),
          useParentBackdrop: true,
          // As in MainLayout: the first-run buttons switch to Workspaces.
          onOpenWorkspaces: () {},
          onAddWorkspace: (_) {},
        ),
        0,
      )));
  testWidgets('home_long', (t) => run(
      t,
      'home_long',
      shell(
        HomeScreen(
          service: FixedHome(homeData()),
          workspaceService: ws(),
          useParentBackdrop: true,
        ),
        0,
      ),
      size: const Size(390, 1500)));
  testWidgets('workspaces', (t) => run(t, 'workspaces',
      shell(WorkspaceScreen(service: ws(), useParentBackdrop: true), 1),
      size: const Size(390, 1500)));
  testWidgets('workspaces_desktop', (t) => run(t, 'workspaces_desktop',
      shell(WorkspaceScreen(service: ws(), useParentBackdrop: true), 1),
      size: const Size(1280, 900)));
  testWidgets('workspaces_tablet', (t) => run(t, 'workspaces_tablet',
      shell(WorkspaceScreen(service: ws(), useParentBackdrop: true), 1),
      size: const Size(820, 1100)));
  testWidgets('notifications', (t) => run(t, 'notifications',
      NotificationsScreen(service: FixedHome(homeData()))));
  testWidgets('profile', (t) => run(t, 'profile',
      ProfileScreen(userService: UserService(client: fakeBackend)),
      size: const Size(390, 1400)));
  testWidgets('workspace_overview', (t) => run(t, 'workspace_overview',
      WorkspaceOverviewScreen(workspace: networks),
      size: const Size(390, 1300)));
  for (final (i, name) in [
    (1, 'workspace_tasks'),
    (2, 'workspace_announcements'),
    (3, 'workspace_members'),
  ]) {
    testWidgets(name, (t) => run(t, name,
        WorkspaceOverviewScreen(workspace: networks),
        size: const Size(390, 1100), after: () async {
      await t.tap(find.byKey(ValueKey('ws-section-$i')));
      await settle(t);
    }));
  }
  testWidgets('tasks', (t) => run(t, 'tasks', TasksScreen(workspace: networks),
      size: const Size(390, 1100)));
  testWidgets('members', (t) => run(t, 'members',
      MembersScreen(workspace: networks, service: ws())));

  // Round 6: stock Material parts now follow the Nexus theme.
  testWidgets('material_parts', (t) => run(t, 'material_parts',
      const _MaterialParts(), size: const Size(390, 844), after: () async {
    await t.tap(find.text('Open dialog'));
    await settle(t);
  }));

  // Round 4: chat management flows.
  const classmates = [
    ChatUserSummary(id: 'p1', displayName: 'Lina Saleh', username: '@lina',
        roleHint: 'Computer Networks · Linear Algebra'),
    ChatUserSummary(id: 'p2', displayName: 'Omar Haddad', username: '@omar',
        roleHint: 'Computer Networks'),
    ChatUserSummary(id: 'p3', displayName: 'Rami Khoury', username: '@rami',
        roleHint: 'Software Engineering'),
    ChatUserSummary(id: 'p4', displayName: 'Yara Nasser', username: '@yara',
        roleHint: 'Computer Networks'),
    ChatUserSummary(id: 'p5', displayName: 'Zaid Mansour', username: '@zaid',
        roleHint: 'Linear Algebra'),
    ChatUserSummary(id: 'p6', displayName: 'Dana Aziz', username: '@dana',
        roleHint: 'Software Engineering'),
  ];
  NewConversationScreen newChat({ChatType? type}) => NewConversationScreen(
        initialType: type,
        searchUsers: (_) async => const <ChatUserSummary>[],
        loadUserPhoto: (_) async => null,
        loadSuggestions: () async => classmates,
      );

  testWidgets('chat_new', (t) => run(t, 'chat_new', newChat()));
  testWidgets('chat_new_group', (t) => run(t, 'chat_new_group', newChat(),
          after: () async {
        await t.tap(find.byKey(const ValueKey('new-group-row')));
        await settle(t);
        await t.enterText(
            find.byKey(const ValueKey('group-name')), 'Networks study group');
        for (final n in ['Lina Saleh', 'Omar Haddad', 'Yara Nasser']) {
          await t.tap(find.text(n));
        }
        await settle(t);
      }));
  testWidgets('chat_add_people', (t) => run(t, 'chat_add_people',
          Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => showModalBottomSheet<void>(
                    context: context,
                    isScrollControlled: true,
                    backgroundColor: Colors.transparent,
                    builder: (_) => AddConversationMemberSheet(
                      search: (_) async => const <ChatUserSummary>[],
                      onAdd: (_) async {},
                      existingMemberIds: const {'p2'},
                      currentUserId: 'me',
                      loadUserPhoto: (_) async => null,
                      loadSuggestions: () async => classmates,
                    ),
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ), after: () async {
        await t.tap(find.text('open'));
        await settle(t);
        await t.tap(find.text('Lina Saleh'));
        await t.tap(find.text('Rami Khoury'));
        await settle(t);
      }));

  final group = ChatConversation(
    id: 'g1',
    name: 'Networks study group',
    description: 'Lab 4 prep and past exams. Thursday 6 pm, library room 2.',
    avatarUrl: '',
    lastMessage: '',
    timestamp: DateTime(2026, 12, 1),
    unreadCount: 0,
    isOnline: false,
    type: ChatType.group,
    members: [
      for (final (id, name, role, me) in [
        ('me', 'Sara Ahmed', ConversationRole.owner, true),
        ('p1', 'Lina Saleh', ConversationRole.admin, false),
        ('p2', 'Omar Haddad', ConversationRole.member, false),
        ('p4', 'Yara Nasser', ConversationRole.member, false),
        ('p3', 'Rami Khoury', ConversationRole.member, false),
      ])
        ChatMember(
          userId: id,
          username: '@${name.split(' ').first.toLowerCase()}',
          displayName: name,
          avatarUrl: '',
          role: role,
          isMe: me,
        ),
    ],
  );
  testWidgets('chat_group_info', (t) => run(t, 'chat_group_info',
      ConversationManagementScreen(
          chat: group, currentUserRole: ConversationRole.owner),
      size: const Size(390, 1000)));
  testWidgets('chat_member_actions', (t) => run(t, 'chat_member_actions',
          ConversationManagementScreen(
              chat: group, currentUserRole: ConversationRole.owner),
          after: () async {
        await t.tap(find.byKey(const ValueKey('member-p2')));
        await settle(t);
      }));
  testWidgets('chat_edit_group', (t) => run(t, 'chat_edit_group',
          ConversationManagementScreen(
              chat: group, currentUserRole: ConversationRole.owner),
          after: () async {
        await t.tap(find.byKey(const ValueKey('group-edit')));
        await settle(t);
      }));

  // Round 5: chat list and conversation, cache-first from a seeded DB.
  Future<void> real(WidgetTester t, [int n = 12]) async {
    for (var i = 0; i < n; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
      await t.pump(const Duration(milliseconds: 60));
    }
  }

  Future<ChatConversation> cached(WidgetTester t, String id) async {
    late ChatConversation c;
    await t.runAsync(() async {
      await seedChats();
      final all = await fixtureChatService().getCachedConversations();
      c = all.firstWhere((x) => x.id == id);
    });
    return c;
  }

  for (final (name, size) in [
    ('chat_list', const Size(390, 844)),
    ('chat_list_desktop', const Size(1280, 860)),
  ]) {
    testWidgets(name, (t) async {
      await t.runAsync(seedChats);
      await run(t, name, shell(ChatScreen(service: fixtureChatService(),
          useParentBackdrop: true), 2),
          size: size, after: () async {
        await real(t);
        // Desktop: open a conversation beside the list.
        if (size.width > 1000) {
          await t.tap(find.text('Lina Saleh').first);
          await real(t, 16);
        }
      });
    });
  }
  for (final (name, id) in [
    ('chat_thread', 'c-lina'),
    ('chat_thread_group', 'c-study'),
  ]) {
    testWidgets(name, (t) async {
      final chat = await cached(t, id);
      await run(t, name,
          ChatDetailScreen(chat: chat, service: fixtureChatService()),
          after: () => real(t, 16));
    });
  }
}


/// A page of stock Material widgets, to see the app theme on them.
class _MaterialParts extends StatefulWidget {
  const _MaterialParts();
  @override
  State<_MaterialParts> createState() => _MaterialPartsState();
}

class _MaterialPartsState extends State<_MaterialParts> {
  bool on = true;
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        const TextField(decoration: InputDecoration(hintText: 'Group name')),
        const SizedBox(height: 16),
        SwitchListTile(value: on, onChanged: (v) => setState(() => on = v),
            title: const Text('Read receipts')),
        CheckboxListTile(value: true, onChanged: (_) {},
            title: const Text('Notify members')),
        const SizedBox(height: 8),
        const LinearProgressIndicator(value: .6),
        const SizedBox(height: 16),
        Row(children: [
          FilledButton(onPressed: () {}, child: const Text('Save')),
          const SizedBox(width: 12),
          OutlinedButton(onPressed: () {}, child: const Text('Cancel')),
          const SizedBox(width: 4),
          TextButton(onPressed: () {}, child: const Text('Undo')),
        ]),
        const SizedBox(height: 16),
        Builder(builder: (context) => TextButton(
          onPressed: () {
            ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Message deleted'),
                    action: SnackBarAction(label: 'Undo', onPressed: _noop)));
            showDialog<void>(context: context, builder: (_) => AlertDialog(
              title: const Text('Leave this group?'),
              content: const Text(
                  "You won't get new messages. You can be added again later."),
              actions: [
                TextButton(onPressed: () {}, child: const Text('Cancel')),
                FilledButton(onPressed: () {}, child: const Text('Leave')),
              ],
            ));
          },
          child: const Text('Open dialog'),
        )),
      ]),
    );
  }
}

void _noop() {}
