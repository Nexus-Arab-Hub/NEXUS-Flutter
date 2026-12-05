# Nexus UX audit (before redesign)

Scope: the Flutter client in `lib/` (29 screens, ~50 widgets, Arabic + English).
Method: code review of every screen and the shared `nexus_ui` kit, plus rendered
snapshots of the main screens with a fake backend (`test_ux/`, images in
`test_ux/shots/before_*.png`). No live users were tested; every finding below is
an expert (heuristic) finding, not a measured result.

Heuristics referenced: Nielsen H1–H10, Gestalt, Hick, Fitts, Jakob, Miller /
cognitive load, WCAG 2.2 AA.

## Who uses Nexus (from the code and docs, not invented)

- **Students** (workspace MEMBER): see published tasks, submit files, read
  announcements, chat with classmates and instructors.
- **Instructors / TAs** (OWNER / ADMIN): create workspaces, publish and grade
  tasks, post announcements, manage members.
- Setting: phones (Android first), often between classes, interrupted often;
  Arabic and English, right-to-left for Arabic.
- Primary jobs, in order of frequency: *what is due next* → *open and submit a
  task* → *read what changed* → *message someone*.

## What already works

The code is careful about states (offline strip, cached chats, retry cards,
skeletons), RTL, keep-alive tabs, reduced motion and large tap targets on most
buttons. The redesign keeps all of that.

## Findings

Severity: 4 = blocks or misleads, 3 = major friction, 2 = minor, 1 = cosmetic.

### Visual system and consistency

| # | Finding | Where | Principle | Sev |
|---|---|---|---|---|
| V1 | "Liquid glass" on every card: backdrop blur + saturate + 150° gradient + rim light + inner glow + moving sheen + touch spotlight. Over a flat background the blur shows nothing, it only lowers text contrast and costs GPU on every card (the team already logged Android frame drops). | `GlassSurface`, all screens | Aesthetic-minimalist (H8), performance | 3 |
| V2 | Colour carries no meaning: deadline date tiles rotate amber / blue / mint by list position; announcement chips alternate blue / coral by index; workspace overview tiles use 4 unrelated colours. Users read colour as status, so position-colour is noise that competes with the real red "overdue". | Home, Overview | Gestalt similarity, H4 | 3 |
| V3 | One serif face for everything (body 12–14 px, numbers, buttons) and it is downloaded at first launch, so the first session renders in a fallback and re-lays out. Serif at small sizes on Android is harder to scan in dense lists. | `AppTypography` | Readability, H1 | 2 |
| V4 | Eight button components with overlapping roles (`NexusButton`, `GlassIconButton`, `NexusBrandIconButton`, `NexusSmallIconButton`, `NexusGlassButton`, `NexusWhiteButton`, `NexusMiniButton`, `NexusBadgeIconButton`), two text-field systems and three sheet frames. Same action looks different on different screens. | `nexus_ui` | Consistency (H4) | 2 |
| V5 | Constant decorative motion: rainbow avatar ring spinning in three headers, pulsing notification dot, shimmering headline word, sheen sweeps. Motion that is not caused by the user pulls attention away from content. | headers, login | H8, attention | 2 |
| V6 | Radii 22–28 px on cards, 18 on buttons, pills everywhere: no hierarchy between containers and controls. | all | Gestalt common region | 1 |
| V7 | ALL-CAPS stat labels ("TO DO", "COMPLETED") and small grey text on translucent white (contrast varies with what is behind the glass). | Overview, chips | WCAG 1.4.3 | 2 |

### Navigation and information architecture

| # | Finding | Where | Principle | Sev |
|---|---|---|---|---|
| N1 | "Your workspaces · See all" does nothing (`onAction: () {}`). A dead link on the first screen erodes trust. | Home | H1, H3 | 4 |
| N2 | Reaching a task takes Workspaces → Workspace overview → Tasks → task. The overview is a hub page of three menu tiles ("Explore") plus two stat cards; it shows no actual task or announcement. | Workspace overview | Hick, progressive disclosure done backwards | 3 |
| N3 | The bell opens "Activity", which repeats Home's deadlines and announcements. Users expect a bell to show *new* things; here it is a second copy of Home. | Notifications | Jakob, H2 | 2 |
| N4 | Floating, inset bottom bar (max 350 px wide, 20 px from edges) makes the outer tabs smaller targets and leaves content visible under and beside it. | Shell | Fitts, Jakob | 2 |
| N5 | Theme only light/dark by manual toggle; the app ignores the phone's dark-mode setting. The toggle sits in the login header and the Profile app bar, two different places. | Login, Profile | H7, consistency | 2 |
| N6 | Chat filters (Unread / Groups / Direct) are hidden behind an unlabeled "tune" icon menu. | Chats | Recognition over recall (H6) | 2 |
| N7 | Create actions differ per tab: Workspaces has a round gradient "+" that opens a menu, Chats has a square brand button; neither carries a label. | Workspaces, Chats | H4 | 2 |

### Content, hierarchy and cognitive load

| # | Finding | Where | Principle | Sev |
|---|---|---|---|---|
| C1 | Home's maroon hero repeats the list under it (count, next task, time left) and adds a "progress" bar whose meaning ("fuller = sooner", over a 7-day window) is not explained. | Home | Redundancy, H8 | 3 |
| C2 | Overdue and upcoming deadlines are mixed in one list sorted by date, with no grouping and no cap. | Home | Gestalt proximity, Miller | 3 |
| C3 | A student task card shows up to 6 signals for one fact: "Public" chip, "Due soon" chip, date chip, a coloured side bar, "Not submitted yet" banner, and points. "Public" is on every card for students (it never differs for them). | Tasks | Signal-to-noise, Hick | 3 |
| C4 | Filler copy instead of information: "Ready to excel today?", "Explore", "Workspace overview" as page title (the workspace name is the title). | Home, Overview | H8, UX writing | 2 |
| C5 | "Nothing here yet" empty states describe instead of inviting action; Home "No workspaces yet" has no Join / Create button even though that is the only useful next step for a new user. | Home, Workspaces, Chats | Empty state = invitation | 3 |

### Onboarding and first run

| # | Finding | Where | Principle | Sev |
|---|---|---|---|---|
| O1 | A new account lands on a Home with three empty sections and no path forward. Nothing explains that a workspace (joined by code from the instructor) is what makes Nexus useful. | Home first run | Onboarding, H10 | 4 |
| O2 | Login headline is two hard-coded English fragments ("Welcome" + "back.") with the second word shimmering; in Arabic it renders as Arabic + ".back". "Deactivated by mistake?", "Verify your / email.", "Restore your / account." are hard-coded English too. | Login, OTP, Restore | H2, i18n | 4 |
| O3 | Login says "Sign in with your university credentials" but only asks for an email (no password); the OTP step is not previewed. | Login | H1, match expectations | 2 |

### Accessibility

| # | Finding | Where | Sev |
|---|---|---|---|
| A1 | Section "See all / Show all" links have a 4×6 px padded hit area (~20 px tall), below the 44–48 px target. | `NexusSectionHeader` | 2 |
| A2 | Section titles are not marked as headers for screen readers. | `NexusSectionHeader` | 2 |
| A3 | Hard-coded English tooltips ("Send message", "Previous match", "Switch to dark mode", "More actions") are read in English in the Arabic UI. | composer, search, kit | 2 |
| A4 | Text contrast on glass depends on what is under it; on the maroon hero, 11.5 px pink-on-maroon labels. | Home hero | 2 |

### Engagement and retention

| # | Finding | Sev |
|---|---|---|
| E1 | No "what to do next" anchor: the user must scan the list to work out the next action. Products that people return to daily (calendar, to-do, LMS apps) lead with *the next thing* and one action. | 3 |
| E2 | Progress is invisible: nothing tells a student how much of the week's work is done. A plain, honest completion count is a better motivator than decoration. | 2 |
| E3 | Returning users get no "since you were away" signal outside chats (announcement times exist but nothing marks new). | 2 |

## Prioritised problem list

1. **O2** Hard-coded / split English headlines and labels in Arabic (4)
2. **N1** Dead "See all" link on Home (4)
3. **O1 / C5** First run and empty states give no next step (4 / 3)
4. **N2** Three taps to reach a task; overview hub shows no content (3)
5. **C1 / C2 / E1** Home hero duplicates the list; no "up next"; overdue mixed in (3)
6. **C3** Task cards overloaded with redundant chips (3)
7. **V1 / V2** Glass effects and meaningless colour (3)
8. **N4 / N7** Floating nav bar and inconsistent create buttons (2)
9. **N6** Hidden chat filters (2)
10. **V3 / V5 / V7** Type, motion and contrast (2)
11. **A1–A3** Target size, header semantics, untranslated tooltips (2)
12. **N3 / N5** Bell duplicates Home; theme ignores system setting (2)
