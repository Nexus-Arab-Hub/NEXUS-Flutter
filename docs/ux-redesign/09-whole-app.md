# Whole app: one product (round 6)

Direction: keep the identity users said they prefer and make it hold
everywhere. That identity is:
- maroon for brand and primary actions;
- white cards with a hairline border on a cool grey ground;
- a serif page title over the platform sans.

No new look. Round 5 showed that the calmer restyle of the chats was not
wanted. The work here is consistency, comfort and feedback.

## Audit (all 22 phone screens rendered side by side, plus counts in code)

| # | Finding | Where | Sev |
|---|---|---|---|
| W1 | The Material theme set only a background (`FAF9FC`, not the palette's `F2F3F5`) and fonts. Every stock dialog, menu, snackbar, bottom sheet, date picker, switch, checkbox and progress indicator therefore used Flutter's default purple, and stayed light in dark mode. | ~150 call sites (`showDialog`, `AlertDialog`, `PopupMenuButton`, `showModalBottomSheet`, `SnackBar`) | 4 |
| W2 | Some screens skipped the palette. They used an older maroon (`7D0418`), private greys and backgrounds, and ignored dark mode. | `member_submission_management_screen` (105 hard colours), `submission_management_screen`, `tasks_screen`, `privacy_settings_screen`, `workspace_overview_screen`, `conversation_management` | 3 |
| W3 | List cards sit 8, 10, 12 or 14 px apart depending on the screen. | members, notifications, tasks, announcements, chats | 2 |
| W4 | Loading is a lone spinner on Members, Announcements and Profile. Home and Chats show skeleton cards, but those were empty boxes. | | 2 |
| W5 | No hover or pointer cursor anywhere in the kit. On desktop nothing says "clickable" until you click. | `PressScale`, used by most cards | 2 |
| W6 | Radii in use: 2, 4, 8, 9, 10, 12, 14, 16, 18, 20, 22, 26, 28 and 999 px. | | 1 |
| W7 | Page changes use the platform default zoom on Android. | | 1 |

## What was built

| Finding | Change |
|---|---|
| W1, W7 | `NexusMaterialTheme.of(palette)` builds the Material theme from the palette, for light and dark, and follows the app's own light/dark setting. Details below the table. |
| W2 | Hard-coded colours in the six screens swapped for palette tokens (`ink`, `ink2`, `ink3`, `accent`, `ground`, `glassBorder`, `inputBorder`, `success`, `successSoft`). They now follow dark mode. File-type icon colours and amber "late" states keep their own colours on purpose. |
| W3 | `NexusSpace` scale: 4 / 8 / 12 / 16 / 24, list gap 12, block gap 16, page margin 20. All card lists use `NexusSpace.listGap`. |
| W4 | `NexusListSkeleton` now looks like the rows it stands in for: avatar, a title line and a shorter detail line, in the card style. It is static, so it schedules no frames. Members, Announcements and Profile use it instead of a spinner. |
| W5 | `PressScale`: with a mouse, a click cursor and a 2 px lift on hover. Touch is unchanged. No lift when the system asks for reduced motion. |

The Material theme from W1 in detail:
- **Buttons:** primary maroon, radius 12, 44 px high.
- **Dialogs:** radius 20.
- **Menus:** radius 14 with a hairline border.
- **Sheet tops:** radius 24.
- **Snackbars:** floating, dark ink.
- **Tooltips:** ink.
- **Controls:** switches, checkboxes, radios, sliders and progress use maroon. The cursor and text selection use maroon too.
- **Date and time pickers:** maroon header.
- **Raised surfaces:** no surface tint, so no purple wash.
- **Page changes:** a short fade-through on Android, Windows and Linux; the native slide with back swipe on iOS and macOS.

Radius scale written into the theme: 8 small controls, 12 fields and buttons, 16 cards and menus, 20 dialogs, 24 sheets.

The existing per-screen values (W6) were not rewritten one by one. They are noted as the next pass.

Unchanged:
- every API call, permission check and flow;
- every screen's layout;
- the chat look the user chose (round 5).

## Caught during verification

The first version of the theme gave every text field a fill and a rounded border. Kit search boxes turn off only the plain `border`, so the theme's border showed inside them as a second box (Members search). The theme now sets only text styles and colours for fields; borders stay with each field.

## Verification

Measured:
- `flutter test`: 716 pass, 1 fail. The failure is `sticker_pack_import_test`, which failed before this work.
- `dart analyze lib test`: no issues.

Seen:
- all phone screens re-rendered and compared with the audit renders;
- a new `material_parts` render shows a stock dialog, snackbar, switch, checkbox, field and buttons under the new theme;
- the desktop and tablet Workspaces renders.

The renderer has no system fonts, so text set in the platform font shows as boxes, and it draws shadows as solid rings. Neither happens in the app.

Not verified:
- a real phone or desktop window, including hover;
- Arabic;
- dark mode on screen;
- the submission screens, which are not in the render set.
