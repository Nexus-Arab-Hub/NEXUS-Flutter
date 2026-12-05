# Workspaces page: class-card grid (round 3)

Request: make the page that lists all workspaces feel like a class-card
dashboard (the layout people know from Google Classroom), modern and in the
Nexus identity, without changing the workspace screen itself.

## Problems with the list it replaces

| # | Finding | Principle |
|---|---|---|
| L1 | Each workspace was a small row: initials tile, name, member count. Nothing said what the class is or whether anything happened in it. | Information scent, recognition |
| L2 | Search opened a separate search screen: one extra step and the list disappeared while typing. | Fewer steps, visibility |
| L3 | On a tablet or desktop the rows stretched edge to edge in one column. | Responsive layout, readability |
| L4 | Join and Create were only behind the floating "+" (fine on a phone, hidden-feeling on a large screen). | Discoverability |

## What the page is now

- **Class cards** (`DetailedWorkspaceCard(classCard: true)`):
  - a cover banner in the class colour (or its cover image, under a scrim so text reads), with the name in the serif display face and course · instructor;
  - the class tile overlapping the banner edge, the same identity as the workspace header;
  - a "Teaching" chip when you are staff, "Archived" when archived;
  - the description (2 lines) and the **latest announcement** with its age;
  - the member count and an explicit **Open →** action (the whole card is also tappable; screen readers hear one button, "Open Computer Networks").
- **Grid**: 1 column on phones, 2 from ~620 px of content, 3 from ~1000 px; content capped at 1200 px and centred, 16 px gaps.
- **Search inline**: filters as you type across name, description, department and instructor; clear button; "No workspace matches …" with Clear search.
- **Filters**: Active / Archived / All with counts (unchanged behaviour); beside the search on wide screens.
- **Join / Create**: the labelled "+ Add workspace" button on phones (unchanged position); on screens ≥ 900 px "Join with a code" and "Create a workspace" sit in the header. A brand-new account sees a first-run card with both buttons.
- Latest announcements load after the list, four requests at a time, and are optional: a failure only hides the line.

## Verification

- `dart analyze lib`: no issues. `flutter test`: 710 passed, 1 failed (the same baseline `sticker_pack_import_test`).
- Screens: `test_ux/shots/after_workspaces.png` (390 px), `after_workspaces_tablet.png` (820 px), `after_workspaces_desktop.png` (1280 px).
- In the harness every card shows the same "Latest" line because the fake backend returns one announcement for every workspace.
- The workspace screen (sections, overview) was not changed in this round.
