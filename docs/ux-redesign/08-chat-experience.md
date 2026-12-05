# Chat experience: list and conversation (round 5)

Goal: a calm messaging space for long sessions: comfortable to read,
quiet colours, clear hierarchy, the same look in the list and the
conversation, on phone and desktop. All messaging behaviour (sync,
real-time, receipts, replies, attachments, voice, stickers, search,
selection) stays as it is: this round changes presentation.

## Walkthrough findings (before this round)

Rendered with the harness from a seeded local database
(`test_ux/chat_fixture.dart`: 3 direct chats, 2 groups, real history),
`before_chat_list*.png`, `before_chat_thread*.png`.

### Chat list

| # | Finding | Principle | Sev |
|---|---|---|---|
| L1 | The filters All / Unread / Groups are three full-width stacked bars (≈ 240 px, more than a third of the phone screen) before the first chat. | Aesthetic-minimalist, Fitts | 3 |
| L2 | Every conversation is its own bordered card with a gap: five boxes read as five separate objects; borders are the loudest thing on the page. | Gestalt (common region), noise | 3 |
| L3 | Unread is shown only by a badge; the name and preview of an unread chat look almost the same as a read one. | Visibility of status | 2 |
| L4 | The "New chat" button covers the time and preview of the last row. | Error prevention | 2 |
| L5 | Desktop: the list stretches 2,300 px wide (time at the far right, 2 px of content per row); opening a chat replaces the whole window, so you cannot keep the list in view. | Responsiveness, Jakob (desktop messengers are two-pane) | 3 |
| L6 | No sign of which conversation is open (no selected state anywhere). | Visibility | 2 |

### Conversation

| # | Finding | Principle | Sev |
|---|---|---|---|
| T1 | My messages are a saturated maroon gradient with a white rim; in a long session the screen is mostly strong red blocks. | Comfort, contrast without intensity | 3 |
| T2 | The header is three floating pills over the messages; messages scroll visibly behind them and the "Today" chip hides under them. | Clarity, figure/ground | 3 |
| T3 | Received bubbles are near-white on near-white (FAF7F8 on F2F3F5) with a white border: weak separation from the background. | Contrast | 2 |
| T4 | Consecutive messages from the same person keep full spacing; the eye cannot tell turns of the conversation apart. | Gestalt proximity | 2 |
| T5 | Message text is drawn without the app text style (falls back to the engine default font), unlike every other screen. | Consistency | 2 |
| T6 | Bubbles span up to 78 % of a desktop window (≈ 1,000 px lines). | Readability (45–75 characters per line) | 2 |
| T7 | The composer is a pill plus a large maroon circle; fine, but the input, attach and emoji have no visual grouping with the send action. | Consistency | 1 |

## What was built

| Finding | Change |
|---|---|
| L1 | Filters are a row of small pill chips (All · Unread n · Groups) under a filled search field, not stacked full-width bars. |
| L2, L3 | Each conversation is a flat row: 48 px avatar, name, time, preview. Unread means a bold name, a darker preview, the time in the accent colour and a solid count pill. |
| L4 | Mobile list ends with room under the last row, so the "New chat" button never covers it. |
| L5, L6 | At 960 px wide and above, Chats is two panes: a 380 px list on the left and the open conversation on the right (with "Pick a conversation" until you choose). The open row is tinted. "New chat" moves to a pencil in the list header. The conversation has no Back button in the pane. Deleting or leaving the chat closes the pane. |
| T1 | My messages are a soft tint of the chat theme colour (13 % over white; 34 % over dark grey at night) with dark text, not saturated maroon with white text. Per-chat themes still apply, as a tint. |
| T2 | The header is a solid bar with a hairline under it. Messages no longer scroll under floating pills. |
| T3 | Received messages are white cards with a soft shadow on a warm grey canvas (F2F0EC). |
| T4 | Messages in a run from the same person sit 1 px apart, with tight inner corners. Only the last one in the run has a tail. Turns are 6 px apart. |
| T5 | Message text uses the app text style: 15 px, line height 1.4. |
| T6 | Bubbles are at most 540 px wide (78 % on phones). On wide panes the message column is centred and at most 880 px. |
| T7 | The composer is one soft field (emoji, text, attach) with a quiet mic that turns into a filled send button as soon as there is text. |

Unchanged:
- Every API call, the websocket, sync, the local cache, read receipts, reactions, replies, selection, search, voice notes, attachments, themes and the management flows from round 4.
- Only widgets and colours changed.

## Verification

Measured:
- `flutter test`: 716 pass, 1 fail. The failure is `sticker_pack_import_test`, which failed before this work.
- `dart analyze`: no issues in `lib`.
- Two tests were updated on purpose:
  - Bubble ticks are no longer forced white on a light tint.
  - The voice waveform keeps its width.
- One new test: on a 1280 px window, tapping a chat opens it beside the list. The list stays, the row is selected and there is no Back button.

Seen:
- Before and after screenshots of the list (phone and desktop), a direct chat and a group chat, rendered from seeded data (`test_ux/chat_fixture.dart`).
- In these screenshots emoji render as boxes because the harness has no emoji font.

Not verified:
- The real backend and live messages.
- A real phone.
- Arabic (RTL) layout.
- Dark mode, which is built but was not looked at.
- Contrast is computed from the colour values, not measured on a screen.

## Update: restyle withdrawn

On review, the earlier chat look was preferred to the calmer restyle above, so the visual changes were undone:
- Card rows with glass surfaces.
- Stacked filters and the glass search box.
- Maroon gradient bubbles with white text.
- Floating header pills and the earlier composer.
- The original bubble spacing, corners and widths.

What stayed:
- **Two panes on wide windows.** From 960 px wide, the list sits on the left and the open conversation beside it.
- **Open chat outlined.** The open chat's card has a maroon outline.
- **No Back button in the pane.** The "New chat" pencil moves to the list header.
- **Last row clear on phones.** The last row has room below it, so the "New chat" button no longer covers it.

Tests:
- 716 pass, 1 fail. The failure is the old `sticker_pack_import_test`.
- `dart analyze lib test`: no issues.
- The read-tick test is back to its original expectation (white ticks on maroon).

The findings T1–T7 and L1–L3 above stand as notes, not changes.
