# Chat management (round 4)

Goal: starting a direct chat, creating a group, adding people and managing
a conversation should each feel like one natural flow, on phone and
desktop, with every action wired to the existing API.

## Walkthrough findings (before this round)

Walked through in code and on the harness as a student who wants to (a)
message a classmate, (b) start a study group, (c) add someone later.

| # | Finding | Principle | Sev |
|---|---|---|---|
| H1 | "New chat" first asks Direct or Group in a sheet, then opens a page: a decision before the user has seen anyone. | Hick, fewer steps | 3 |
| H2 | The page shows **nobody** until you type 2+ letters of a name: you must recall the exact name or username of a classmate. The people you share courses with are never suggested. | Recognition over recall (H6) | 4 |
| H3 | Direct chat: tap a person (becomes a chip), then tap "Create" in the top corner, then the list reloads and you still have to find and open the chat: 3 taps + a search, and you do not land in the conversation. | Fewer steps, feedback | 3 |
| H4 | Group: name and description form first, member search last; selected people disappear from the list and show as "Name ✕" text chips; "Create" sits in the top corner, far from the thumb. | Progressive disclosure, Fitts | 3 |
| H5 | Add members to a group: one person at a time, each through a confirmation dialog; nobody is suggested until you type. Adding five people means five searches and ten taps. | Efficiency (H7) | 3 |
| H6 | Group info: the group name and description are always-open form fields with an "Update" button; it reads as a settings form, not a group. | Aesthetic-minimalist (H8) | 2 |
| H7 | Chat list search only matches conversations; a classmate you have never messaged cannot be found from Chats. | Visibility, information scent | 3 |
| H8 | Validation messages are hard-coded English ("Select exactly one member…"), "Show more (n)" too; "X added." / "The server did not add X." also. | i18n (H2) | 2 |

## New flows

```
Chats ── "New chat" (one tap, no type question)
          ├─ People from your workspaces (shown before typing; search narrows them,
          │  2+ letters also searches everyone on the server)
          ├─ tap a person ─────────────► the direct chat opens (existing one reused)
          └─ "New group" row
                ├─ name field at the top (one line; description optional)
                ├─ tap people: round check fills, face appears in the strip above
                └─ "Create group · n" (bottom, thumb reach) ─► the new group opens

Group info
  ├─ header: photo, name, "Group · n members", quick actions:
  │     Add people · Edit (admins) · Media
  ├─ Edit opens a small sheet (name, description, Save) instead of an open form
  ├─ Members: you first, admins next, search when long; tap a person →
  │     Message · Make admin / member · Remove (only what your role allows)
  └─ Add people: same picker as "New group" (suggestions, multi-select,
        "Add n people") → one request, one confirmation snackbar

Chats search: matching conversations, then "People" (classmates you can
message) → tap starts or opens the direct chat.
```

## Measured step counts (from code)

Counted from the code paths, "taps" not counting typing.

| Task | Before | After |
|---|---|---|
| Message a classmate you have never messaged (from Chats) | 5 taps + type 2+ letters of their name: New chat, Direct, pick, Create, then find and open the chat in the list | 2 taps, no typing: New chat, the person; you land in the chat (an existing one is reused) |
| …or from the Chats search box | impossible (search only matched conversations) | type part of the name, 1 tap on them under "People" |
| Create a group with 3 classmates | 2 + 3 × (search + tap) + Create, name first | New chat, New group, name, 3 taps, "Create group · 3"; no searches; you land in the group |
| Add 3 people to a group | 3 × (Add member, search, tap, confirm) = 12 taps + 3 searches | Add people, 3 taps, "Add 3 people" = 5 taps, one request |
| Rename the group | always-open form on the info page, Update | Edit group, change, Save (Save is disabled until something changed) |
| Message / promote / remove a member | tiny ⋮ menu, no Message | tap the person: Message · Make admin / member · Remove (only what your role allows); chat icon on each row |

## What was built

- `lib/services/people_directory.dart` (new): the people you share a
  workspace with, from the existing endpoints (`GET /workspaces`,
  `GET /workspaces/{id}/members`, `GET /users/{id}` for missing names),
  5-minute cache, best effort (a failure only means no suggestions).
- `new_conversation_screen.dart`: one picker. People from your workspaces
  are listed before typing (with their shared courses); 1 letter filters
  them locally, 2+ letters also searches the server as before (same
  debounce, stale-response guard, "Show more", photo loading). Tapping a
  person returns a `NewChatPick`; a "New group" row switches the same list
  to multi-select: name at the top (description behind "Add a
  description"), round checks, faces in a strip above (tap to remove),
  "Create group · n" at the bottom, enabled only when it can succeed.
  System Back in group mode returns to the people list. Validation texts
  and "Show more (n)" are localized.
- `chat_screen.dart`: "New chat" opens the picker directly (the
  Direct/Group sheet is gone). A picked person goes through the existing
  `openDirectChat` (reuses the chat, otherwise creates it) and opens it; a
  created group is announced ("Group “…” created") and opened. Search now
  shows a "People" section under the matching chats; tap starts or opens
  the chat.
- `add_conversation_member_sheet.dart`: "Add people" is a multi-select
  with classmates suggested, search for anyone, picked faces as chips,
  existing members shown as "Already in the group" (not pickable), and one
  "Add n people" button that sends **one** `addUsers` call with every id.
  The per-person confirmation dialog was removed: picking is the choice,
  the button states the result, and Remove undoes a mistake. Feedback is
  localized ("Lina Saleh added", "3 people added", or "The server did not
  add …" when the refreshed list says so).
- `conversation_management.dart` (group info): header with name,
  "Group · n members", description and three quick actions (Add people,
  Edit group, Media & files; only those your role allows). Edit is a small
  sheet (name, description, Save) instead of an always-open form. Members:
  you first, then owner/admins, then by name; search from 9 people; role
  chips only for Owner/Admin; tap a person for Message / Make admin /
  Make member / Remove (per `ConversationRolePermissions` and the existing
  remove rule); a chat icon on each row messages directly. Role-change
  feedback is localized.
- `chat_detail_screen.dart`: an info (ⓘ) button next to Search opens
  conversation info; tapping the name still works.

All actions call the same service methods as before
(`createConversation`, `getConversationFromServer`,
`findDirectConversationWith`, `addUsers`, `removeUsers`,
`updateMemberRole`, `updateConversation`, `deleteConversation`); no API or
backend change.

## Verification

- `dart analyze lib`: no issues.
- `flutter test`: 715 passed, 1 failed (the same `sticker_pack_import_test`
  baseline failure).
- Tests changed on purpose (comments in each):
  `new_conversation_type_test` (rewritten for the picker: suggestions
  before typing, local narrowing, one-tap pick, group create enabling,
  Back leaves group mode), `new_conversation_search_test` (selection is
  checked in group mode; suggestions off), `audit_fixes_widget_test` C19
  (pinned on "Create group"), `add_conversation_member_sheet_test`
  (multi-select: one request with exactly the picked ids, unpick, failed
  add keeps picks and retries, double taps send one request, existing
  members not pickable, suggestions narrowed locally). New:
  `chat_list_cache_first_test` "search lists matching classmates under
  People".
- Screens: `test_ux/shots/after_chat_new.png`, `after_chat_new_group.png`,
  `after_chat_add_people.png`, `after_chat_group_info.png`,
  `after_chat_member_actions.png`, `after_chat_edit_group.png`.
- Not verified: against the real backend (in particular how long the
  people list takes for an account in many large workspaces: it makes one
  members request per workspace, 4 at a time, then caches), on a phone,
  and in Arabic (harness has no Arabic font). The people suggestions only
  include people who share a workspace with you; anyone else is still
  found by server search.
