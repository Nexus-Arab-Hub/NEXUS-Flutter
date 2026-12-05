# Information architecture and redesigned flows

## Structure (after)

The four bottom tabs stay (Home, Workspaces, Chats, Profile). People already
know them (Jakob's law) and the tests and deep links depend on them. What
changed is what each level holds, so that each screen answers one question.

```
Home: "What do I need to do next?"
├── First-run card: Join with code / Create a workspace   (only when there is nothing yet)
├── Upcoming deadlines
│   ├── Up next: the one task due soonest, with "Open task"
│   ├── Overdue (red), then Coming up (max 4, "Show all")
│   └── All clear card when nothing is due
├── Your workspaces: strip + "See all" → Workspaces tab   (was a dead link)
└── Announcements: newest 3, "Show all (n)"

Workspaces: "Where is my course?"
├── List of workspaces
└── "Add workspace" button, labelled (Join / Create sheet)
    └── Workspace
        ├── Header (name, course, members)
        ├── Up next: the next 3 open tasks → task, one tap   (was 2 stat tiles)
        │   (staff: open published tasks)        "All tasks" → Tasks
        └── In this workspace: Tasks · Announcements · Members (plain rows)

Chats: "Who do I talk to?"
├── Search
├── Filter chips: All · Unread · Groups   (were hidden in a menu)
└── "New chat" button, labelled

Profile: "Me and my settings"
└── Settings: Appearance (System / Light / Dark), language, privacy, account
```

## Main flows, step counts

Counted from the code (taps a user has to make), not measured with users.
Typing is not counted.

| Flow | Before | After | How |
|---|---|---|---|
| New student joins their first course (from Home after first sign-in) | 4 taps: find Workspaces tab, "+" button, "Join" in the menu, submit. Home gave no hint that this was needed. | 2 taps: "Join with code" on Home, submit. | First-run card on Home starts the same Join sheet in the Workspaces tab (`workspace_requests.dart`), so the flow exists once. |
| Open the task due next | 1 tap from Home (row), but the user had to scan a mixed list for it | 1 tap, and it is the first, largest item ("Up next") | Home leads with one task and one action. |
| Open a task from a workspace | 3 taps: workspace, "Tasks" tile, task | 2 taps: workspace, task | Overview shows the next 3 tasks. |
| See only unread chats | 2 taps: tune icon, "Unread" | 1 tap: "Unread" chip | Filters are visible chips. |
| Get from Home to all workspaces | not possible from "See all" (dead link) | 1 tap | "See all" switches tab. |
| Match the phone's dark mode | Not possible; manual toggle in two places | 0 taps (default follows the phone); a pinned choice is in Profile > Appearance | `NexusThemeController` modes. |
| Understand how sign-in works | No help; footer "Help & Support · Privacy Policy" were dead links | 1 tap: "How sign-in works" sheet (3 steps, what to do if no email arrives) | Replaces the dead footer. |

## Flow details

### First run (O1, C5)
1. Sign in (email → code). Help sheet available on the login screen.
2. Home shows the greeting, today's date and a single card: "Get started",
   one sentence on what a workspace is, and two buttons: "Join with code"
   (primary) and "Create a workspace".
3. The button switches to Workspaces and opens the Join/Create sheet there,
   so after joining the user sees their new workspace where it lives.
4. Once there is a workspace or a deadline, the card disappears and Home
   becomes the daily view below.

### Daily return (E1, C1, C2)
1. Home: summary line ("2 deadlines due soon · 1 overdue").
2. "Up next" card: the task due soonest, time left, workspace and date,
   "Open task".
3. Below, grouped: Overdue (red date stamp) then Coming up (amber when
   due within 48 h, neutral after). Four rows, then "Show all".
4. Announcements, newest first.

### Inside a workspace (N2)
1. Header with the workspace name (the generic "Workspace overview" page
   title is gone: the name is the title).
2. "Up next": next 3 open tasks with a 4 px urgency bar (red overdue,
   amber < 48 h, grey otherwise) and "3 days left · Thu, Dec 10".
   Empty: "Nothing due here right now".
3. "In this workspace": Tasks, Announcements, Members as plain rows with
   counts, same component for all three.
