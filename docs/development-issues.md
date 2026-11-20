---
noteId: "669bfc30e50211f1bde4974e8d709d03"
tags: []

---

# NEXUS development issue log

Updated 20 November 2026. This log records reported issues, the work on `codex/messaging-cover-image-fixes`, and the checks still outstanding. The local redesign drafts in `tasks/plan.md` and `tasks/todo.md` remain references for scope review.

## Open issues

### Notifications while NEXUS is closed (deferred)

**Reported behavior.** An incoming chat message produces no system notification when the recipient has closed NEXUS.

**App and backend findings.** The Flutter app initializes `flutter_local_notifications`. It creates alerts from incoming WebSocket messages or messages recovered during sync. Both paths require the app to run. The backend checkout at `851e62c` publishes a Kafka messaging event that the WebSocket gateway forwards to connected sockets. The gateway returns when it has no socket for the recipient. The reviewed source has no Android remote push integration, device-token registration, or provider dispatch for chat. A backend event named `PUSH_MESSAGE` travels over the existing WebSocket. All 40 local-notification tests passed. [App notification entry point](../lib/services/notification_service.dart#L384) · [Sync notification path](../lib/services/chat_service.dart#L4279)

**Development work.** Use Android remote push, with Firebase Cloud Messaging as the candidate provider. Flutter needs to request permission, register and refresh the installation token for the signed-in account, remove its association on logout or account switch, and open the authorized conversation when the notification is tapped. The backend needs authenticated token registration and an asynchronous sender triggered by a persisted chat message. Send alerts to eligible recipient devices using a minimal payload and preserve WebSocket delivery and history sync. Coordinate notification deduplication across those paths and retire invalid tokens. [FCM for Flutter](https://firebase.google.com/docs/cloud-messaging/flutter/receive-messages) · [FCM server environment](https://firebase.google.com/docs/cloud-messaging/server-environment)

**Acceptance.** With two signed-in accounts on separate devices and notifications allowed, send a message while the recipient app is open outside the chat, backgrounded, and terminated after an ordinary dismissal. Verify exactly one alert where expected, an authorized tap into the conversation, and no alert on a device after logout. Android Settings **Force stop** is a separate case. Firebase requires the app to be reopened before messages resume after force stop. [FCM app-state requirements](https://firebase.google.com/docs/cloud-messaging/flutter/receive-messages)

### Android notification permission (deferred)

**Confirmed on the test phone.** Android reports `POST_NOTIFICATIONS` as `granted=false` and the app operation as `ignore`. Flutter declares the permission and has a request helper, but the reviewed app has no call site for that helper. This can suppress local alerts even while the app can receive a WebSocket message.

**Development work.** Add an in-app permission request at an appropriate signed-in entry point and a way to recover from denial through system settings. Verify allowed and denied states on Android 13 or later. Enabling **Settings → Apps → NEXUS → Notifications** allows the current build's eligible local notifications while its message handler is running. [Permission helper](../lib/services/notification_service.dart#L350) · [Android notification permission](https://developer.android.com/develop/ui/compose/notifications/notification-permission)

## Implemented issues and verification

| Issue | Change and evidence | Remaining check |
| --- | --- | --- |
| Legacy SQLite upgrades could try to recreate existing schema objects | The v4/v5 fixtures now use the SQL from the corresponding historical commits. Sqflite can also lower the reported version during a rollback while retaining newer tables and columns. Upgrades now add only missing objects. Real SQLite tests cover v4, v5, v6, and downgrade/re-upgrade with data retained. | Device upgrade from an older app installation. |
| Received messages offered a server deletion the backend would reject | The confirmation offers only **Delete for me** to regular recipients. Senders and authorized group admins or owners can still choose **Delete for everyone**. | Confirm the received-message menu on the next Android build. |
| First message stuck in a new direct chat | `a69a447` caches a newly created conversation for the sender, resolves missing conversation details for the first recipient push, and retries a missing acknowledgement using the original message ID. On Android, the first send after chat creation received `SENT`. The other account later synced the conversation and acknowledged delivery. | Verify live push with both accounts online on separate devices. |
| Offline messages waited for an app restart after airplane mode | `bcdc7ca` discards the closed socket before scheduling reconnect and replays the pending queue on its replacement. On Android, two queued messages replayed with their original IDs and each received one `SENT` acknowledgement after Wi-Fi returned. All 23 focused tests passed. | Covered for the reported airplane-mode sequence. |
| Workspace cover stayed unchanged | `a9ac8ef` uploads, links and renders the cover on Create and Edit. A failed link can be retried with the uploaded asset. Focused workspace and Home tests passed. | Verify create and replace on Android, including reopen and a second authorized account. |
| Profile photo needed framing before upload | `5174471` adds a cancellable crop preview and a 512 × 512 export. The framing and profile tests passed. | Verify a live upload, Cancel and retry on Android. |
| Individual and bulk stickers needed framing previews | `9b17297`, `adb8055`, and `e59e195` improve the editor, add bulk review with per-image adjustment, and verify transparent 512 × 512 output on a narrow screen. Focused sticker tests passed. | Verify both save flows and pack persistence after Android relaunch. |
| Green dot implied presence in every chat | `ef241f4` removes the unverified indicators from the header and list. Focused avatar and chat-list tests passed. | A real presence feature needs authoritative, privacy-aware peer status. |

## Draft findings to reproduce

The AI-generated QA notes also mention contrast and interaction concerns around shared cards, profile fields, workspace member rows and the message Delete action. They mention a circular-looking inline photo and a sticker visibility or persistence concern. The current source uses a rounded rectangle for the inline photo renderer. Reproduce the affected screen and build before treating these as confirmed bugs or assigning redesign work.
