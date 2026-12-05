# Before / after, reasoning and evaluation

Screenshots: `test_ux/shots/before_*.png` (original app) and
`test_ux/shots/after_*.png` (this redesign), rendered by the same harness
(`test_ux/screens_test.dart`) with the same fake data at 390 × 844.
Arabic glyphs show as boxes in these images because the test harness has no
Arabic font loaded; on a device they render normally.

## What changed and why

| Area | Before | After | Why (problem → principle) |
|---|---|---|---|
| Surfaces | Blurred "liquid glass" cards with gradients, rim light, sheen and touch spotlight | Solid white cards, 1 px hairline, faint shadow (none in dark) | V1: the blur showed nothing on a flat ground, lowered contrast and cost frames. Aesthetic-minimalist design (H8). |
| Colour | Date tiles and chips coloured by list position; four unrelated accent colours on overview tiles | Maroon only for brand and primary actions; red / amber / green only for status | V2: colour should mean one thing (Gestalt similarity, consistency H4). |
| Type | One downloaded serif for everything | Serif only for display headings; platform sans for UI and body, tabular numbers | V3: readability at small sizes; no re-layout on first launch. |
| Shape | 22–28 px radii everywhere | Cards 16, controls 12, chips 8 | V6: hierarchy between containers and controls. |
| Motion | Spinning avatar ring, pulsing dot, shimmering headline, sheen sweeps | Motion only in response to the user (press, page, 220 ms rise-in) | V5: unprompted motion competes with content. |
| Login | "Welcome" + "back." hard-coded English, shimmering; dead "Help & Support · Privacy Policy" | One localized headline; "How sign-in works" sheet with the 3 steps | O2, O3, H10 help and documentation. |
| Home | Maroon hero repeating the list + unexplained progress bar; one mixed list; dead "See all"; empty first run | "Up next" card with one action; Overdue / Coming up groups capped at 4; working "See all"; first-run card with Join / Create | C1, C2, E1, N1, O1; Hick's law (one primary action), progressive disclosure. |
| Workspace | Hub page: 2 ALL-CAPS stat cards + 3 coloured "Explore" tiles | Next 3 tasks (one tap to a task) + plain rows for Tasks / Announcements / Members | N2, C4, V7; fewer steps to content. |
| Task cards | Up to 6 signals: "Public", stage, date, colour bar, "Not submitted yet" strip, points | "Public" hidden for students (shown to staff, or when private); no strip on ordinary open tasks; strips kept for overdue / submitted / graded / returned | C3: signal-to-noise; the stage chip already says "To do". |
| Bottom bar | Floating 350 px pill with edge fade | Full-width bar docked to the bottom with a top hairline and a 3 px indicator | N4: larger outer targets (Fitts), the platform convention (Jakob). |
| Create buttons | Round gradient "+" (Workspaces), square icon (Chats), no labels | One `NexusFab` with icon + label ("Add workspace", "New chat") | N7: consistency, recognition over recall. |
| Chat filters | Behind an unlabeled tune icon; labels hard-coded English | Visible chips All / Unread / Groups, localized, 44 px tall | N6, A3. |
| Empty states | "Nothing here yet" | Says what to do and offers the action ("Start a chat", "Clear filters", "Join with code") | C5. |
| Theme | Manual light/dark only, toggle in two places | System by default; Appearance (System / Light / Dark) in Profile; quick toggle on Login only | N5, H7. |
| Accessibility | ~20 px "See all" targets; headings not marked; English tooltips in Arabic | ≥ 44 px targets on section actions and chips; `Semantics(header)` on section titles and headlines; 12+ tooltips and snackbars localized | A1–A3, WCAG 2.5.5 / 1.3.1. |

## Evaluation

### What was measured
- **Step counts** for the main flows, counted from the code paths (see
  `03-ia-and-flows.md`): joining a first workspace 4 → 2 taps, task from a
  workspace 3 → 2, unread chats 2 → 1, Home → all workspaces impossible → 1.
- **Automated tests**: results below.
- **Static analysis**: `dart analyze lib` reports no issues.

### What was *not* measured (expected effects only)
No usability sessions were run with students or instructors, so there are
**no measured task-completion rates, task times, error rates or
satisfaction scores** in this report. The following are expectations based
on the principles above, to be checked in a study:
- Faster first-run activation (the next step is on Home instead of in
  another tab behind an unlabeled button).
- Fewer missed deadlines (overdue grouped and red; next task leads Home).
- Better perceived quality / trust (no dead links, no English in the Arabic
  UI, calmer visuals).

### Suggested study to confirm (for the course)
5–8 students, think-aloud, tasks: (1) join a workspace with a code,
(2) find what is due next and open it, (3) submit it, (4) find unread
chats, (5) switch to dark mode. Record success, time, errors and a SUS
questionnaire on the old build and the new build (counterbalanced).

## Testing results

Measured on this machine (Flutter 3.47.2, Windows):

| Run | Result |
|---|---|
| `flutter test` before the redesign (baseline) | 709 passed, 1 failed |
| `flutter test` after the redesign | 710 passed, 1 failed |
| `dart analyze lib` | No issues |

The one failure in both runs is `sticker_pack_import_test.dart` ("a pack
stays hidden until all its files and name are saved"); it fails the same
way before and after and does not touch any redesigned code.

Tests changed on purpose because the behaviour they pinned was redesigned
(each edit has a comment in the test):
- `home_layout_test.dart`: "caught up" now needs at least one workspace;
  a new test checks the first-run card and its Join button.
- `home_refresh_test.dart`: first load shows a list skeleton instead of a
  bare spinner; the workspace name now sits in the "workspace · time" line.
- `chat_list_cache_first_test.dart`: finds the labelled "New chat" button
  by its semantics label instead of an icon tooltip.
- `chat_list_scroll_work_test.dart`: the avatar ring no longer spins, so the
  test now checks it paints no animated layer.
- `stage2_performance_test.dart`: glass surfaces no longer blur, so the
  test now checks there is no `BackdropFilter` at all.

A bug found by the tests and fixed: the new "How sign-in works" link was
first pinned to the bottom of the screen and covered "Resend code" on short
screens (`otp_screen_test.dart`). It now sits at the end of the page.

Screenshot harness: `flutter test test_ux --update-goldens
--dart-define=SHOT=after` (11 of 12 screens render; the Members screen
test fails in the harness because of its fake backend, not the app).

## Limitations and open items
- **N3 not done**: the bell's "Activity" page still overlaps Home. Making
  it a true "new since last visit" feed needs read-state from the backend.
- **E2 / E3 partly done**: Home shows counts (due soon, overdue) but there
  is no weekly completion progress or "new since you were away" marker:
  the API does not return completion history or last-seen times.
- **V4 partly done**: the button family was restyled into one look, but
  the eight button classes still exist in code; merging them is a refactor
  for later.
- OTP sign-in against the real backend and dark mode on a physical device
  were not exercised in this pass; the screenshots are from the test
  harness with a fake backend.
- Arabic was checked through localization keys and RTL-aware icons, not
  visually (harness has no Arabic font).
