# Workspace redesign (round 2)

Feedback after round 1: it is unclear where announcements and members live,
and the workspace as a whole is not comfortable to use. This round reviews
the workspace as a student and as an instructor, then rebuilds it as one
place instead of a hub of separate pages.

## Walkthrough findings (before this round)

Walked through as Sara (student) and as an instructor, from the Workspaces
tab, on the code and the harness screenshots.

| # | Finding | Principle | Sev |
|---|---|---|---|
| W1 | The workspace is a hub. Tasks, Announcements and Members are three separate pages, each with its own back button. Going from Tasks to Announcements means back + tap, and nothing shows where you are inside the workspace. | Visibility of system status (H1), recognition over recall (H6) | 3 |
| W2 | Announcements are invisible inside the workspace: a row reading "Recent updates from instructors" with no count, no preview and no sign of what is new. | Visibility, information scent | 3 |
| W3 | Members: the workspace shows only counts. The Members page is one flat list in which the instructor and the students look the same; roles use system words (Admin / Moderator / Member); no search; the "Code" button does not say what the code is for; the header "4 members in …" is hard-coded English. | Gestalt proximity, match the real world (H2) | 3 |
| W4 | "Leave workspace" is the top-bar icon for students (one tap from Back) and again at the bottom of Members. A destructive action in the most-tapped corner. | Error prevention (H5), Fitts | 3 |
| W5 | Each sub-page stacks a top row (workspace name) and a large display header ("Tasks", "Members"): about 200 px before the first item. | Aesthetic-minimalist (H8) | 2 |
| W6 | The cover card takes ~40% of the first screen with glow shadow, 28 px radius and a moving shine; the work starts below the fold. | H8, focus | 2 |
| W7 | Staff create actions differ per page: "New task" button in a header, a "+" icon in the Announcements top bar, "Invite" button in Members. | Consistency (H4) | 2 |

## New structure

```
Workspace (one screen)
├── Top bar: Back · workspace name · More (⋯)
│     More: Edit, Archive (admins) · Leave · Delete (owner)
├── Cover band + identity: tile, name, course · instructor
├── Section bar (always visible): Overview · Tasks · Announcements · Members
│
├── Overview  "What matters in this course now"
│   ├── Up next: 3 open tasks → task (1 tap)          "All tasks" → Tasks
│   ├── Announcements: pinned or newest 2, preview    "All" → Announcements
│   └── People: instructors by name + Message,
│       student faces + count                          "See everyone" → Members
├── Tasks          tabs All / To do / Submitted; staff: "New task"
├── Announcements  pinned first, then newest; staff: "New announcement"
└── Members        search · Instructors · Students; tap = message;
                   staff: Invite, invite code
```

Why a section bar and not pages: the four sections are siblings of equal
weight that people switch between often (read an announcement, then open
the task it mentions). Tabs make all four visible at once (recognition over
recall), show where you are, and keep each section's scroll and filters
when you switch (no reload). It is the pattern course apps already use for
the same content (Jakob's law). The standalone pages still exist for deep
links from Home (an announcement opens focused, as before).

## Measured step counts (from code)

| Task | Before | After |
|---|---|---|
| Read the latest announcement of a course (from the workspace) | 2 taps (Announcements row, scroll) | 0: it is on the Overview |
| Switch from Tasks to Announcements | 2 (Back, row) | 1 (section) |
| Find who the instructor is | 1 + scan a flat list | 0: named on the Overview |
| Message the instructor | 3 (Members, person, Message) | 1 (Message next to their name on Overview) |
| Leave a workspace by accident | 1 tap + confirm (top-bar icon) | needs More → Leave → confirm |

## What was built

- `workspace_overview_screen.dart` is now the whole workspace: top bar
  (Back · name · More), section bar (Overview · Tasks · Announcements ·
  Members, with the to-do count on Tasks), and an `IndexedStack` that builds
  each section the first time it is opened and keeps it (scroll and filters
  survive switching). System Back inside a section returns to Overview.
- Overview: compact cover band with the class tile, name and course; Up next
  (3 tasks); Announcements (pinned first, then newest, 2 previews with
  author and time; tap opens the Announcements section scrolled to it);
  People (instructors by name with a Message button, student faces + count).
  Staff see the invite code as a copy chip under the name.
- `TasksScreen`, `AnnouncementsScreen`, `MembersScreen` gained
  `embedded: true`: no page background, back button or big title; staff
  actions ("New task", "New announcement", "Invite") sit at the top of the
  section in the same compact button. The standalone pages still exist for
  deep links (Home → announcement).
- Members: Instructors (n) and Students (n) groups, "You" first, search when
  there are more than 6 people, "Invite code" instead of "Code", the
  "Member" chip removed from students (the heading says it), a message icon
  on every other row. The hard-coded "4 members in …" is localized.
- Announcements: one card style; a pinned post is the same white card with a
  brand border and a Pinned chip (it was a maroon gradient block with a
  second "PINNED" label above it).
- Task cards: the side rail is amber within 48 h, red when missed and a
  quiet grey otherwise (it was maroon on every open task).
- Leave workspace for students moved from a bare top-bar icon into More.

Not changed on purpose: role names (Admin / Moderator / Member) are kept
because they name permissions the backend enforces and the role menu uses
them; grouping now carries the "instructor vs student" meaning.

## Verification

- `dart analyze lib`: no issues.
- `flutter test`: 710 passed, 1 failed (the same `sticker_pack_import_test`
  failure as the baseline). A narrow-width bug found by
  `audit_fixes_widget_test` C18 ("Invite code" overflowed its half-width
  button) was fixed by letting the button label ellipsize.
- Screens: `test_ux/shots/after_workspace_overview.png`,
  `after_workspace_tasks.png`, `after_workspace_announcements.png`,
  `after_workspace_members.png`.
- Not verified: on a phone, in Arabic (harness has no Arabic font), and as
  an instructor account against the real backend.
