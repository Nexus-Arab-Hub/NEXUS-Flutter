# NEXUS: Backend Changes Needed

| | |
| --- | --- |
| **For** | Backend team (`moltaqa-backend`) |
| **From** | Flutter team |
| **Date** | 25 December 2026 |
| **Checked against** | Backend commit `5aa895d` (14 December 2026) |
| **How it was checked** | By reading the code. Nothing was changed, and the problems were not reproduced on a running server. |

> **Internal document.** Part 1 describes security problems that are still open. Please do not share it outside the team.

## Overview

Do Part 1 first. Inside each part, items are in the order we suggest.

| # | Change | Type | Priority |
| --- | --- | --- | --- |
| 1.1 | Stop printing sign-in codes in the logs | Security | Critical |
| 1.2 | Count wrong sign-in codes | Security | Critical |
| 1.3 | Protect the group owner role | Security | High |
| 1.4 | Apply email and phone visibility | Privacy | High |
| 1.5 | Hide old group messages from new members | Privacy | High, needs a decision |
| 1.6 | Block late and already reviewed submissions | Rules | High |
| 1.7 | Hide draft tasks when opened by ID | Rules | Medium |
| 2.1 | Send Android pushes with high priority | Bug | High |
| 2.2 | Count characters, not bytes | Bug | High for Arabic |
| 2.3 | Enforce private tasks, or remove the option | Unfinished | Medium |
| 2.4 | Prevent duplicate direct chats | Bug | Medium |
| 2.5 | Photo visibility: Friends and Contacts | Unfinished | Low |
| 3.1 | Push for tasks, announcements and scores | Feature | High |
| 3.2 | Mute a conversation | Feature | High |
| 3.3 | Leave a group | Feature | High |
| 3.4 | Return a submission for changes | Feature | Medium |
| 3.5 | Real delivered and read times | Feature | Medium |
| 3.6 | Deadline reminders | Feature | Medium |
| 3.7 | Data-only chat pushes | Improvement | Optional |
| 3.8 | Smaller features | Feature | Low |
| 4 | API fields that would save requests | Performance | Medium |

---

## Part 1: Security, privacy and rules

### 1.1 Stop printing sign-in codes in the logs

- **Where:** `services/auth-service/internal/service/helper_functions.go:46`
- **Problem:** every generated code is printed together with the email or phone number: `[TESTING] Generated OTP for ...`. Anyone who can read the logs can sign in as any user, or confirm the deletion of an account.
- **Change:** remove the line. If it is needed for local work, print it only behind a development setting that is off by default. Remove the nearby `[DEBUG]` lines too.
- **Done when:** a sign-in on the deployed server leaves no code in any log.

### 1.2 Count wrong sign-in codes

- **Where:** `auth_service.go:73` (`VerifyOTP`) and `infrastructure/cache/redis/otp_transactions.go` (`cacheKey`)
- **Problem:** the code is stored under a key made from **the code itself**. A wrong code finds no record, so it returns "not found" and no attempt is counted. The limit of 3 attempts does not work for ordinary wrong guesses. Only the per-IP rate limit slows guessing down. Also, if two users receive the same code at the same time, the second overwrites the first.
- **Change:** store the record under the recipient and the action, load it by the email or phone in the request, compare the hashes, and increase the attempts on every mismatch. Keep the remaining lifetime when saving a failed attempt, because `Save` currently restarts the five minutes.
- **Watch out:** `verify-otp` does not carry the action, and the same endpoint serves sign-in, delete and restore. Either keep one active code per recipient, or add the action to the request and agree on it with us.
- **Done when:** the third wrong code for one email locks that code, and two users with the same code can both sign in.

### 1.3 Protect the group owner role

- **Where:** `services/messaging-service/internal/service/validation.go:32` and `service.go:459` (`UpdateMemberRole`)
- **Problem:**
  1. When removing members, the code protects admins but does not check for the owner. An admin can remove the owner.
  2. The new role is used without checking its value. An admin can send `owner` and make a member an owner.
- **Change:** never let an admin remove the owner. Accept only `admin` and `member` in `UpdateMemberRole`. If ownership transfer is wanted, make it a separate action for the owner.
- **Note:** the app does not offer these actions, but a direct API call can do them.
- **Done when:** both requests return a permission or validation error.

### 1.4 Apply email and phone visibility

- **Where:** `services/api-gateway/internal/handlers/user_handlers.go:107` and `:375` (both are TODO comments)
- **Problem:** users can choose who sees their email and phone, and the choice is saved. `GetUser` still returns both to any signed-in user, and `GetUserSummary` returns the phone number. The batch summaries and people search use the same `UserSummary` message, which also has a phone field.
- **Change:** when the caller is not the owner, clear the fields their settings hide. Apply the same rule everywhere another person's data is returned, including the batch summaries and people search. Until friends and contacts exist, treat those two levels as hidden.
- **Done when:** a second account gets an empty email or phone for a user who chose Nobody, on every user endpoint.

### 1.5 Hide old group messages from new members

- **Where:** `services/messaging-service/internal/service/service.go:1056` (`SyncConversation`)
- **Problem:** a person added to a group receives every message from its first day. `joined_at` is saved but never used.
- **Decision needed:** should new members see the old messages? We recommend hiding them, because people wrote them before the new member was there.
- **Change, if hidden:** save the conversation's last `seq_id` when a member is added, and never return messages, edits, deletions or reactions before it. Give existing members `0`, so they lose nothing. Apply the same limit to files.
- **Done when:** a new member sees only messages sent after they joined, and older members still see everything.

### 1.6 Block late and already reviewed submissions

- **Where:** `services/workspace-service/internal/service/submission_ops.go` (`SubmitTask`, `UpdateSubmission`)
- **Problem:**
  1. The deadline is not checked. Only the app blocks late work.
  2. A reviewed submission can still be replaced. Its status goes back to `SUBMITTED`.
- **Change:** reject both cases in both functions, with an error code we can recognize, such as `deadline_passed` and `submission_locked`. If a returned submission may be sent after the deadline (item 3.4), please tell us the rule.
- **Done when:** a direct API call after the deadline, or after review, is refused and the files do not change.

### 1.7 Hide draft tasks when opened by ID

- **Where:** `services/workspace-service/internal/service/task_ops.go:48` (`GetTask`)
- **Problem:** `ListTasks` hides unpublished tasks from members, but `GetTask` checks only that the caller is a member. A member who has the ID can open a draft. Task comments have the same gap.
- **Change:** return "not found" to members when `IsDelivered` is false.
- **Done when:** a member gets "not found" for a draft, and managers can still open it.

---

## Part 2: Bugs and unfinished behavior

### 2.1 Send Android pushes with high priority

- **Where:** `services/notification-service/internal/delivery/fcm.go:53`
- **Problem:** the payload does not set `android.priority`. On an idle phone, the app's background work can be delayed. The recipient's phone then confirms delivery late, and the sender keeps seeing one tick.
- **Change:** add this to the message. Keep everything else as it is.

```json
"android": { "priority": "HIGH" }
```

- **Done when:** the FCM request contains the field and existing app versions still show notifications.

### 2.2 Count characters, not bytes

- **Where:**
  - `services/user-service/internal/service/validation.go:85-104` (bio, bio status, display name, username)
  - `services/workspace-service/internal/service/validation.go:36-102` (names, descriptions, titles, comments)
  - `services/messaging-service/internal/service/service.go:237` (group description)
- **Problem:** Go's `len` counts bytes, and an Arabic letter takes 2. Arabic users get about half of each limit. The app allows a 150-character bio, but the server refuses Arabic text after about 125 letters. The group description is also cut at byte 250, which can split a letter and produce invalid text.
- **Change:** use `utf8.RuneCountInString(value)` for limits, and cut text by runes.
- **Done when:** 150 Arabic letters are accepted as a bio, and a long Arabic group description is saved correctly.

### 2.3 Enforce private tasks, or remove the option

- **Where:** `services/workspace-service/internal/service/task_ops.go` (`ListTasks`, `GetTask`)
- **Problem:** a task can be saved as `PRIVATE`, but nothing uses the value when returning tasks. Once published, every member can see it.
- **Decision needed:** what does "private" mean: managers only, or chosen members? For chosen members, tasks also need a list of assigned people.
- **Change:** enforce the agreed meaning in every task endpoint. If it is not needed, tell us and we will remove the option from the app.

### 2.4 Prevent duplicate direct chats

- **Where:** `services/messaging-service/internal/service/service.go:228` (`CreateConversation`)
- **Problem:** the server creates a new direct chat even when the same two people already have one. The app looks for an existing chat first, but two people starting at the same moment, or a phone that has not synced yet, can still create a second one.
- **Change:** for direct chats, return the existing conversation if there is one. Add a unique rule for the pair in the database, so two simultaneous requests cannot both succeed.
- **Done when:** two simultaneous requests return the same `conversation_id`.

### 2.5 Photo visibility: Friends and Contacts

- **Where:** `services/api-gateway/internal/handlers/user_handlers.go:210`
- **Problem:** the photo is shared only when the level is Everyone. Friends and Contacts act like Nobody, because the system has no friends or contacts.
- **Change:** build that relationship, or agree with us to offer only Everyone and Nobody for now. The second choice is much smaller.

---

## Part 3: Features that need the backend

### 3.1 Push for tasks, announcements and scores

- **Today:** `workspace-service` already publishes `workspace.task.published`, `workspace.announcement.created` and `workspace.submission.graded`. `email-service` receives task and score events but only logs them, and the notification service does not listen to any of the three, so nobody is alerted.
- **Needed:** consume these events and push to the right people. Suggested data, all as strings:

```json
{
  "notification_id": "...",
  "type": "workspace.task.published",
  "workspace_id": "...",
  "task_id": "..."
}
```

- Use `announcement_id` for announcements, and both `task_id` and `submission_id` for scores. Do not notify the person who made the change.
- **App work after:** show the notification and open the right page. Please agree on the types and fields with us before release.

### 3.2 Mute a conversation

- **Today:** there is no mute setting anywhere. Muting only in the app would be incomplete, because the server would keep sending pushes.
- **Needed:** save `muted_until` per member and conversation, with a value for "always". Add an endpoint to set and clear it, return it with the conversation list, and skip pushes while it is active. Messages and unread counts continue as normal.
- **App work after:** the mute option and its icon.

### 3.3 Leave a group

- **Today:** only owners and admins can remove people (`validation.go:22`), so an ordinary member cannot leave.
- **Needed:** let any member remove **only themselves**, for example with `POST /api/v1/conversations/{id}/leave`. An owner must hand over the group first, or the server picks the next admin. Please tell us which.
- **App work after:** the Leave button and its confirmation.

### 3.4 Return a submission for changes

- **Today:** the status `RETURNED` exists and the app can display it, but nothing sets it. Review always sets `GRADED`.
- **Needed:** an action for managers to return a submission with a comment, and a rule that lets the member submit again.
- **App work after:** the "Return" button.

### 3.5 Real delivered and read times

- **Today:** `MESSAGE_DELIVERED` and `MESSAGE_READ` contain a position (`seq_id`) but no time. If the sender was offline, the app cannot know when it really happened.
- **Needed:** save the server time when a position moves forward, and send `delivered_at` and `read_at` in the live frames and in the sync response (`messages_delivered`, `messages_reads`).
- **Note:** a position covers several messages. One time per position is acceptable if the history of positions is not kept.

### 3.6 Deadline reminders

- **Today:** `checkAndSendDeadlineReminders` in `scheduler.go` only writes a log line, and no call that starts the scheduler was found. The event type exists, but `email-service` only logs it.
- **Needed:** start the scheduler, find tasks due in the next 24 hours, skip members who already submitted, and remember what was sent so nobody is reminded twice. Send it through the push from item 3.1.

### 3.7 Data-only chat pushes (optional)

- **Today:** every push has the fixed English text "New message". Android draws it first, then the app replaces it with the sender's name and the message. The user may briefly see the generic text.
- **Needed:** for Android chat messages, leave out the `notification` block completely (not `null`) and keep high priority and the same `data` fields.
- **Do not release this before the app update.** Current versions rely on Android's notification for sound, and would become silent or show nothing.
  1. We release a version that alerts by itself and reports a new `app_version`.
  2. You send the new payload only to that version or newer. `app_version` is already stored, but `Devices.ForUser` does not return it.
- **Trade-off:** some phones block closed apps, and those users could miss notifications. The current behavior is safer if that matters more.

This replaces our earlier proposal that used a `supports_data_push` field.

### 3.8 Smaller features

| Feature | What the backend needs |
| --- | --- |
| **Message preview setting** | Accept and save `show_message_previews` in `PUT /api/v1/notifications/devices`, and use it when writing the push text. The app part is ready but switched off, because the field is not in the current backend. |
| **Online and last seen** | Save and share the status, and respect `last_seen_visibility`, which already exists |
| **Group photo** | An image field on the conversation, an upload and an update |
| **Mentions** | Mentioned user IDs in the message, and a push that ignores mute |
| **Blocking** | A block list that stops messages, new chats and pushes |
| **Unpin an announcement** | An unpin action. Today a pin is removed only by pinning another announcement. |
| **Assign a task to people** | A list of assigned members on the task |
| **SMS codes** | An SMS provider. Requests are recorded today, but nothing is sent. |

---

## Part 4: API fields that would save requests

These are not bugs. Without these fields the app must send extra requests for each item, which makes Home and lists slower as a workspace grows.

| Endpoint | Please add | What the app does today |
| --- | --- | --- |
| `GET /workspaces` | The caller's `role` for each workspace | One `/role` request per workspace |
| `GET /workspaces/{id}/tasks` | The caller's submission status for each task, and `comment_count` | Extra requests per task |
| `GET /workspaces/{id}/announcements` | `comment_count` | Loads the comments only to count them |
| `GET /workspaces/{id}/members` | Name, username and photo ID, and paging for large workspaces | Asks for the names separately |
| Home | One endpoint with deadlines, announcements and workspaces | Builds Home from many requests |

---

## Part 5: Please confirm on the deployed server

These depend on the running server, so the code cannot answer them.

- [ ] Is the media metadata change (pull request 108) deployed? The app already sends image size, video length and voice waveform.
- [ ] Is the notification service running with its Firebase credentials? Without them, devices register but no push is sent.
- [ ] Do file upload and download links work from any network, not only the internal one?
- [ ] Is TLS on for the API, the WebSocket and file storage? We can then block unencrypted connections in the app.

---

## Working agreements

- **Add, do not rename.** New fields should be optional, so older app versions keep working.
- **Use stable error codes.** The app is in Arabic and English, so it translates codes and does not show the server's text.
- **Tell us before release** when an item says "App work after" or changes an existing response.
