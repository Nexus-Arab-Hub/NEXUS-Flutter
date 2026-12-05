# Nexus design system ("Crest")

Nexus is an academic workspace: deadlines, submissions, announcements and
chat for university students and instructors, in Arabic and English. The
visual system borrows from the vocabulary of that world (a university crest
colour, printed timetables and date stamps) and stays quiet everywhere else,
so the content (what is due, what changed) is the loudest thing on screen.

Code: `lib/widgets/nexus_ui/` (tokens in `nexus_palette.dart`, components in
the other files). Every screen reads these tokens, so a change here changes
the whole app.

## Principles

1. **Content first, chrome last.** Solid surfaces, hairline borders, no blur,
   no sheen, no idle animation. Decoration that does not carry information
   is removed (V1, V5).
2. **Colour means something.** Maroon = brand and the primary action. Red =
   overdue or destructive. Amber = due soon / needs attention. Green = done.
   Blue = submitted / informational. Nothing is coloured by list position (V2).
3. **One bold moment per screen.** On Home it is the *Up next* card; on a
   workspace it is the workspace header. Everything around it is calm.
4. **Say it once.** A fact appears in one place, in one form (C1, C3).
5. **Every empty or error state offers the next step** (C5, O1).

## Colour tokens

| Role | Light | Dark | Use |
|---|---|---|---|
| `ground` | `#F2F3F5` | `#0F1013` | page background |
| `surface` (glassTop/Mid/Bottom) | `#FFFFFF` | `#181A1F` | cards, sheets, bars |
| `inputFill` | `#F7F8FA` | `#1E2126` | fields, sunk areas |
| `inputBorder` / hairline | `#DDE0E5` | `#2C3038` | 1 px borders, dividers |
| `ink` | `#14161B` | `#F1F2F4` | titles, body |
| `ink2` | `#3C424D` | `#C5C9D1` | secondary text (9.9:1 / 10.6:1) |
| `ink3` | `#5B6270` | `#9AA0AB` | captions, icons (6.1:1 / 6.9:1) |
| `primary` | `#7A1426` | `#C23A55` | primary buttons, selected tab |
| `accent` | `#7A1426` | `#F08AA0` | links, selected text |
| `soft` / `softInk` | `#F5E4E7` / `#6A1121` | `#3A1C24` / `#F7B6C4` | tonal buttons, chips |
| `danger` | `#B3261E` | `#FF8A80` | overdue, delete |
| `success` | `#1E6B4A` | `#9EE0C0` | done, graded |

Contrast was checked for every text token on `surface` and `ground`
(WCAG 2.2 AA needs 4.5:1 for body text): all pairs above pass.

The theme follows the phone's light / dark setting unless the user picks one
in Profile (N5).

## Typography

| Style | Face | Size / weight | Use |
|---|---|---|---|
| Display | Source Serif 4 | 28 / 700 | page titles (Workspaces, Chats, a workspace name) |
| Greeting | Source Serif 4 | 24 / 700 | Home greeting, *Up next* title |
| Title | system sans | 17 / 700 | section titles |
| Strong | system sans | 15 / 600 | card titles |
| Body | system sans | 14 / 400, 1.45 | descriptions |
| Small | system sans | 13 / 500 | meta lines |
| Caption | system sans | 12 / 600 | chips, tab labels |
| Numbers | system sans, tabular figures | as context | times, counts |

The serif is reserved for display text (the crest voice). All UI text uses
the platform face (Roboto on Android, SF on iOS, the system Arabic face),
which is already installed, needs no download, and renders Arabic natively
(V3).

## Shape, space, elevation

- Spacing scale: 4, 8, 12, 16, 20, 24, 32. Page gutter 20. Section gap 24.
- Radius by role: cards 16, buttons and fields 12, chips 8, avatars round.
  Containers are rounder than the controls inside them (V6).
- Elevation: cards are flat with a 1 px hairline; only floating things
  (sheets, menus, the snackbar) get a shadow.

## Components (one per job)

| Job | Component |
|---|---|
| Primary action | `NexusButton` (solid maroon, 52 px; `compact` 40 px) |
| Secondary action | `NexusButton(tone: soft)` |
| Destructive | `NexusButton(tone: danger)` + confirm dialog naming the object |
| Icon action in a header | `GlassIconButton` (now a 44 px outlined square) |
| Card / section container | `GlassSurface` (now a solid card) |
| Section title + action | `NexusSectionHeader` (screen-reader header, 48 px action) |
| Status | `NexusToneChip` (8 px radius, semantic tone only) |
| Tabs / filters | `NexusSegmentedTabs`, chat filter chips |
| Bottom navigation | `ChatTabBar` (docked, full width, labelled) |

Legacy variants (`NexusGlassButton`, `NexusWhiteButton`, …) keep working but
render with the same tokens, so they look consistent while screens migrate.

## Motion

- Only motion the user causes: press feedback (scale .98), page push, sheet
  rise, tab indicator slide, list item insert.
- Durations 150–250 ms, ease-out. No idle loops (spinning rings, pulsing
  dots, sheens, shimmering text are off).
- `MediaQuery.disableAnimations` (reduce motion) turns transitions into cuts.
