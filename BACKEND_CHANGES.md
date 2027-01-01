# NEXUS backend review

**Internal only · 1 January 2027 · Flutter and backend teams**

All seven security, privacy and rules items in Part 1 remain open. Android preview preferences are implemented in production source. Verify the deployed version before enabling the Flutter control.

**First priority** · [#111](https://github.com/TheAmgadX/moltaqa-backend/issues/111) covers removing OTPs from logs and counting incorrect attempts. Group ownership, contact privacy and submission rules are tracked in [#113](https://github.com/TheAmgadX/moltaqa-backend/issues/113), [#112](https://github.com/TheAmgadX/moltaqa-backend/issues/112) and [#116](https://github.com/TheAmgadX/moltaqa-backend/issues/116).

## Release evidence

The 25 December 2026 report used main at `5aa895d`. Main still points there. This review compares it with production at `1d899e2`. The running API Gateway, Assets, Messaging and WebSocket Gateway deployments showed release `8eb93a6`. Other services use different tags. Source findings do not establish the behavior of every running image.

| Part 5 | Confirmed | Remaining check |
|---|---|---|
| 5.1 Media | PR #108 head `4ea85b6` is in the deployed release. The December rollout verified image dimensions, aspect ratio and an HTTPS byte comparison. | Video duration and voice waveform |
| 5.2 Firebase | One ready notification replica and the startup message `FCM delivery enabled` | Receipt on a physical device |
| 5.3 Files | Previous HTTPS upload and download succeeded | Independent external networks |
| 5.4 TLS | LAN ingress exposes HTTP on port 80. An upstream proxy may terminate TLS. | Public API, WebSocket and storage |

Evidence comes from source inspection, read-only Kubernetes checks and the [December rollout record](https://github.com/TheAmgadX/moltaqa-backend/blob/1d899e2/compass/repair.md). No live defect reproduction, test pushes or new file transfers were performed.

## GitHub issue tracker

All 36 report items are tracked in 11 open GitHub issues. Ten grouped issues cover 35 items. Existing issue [#98](https://github.com/TheAmgadX/moltaqa-backend/issues/98) covers bringing previews to main and verifying the rollout. GitHub status checked on 1 January 2027.

| Issue | Backend area | Report items | Status |
|---|---|---|---|
| [#111](https://github.com/TheAmgadX/moltaqa-backend/issues/111) | Authentication and OTP delivery | 1.1, 1.2, 3.8h | Open |
| [#112](https://github.com/TheAmgadX/moltaqa-backend/issues/112) | Profile privacy and presence | 1.4, 2.5, 3.8b | Open |
| [#113](https://github.com/TheAmgadX/moltaqa-backend/issues/113) | Group membership and history | 1.3, 1.5, 3.3, 3.8c | Open |
| [#114](https://github.com/TheAmgadX/moltaqa-backend/issues/114) | Direct chats and receipts | 2.4, 3.5, 3.8e | Open |
| [#115](https://github.com/TheAmgadX/moltaqa-backend/issues/115) | Chat notifications and Android delivery | 2.1, 3.2, 3.7, 3.8d, 5.2 | Open |
| [#116](https://github.com/TheAmgadX/moltaqa-backend/issues/116) | Task access, assignments and submissions | 1.6, 1.7, 2.3, 3.4, 3.8g | Open |
| [#117](https://github.com/TheAmgadX/moltaqa-backend/issues/117) | Workspace alerts and announcements | 3.1, 3.6, 3.8f | Open |
| [#118](https://github.com/TheAmgadX/moltaqa-backend/issues/118) | Workspace lists and Home | 4.1, 4.2, 4.3, 4.4, 4.5 | Open |
| [#119](https://github.com/TheAmgadX/moltaqa-backend/issues/119) | Arabic and Unicode text limits | 2.2 | Open |
| [#120](https://github.com/TheAmgadX/moltaqa-backend/issues/120) | Media and external connectivity | 5.1, 5.3, 5.4 | Open |
| [#98](https://github.com/TheAmgadX/moltaqa-backend/issues/98) | Android preview preferences and rollout | 3.8a | Open |

The original Part 3.8 rows are lettered in order. Parts 4 and 5 use the original row order. The checks below describe what remains to be verified.
 
## Decisions and release coordination

- Decide how OTP actions are identified in verification requests (1.2).
- Agree on group history for new and returning members (1.5) and owner succession (3.3).
- Define the private-task audience (2.3), late revisions (3.4) and supported photo settings (2.5).
- Keep fields additive and optional. Agree on stable error codes for Arabic and English clients. Coordinate notification payloads, new controls and response changes with Flutter before release.
- Keep data-only delivery optional until a compatible Flutter build handles notifications and sound. Keep the existing payload for older or unknown versions.

## Authentication and OTP delivery

### 1.1 · Remove sign-in codes from logs · [#111](https://github.com/TheAmgadX/moltaqa-backend/issues/111)

**Open · Critical**

Auth still prints the recipient and generated code in helper_functions.go. Remove that output and the surrounding debug prints.

**Acceptance check**  
Check sign-in, deletion and restore with synthetic recipients. Confirm no code appears in application or collected logs.

### 1.2 · Count wrong OTP attempts · [#111](https://github.com/TheAmgadX/moltaqa-backend/issues/111)

**Open · Critical**

VerifyOTP looks up a hash of the submitted code before counting failures. Use recipient-based lookup, atomic failure counting and the original expiry. Agree on one active code per recipient or add action context with Flutter.

**Acceptance check**  
Three wrong guesses invalidate the code without extending its lifetime. Test concurrent failures, equal codes for different recipients and separation of actions.

### 3.8h · Deliver SMS codes · [#111](https://github.com/TheAmgadX/moltaqa-backend/issues/111)

**Open · Low**

SendSMS currently records a skipped delivery. Integrate an SMS provider and handle failures without logging codes.

**Acceptance check**  
Verify delivery to an approved test number, provider failures and retries. Confirm skipped sends are never reported as delivered.

## Profile privacy and presence

### 1.4 · Apply email and phone visibility · [#112](https://github.com/TheAmgadX/moltaqa-backend/issues/112)

**Open · High**

The gateway still has privacy TODOs. Filter profile, summary, batch and search responses by viewer. Hide relationship-only fields until the relationship is known.

**Acceptance check**  
Compare self and second-account results for each visibility setting. Nobody must hide the field on every other-user response.

### 2.5 · Resolve Friends and Contacts photo settings · [#112](https://github.com/TheAmgadX/moltaqa-backend/issues/112)

**Decision needed · Low**

The avatar path permits Everyone for other viewers. Decide whether to implement relationship checks or limit the available choices with Flutter.

**Acceptance check**  
Verify self, unrelated and eligible viewer access, including existing saved settings. Unsupported levels must remain private.

### 3.8b · Expose privacy-aware online and last-seen status · [#112](https://github.com/TheAmgadX/moltaqa-backend/issues/112)

**Open · Low**

WebSocket presence is local to the process. Add viewer-aware status and last-seen reporting consistent with last_seen_visibility.

**Acceptance check**  
Test allowed and hidden viewers, multiple devices, disconnect and reconnect without disclosing hidden timestamps.

## Group membership and history

### 1.3 · Protect group ownership · [#113](https://github.com/TheAmgadX/moltaqa-backend/issues/113)

**Open · High**

Member removal protects admins but misses owners. Role updates accept owner as a target role. Restrict ordinary role changes to admin and member and preserve ownership.

**Acceptance check**  
Reject admin removal of an owner, including mixed batches, and unauthorized promotion to owner. Verify membership is unchanged and permitted updates still work.

### 1.5 · Decide new-member history access · [#113](https://github.com/TheAmgadX/moltaqa-backend/issues/113)

**Decision needed · High**

SyncConversation uses the requested sequence without a join boundary. Decide whether to hide prior history. If hidden, record the last sequence on join and preserve existing members’ access.

**Acceptance check**  
Document rejoin behavior. Check sync, edits, deletions, reactions and files on both sides of the boundary for old and new members.

### 3.3 · Allow members to leave a group · [#113](https://github.com/TheAmgadX/moltaqa-backend/issues/113)

**Decision needed · High**

Add a self-only leave action. Decide whether owners must transfer ownership first or an eligible successor is selected.

**Acceptance check**  
An ordinary member can leave without removing anyone else. Verify owner handling, revoked access and no subsequent group pushes.

### 3.8c · Support group photos · [#113](https://github.com/TheAmgadX/moltaqa-backend/issues/113)

**Open · Low**

Add a conversation image reference and authorized upload and update operations.

**Acceptance check**  
Check upload, replacement, removal and retrieval. Unauthorized updates fail and older clients still read conversations.

## Direct chats and receipts

### 2.4 · Prevent duplicate direct conversations · [#114](https://github.com/TheAmgadX/moltaqa-backend/issues/114)

**Open · Medium**

Creation lacks a unique rule for an unordered user pair. Return the existing conversation on retries and races. Plan for existing duplicates without losing messages.

**Acceptance check**  
Concurrent requests in both user orders return one conversation ID and one stored pair. Group creation stays independent.

### 3.5 · Record delivery and read times · [#114](https://github.com/TheAmgadX/moltaqa-backend/issues/114)

**Open · Medium**

Delivery and read positions already sync. Persist server times when positions advance and add delivered_at and read_at to live and sync receipts. Message insertion time serves a different purpose.

**Acceptance check**  
An offline sender sees the same times on reconnect. Duplicate or older acknowledgments never move a time forward. Legacy clients still parse the frames.

### 3.8e · Block unwanted direct contact · [#114](https://github.com/TheAmgadX/moltaqa-backend/issues/114)

**Open · Low**

Add block and unblock controls. Enforce blocks on direct chat creation, messages and push delivery.

**Acceptance check**  
Check new and existing conversations, queued alerts and unblock behavior. Document the shared-group policy.

## Chat notifications and Android delivery

### 2.1 · Set Android push priority · [#115](https://github.com/TheAmgadX/moltaqa-backend/issues/115)

**Open · High**

FCM sets Android notification visibility to PRIVATE but omits android.priority. Set HIGH while preserving the existing payload.

**Acceptance check**  
Inspect serialized FCM requests and confirm an existing Android client still displays a notification when idle.

### 3.2 · Mute conversations per member · [#115](https://github.com/TheAmgadX/moltaqa-backend/issues/115)

**Open · High**

Store muted_until per conversation member, support indefinite mute and clearing, and return the setting in conversation lists.

**Acceptance check**  
Verify push suppression while muted, expiry and unmute. Messages, unread counts and other members’ notifications continue normally.

### 3.7 · Gate data-only Android chat pushes · [#115](https://github.com/TheAmgadX/moltaqa-backend/issues/115)

**Optional, release gated · Optional**

Android previews can already include sender and content. FCM still sends a notification block. Wait for Flutter to provide sound and display handling and agree on a minimum app_version. Return the version in device lookup.

**Acceptance check**  
For supported versions omit notification entirely, retain HIGH priority and data, and check sound and display on a closed app. Older and unknown versions retain visible notifications.

### 3.8a · Verify Android message preview rollout · [#98](https://github.com/TheAmgadX/moltaqa-backend/issues/98)

**Verification pending · Low**

Production source accepts show_message_previews on PUT /api/v1/notifications/devices, stores it per device and defaults to true. The running notification image tag does not establish its source revision.

**Acceptance check**  
Verify the deployed image and migration, then compare opted-in and opted-out devices. Confirm generic fallback, preference persistence and behavior when the field is omitted.

### 3.8d · Support mentions in group messages · [#115](https://github.com/TheAmgadX/moltaqa-backend/issues/115)

**Open · Low**

Include validated mentioned member IDs in messages and define the mute exception for mentions.

**Acceptance check**  
A muted mentioned member gets one alert. Other muted members and nonmembers get none. Blocking and access restrictions still apply.

### 5.2 · Confirm physical-device push receipt · [#115](https://github.com/TheAmgadX/moltaqa-backend/issues/115)

**Verification pending**

The service is ready and logged FCM delivery enabled. Issue #98 records earlier generic Android alerts. Verify receipt on the current build.

**Acceptance check**  
Trace an approved test notification through provider acceptance and physical-device receipt. Record app version, device state and result without tokens.

## Task access, assignments and submissions

### 1.6 · Enforce deadlines and reviewed submission locks · [#116](https://github.com/TheAmgadX/moltaqa-backend/issues/116)

**Open · High**

SubmitTask and UpdateSubmission can replace attachments after grading or expiry. Enforce both checks atomically and agree on stable errors such as deadline_passed and submission_locked.

**Acceptance check**  
Test both paths before, at and after the deadline, after grading and during concurrent grading. Rejections must preserve status, grade and attachments.

### 1.7 · Hide draft tasks and comments · [#116](https://github.com/TheAmgadX/moltaqa-backend/issues/116)

**Open · Medium**

ListTasks filters drafts for members. GetTask and task comment paths lack equivalent checks. Apply the same access rule throughout.

**Acceptance check**  
Members see not found for draft IDs and cannot read or write comments. Managers retain draft access and publication restores normal access.

### 2.3 · Define and enforce private tasks · [#116](https://github.com/TheAmgadX/moltaqa-backend/issues/116)

**Decision needed · Medium**

Published PRIVATE tasks lack audience filtering. Choose managers only, assigned members or retirement of the option with Flutter.

**Acceptance check**  
Verify the approved policy across lists, ID lookup, materials, comments and submissions, including previously saved private tasks.

### 3.4 · Return work for revision · [#116](https://github.com/TheAmgadX/moltaqa-backend/issues/116)

**Decision needed · Medium**

RETURNED exists but grading sets GRADED. Add a manager action with feedback and define whether a return permits resubmission after the deadline.

**Acceptance check**  
Only managers can return work. Verify feedback, allowed resubmission, the deadline exception policy and continued protection of graded work.

### 3.8g · Assign tasks to selected members · [#116](https://github.com/TheAmgadX/moltaqa-backend/issues/116)

**Open · Low**

Add an assignee list and validate workspace membership. Coordinate the visibility decision in 2.3.

**Acceptance check**  
Verify assignment changes, removal of a member and rejection of outsiders. Confirm list, detail and notification audiences agree.

## Workspace alerts and announcements

### 3.1 · Send workspace notifications · [#117](https://github.com/TheAmgadX/moltaqa-backend/issues/117)

**Open · High**

Route workspace.task.published, workspace.announcement.created and workspace.submission.graded to authorized recipients. Exclude the actor. Agree on string data fields notification_id, type, workspace_id and relevant task_id, announcement_id or submission_id with Flutter.

**Acceptance check**  
Check all three event types, retry deduplication and deep links. Only the intended student receives a grade notification with both task and submission IDs.

### 3.6 · Send deadline reminders · [#117](https://github.com/TheAmgadX/moltaqa-backend/issues/117)

**Open · Medium**

The scheduler check only logs and no startup call was found. Start it, select eligible members with work due within 24 hours and persist deduplication across restarts.

**Acceptance check**  
Verify one push per eligible member and task across retries. Exclude submitted work, drafts, expired tasks and unauthorized members.

### 3.8f · Unpin an announcement · [#117](https://github.com/TheAmgadX/moltaqa-backend/issues/117)

**Open · Low**

Allow authorized managers to clear the pinned announcement without pinning another one.

**Acceptance check**  
Verify an empty pinned state after refresh, repeated unpin behavior and refusal for ordinary members.

## Workspace lists and Home

### 4.1 · Include caller role in workspace lists · [#118](https://github.com/TheAmgadX/moltaqa-backend/issues/118)

**Open · Medium**

GET /workspaces lacks the caller role already available on individual workspace detail.

**Acceptance check**  
For a caller with different roles across workspaces, verify every page matches the individual role lookup without per-item client requests.

### 4.2 · Include submission status and comment count on tasks · [#118](https://github.com/TheAmgadX/moltaqa-backend/issues/118)

**Open · Medium**

GET /workspaces/{id}/tasks needs the caller’s submission status and comment_count per task.

**Acceptance check**  
Compare list and detail results for two members, including no submission and private comments. Count only visible comments.

### 4.3 · Include announcement comment counts · [#118](https://github.com/TheAmgadX/moltaqa-backend/issues/118)

**Open · Medium**

GET /workspaces/{id}/announcements needs comment_count per announcement.

**Acceptance check**  
Compare with authorized comment totals across pages, after additions and deletions, including zero comments.

### 4.4 · Page and enrich workspace members · [#118](https://github.com/TheAmgadX/moltaqa-backend/issues/118)

**Open · Medium**

GET /workspaces/{id}/members lacks paging, display name, username and photo ID. Respect photo visibility and preserve older clients.

**Acceptance check**  
Check stable paging across a large workspace, hidden photos and missing profiles. Verify existing clients still receive the expected member list.

### 4.5 · Aggregate Home data · [#118](https://github.com/TheAmgadX/moltaqa-backend/issues/118)

**Open · Medium**

Provide one authorized Home request for deadlines, announcements and workspaces. Agree on limits and ordering with Flutter.

**Acceptance check**  
Compare against the existing endpoints for empty and multi-workspace accounts. Exclude inaccessible workspaces, drafts and restricted tasks.

## Arabic and Unicode text limits

### 2.2 · Count Unicode characters consistently · [#119](https://github.com/TheAmgadX/moltaqa-backend/issues/119)

**Open · High**

Profile and workspace validators count bytes. Conversation creation slices descriptions at byte 250. Use rune counts and rune-safe truncation.

**Acceptance check**  
Accept a 150-letter Arabic bio. Check exact limits and one over for profile and workspace fields. Confirm mixed Arabic and emoji descriptions remain valid UTF-8.

## Media and external connectivity

### 5.1 · Verify video and voice metadata · [#120](https://github.com/TheAmgadX/moltaqa-backend/issues/120)

**Verification pending**

PR #108 is deployed and image dimensions were verified. Video duration and voice waveform round trips still lack live evidence in this review.

**Acceptance check**  
Use approved fixtures to compare submitted and retrieved duration and waveform. Record release and results without signed links.

### 5.3 · Verify file links outside the LAN · [#120](https://github.com/TheAmgadX/moltaqa-backend/issues/120)

**Verification pending**

The previous HTTPS round trip succeeded. Reachability from other networks remains unverified.

**Acceptance check**  
Check upload and download on mobile data and independent Wi-Fi. Compare bytes, validate expiry and redact signed URLs from evidence.

### 5.4 · Verify public HTTPS and WSS · [#120](https://github.com/TheAmgadX/moltaqa-backend/issues/120)

**Verification pending**

The LAN ingress exposes port 80. Public TLS may terminate upstream. Verify client-facing API, WebSocket and storage endpoints before Flutter disables cleartext.

**Acceptance check**  
Record trusted certificate and hostname checks, HTTPS calls, WSS connection and signed storage URL schemes from outside the LAN. Flag any required cleartext connection.
