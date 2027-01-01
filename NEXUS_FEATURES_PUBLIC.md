# NEXUS: Features Documentation

| | |
| --- | --- |
| **Product** | NEXUS, a team workspace and messaging app |
| **App version** | 1.0.0 (build 1) |
| **Document date** | 25 December 2026 |
| **Interface languages** | English and Arabic (right-to-left) |

## Table of contents

1. [Project Overview](#1-project-overview)
2. [What Is NEXUS?](#2-what-is-nexus)
3. [Problems NEXUS Solves](#3-problems-nexus-solves)
4. [Target Users](#4-target-users)
5. [Core Product Capabilities](#5-core-product-capabilities)
6. [Complete Features Inventory](#6-complete-features-inventory)
7. [Detailed Chat & Messaging Features](#7-detailed-chat--messaging-features)
8. [User Experience and Application Navigation](#8-user-experience-and-application-navigation)
9. [Technical Overview](#9-technical-overview)
10. [Summary: What NEXUS Offers](#10-summary-what-nexus-offers)

---

## 1. Project Overview

NEXUS is a mobile application built with Flutter and supported by a set of Go backend services. It brings three things into one app:

- **Workspaces**, where a team shares announcements, assigns tasks, collects submitted work and reviews it.
- **Chat**, for private and group conversations with text, voice, media and files.
- **A personal Home page**, which gathers deadlines and announcements from every workspace the user belongs to.

The app has three main tabs: **Home**, **Workspaces** and **Chats**.

---

## 2. What Is NEXUS?

NEXUS is a place for a group of people to **talk, plan and work together**.

A person signs in with an email address and a one-time code. They create a workspace, or join one with an invite code. Inside it, managers publish announcements and tasks, and members read, comment and hand in their work. Managers then score the work and write feedback. Alongside this, everyone can chat one-to-one or in groups.

**Core value proposition:** conversation and organized work live in the same app. A deadline, the announcement about it, the submitted files, the feedback and the discussion do not have to be spread over separate tools.

| Pillar | How the features support it |
| --- | --- |
| **Communication** | Direct and group chats, voice messages, media, announcements, comments |
| **Collaboration** | Shared workspaces, member roles, file attachments, feedback on submitted work |
| **Productivity** | Deadlines grouped by urgency, submission tracking, search, offline access |

---

## 3. Problems NEXUS Solves

| Problem | How NEXUS addresses it |
| --- | --- |
| Work and conversation are split between apps | Workspaces and chat share one app and one account |
| Important notices get lost in chat | Announcements have their own area, can be pinned, and appear on Home |
| Deadlines are easy to miss across several teams | Home and Tasks group deadlines as overdue, due in the next 7 days, or later |
| It is hard to see who has handed in work | Managers see submitted, reviewed and missing members for each task |
| Unstable connections interrupt messaging | Messages are saved on the device, queued when offline, and sent after reconnecting |
| Teams that use both Arabic and English | Full interface in both languages, with right-to-left support |

---

## 4. Target Users

A workspace is a space for a team, project or department. The task, submission and scoring flow also suits teaching groups.

| User | What they mainly do |
| --- | --- |
| **Workspace admins** | Create and manage the workspace, its members and their roles |
| **Moderators** | Publish announcements and tasks, and review submissions |
| **Members** | Follow announcements, complete tasks, hand in work, receive feedback |
| **Any signed-in user** | Chat privately or in groups, with or without sharing a workspace |

---

## 5. Core Product Capabilities

With NEXUS, a user can:

- Sign in without a password, using a code sent by email.
- Create a workspace or join one with an 8-character code.
- See deadlines and announcements from all their workspaces in one place.
- Publish, submit, review and score tasks with file attachments.
- Comment on announcements and tasks.
- Chat one-to-one and in groups, with text, photos, videos, files, voice messages and stickers.
- Search conversations, people and message text.
- Keep reading saved chats, and saved Home and workspace lists, while offline.
- Choose the language, light or dark appearance, chat bubble color, media download rules, read receipts and discoverability.

---

## 6. Complete Features Inventory

### 6.1 Authentication & Account

#### Email sign-in with a one-time code

- **What it does:** signs the user in with an email address and a 6-digit code. There is no password.
- **Why it exists:** it removes password handling and confirms the email address belongs to the user.
- **How it is used:** enter the email → receive the code → type or paste it → the app opens.
- **Main capabilities:** inline error messages, code expiry, a limit on wrong attempts, resend with a countdown, and a "How sign-in works" explanation. A new address gets an account automatically.
- **Connects to:** every other feature, because each one needs a signed-in account.

#### Staying signed in and logging out

- **What it does:** keeps the user signed in between visits, renews the session in the background, and signs out on request.
- **Why it exists:** users should not need a new code each time they open the app.
- **How it is used:** automatic on launch. **Log Out** is on the Profile page.
- **Main capabilities:** opens the app even when the network is down if a session exists; returns to sign-in when the session has truly ended; stops notifications for the device on logout.
- **Connects to:** notifications, chat connection and local storage. Saved data is kept separately for each account.

#### Account deactivation and restoration

- **What it does:** closes an account, and lets the owner bring it back.
- **Why it exists:** it gives users control over their account, with protection against mistakes.
- **How it is used:** Edit Profile → Deactivate Account → confirm with an emailed code. To return, choose **Restore my account** on the sign-in page and confirm with a new code.
- **Main capabilities:** both actions require a code.
- **Connects to:** sign-in and profile.

### 6.2 User Profiles

#### Own profile

- **What it does:** shows and edits the user's personal details.
- **Why it exists:** it lets teammates recognize each other.
- **How it is used:** open Profile from the user's own avatar, then Edit profile.
- **Main capabilities:** display name, username, bio (up to 150 characters) and date of birth; a profile photo that can be chosen, cropped, zoomed, replaced or removed, with initials shown when there is none.
- **Connects to:** chats, member lists, comments and search, which show the name and photo.

#### Viewing other people

- **What it does:** shows another person's photo, name, username, and their bio and email where available.
- **Why it exists:** it helps users know who they are talking to.
- **How it is used:** tap a person in a group chat, or open the information page of a direct chat.
- **Main capabilities:** start or reopen a private chat from the same place.
- **Connects to:** chat and workspace members.

### 6.3 Home

#### Home dashboard

- **What it does:** summarizes what needs attention across all workspaces.
- **Why it exists:** users in several workspaces should not have to open each one.
- **How it is used:** it is the first tab. Tap any item to open its task, announcement or workspace. Pull down to refresh.
- **Main capabilities:** the next deadline highlighted; overdue and upcoming deadlines; the user's workspaces; recent announcements; a guided start for users with no workspace. Submitted work is removed from the deadline list, and managers do not see tasks they manage as their own deadlines.
- **Connects to:** workspaces, tasks, announcements and activity notifications.

### 6.4 Teams & Workspaces

#### Creating, joining and finding workspaces

- **What it does:** gives each team, project or department its own space.
- **Why it exists:** it keeps the people, tasks and announcements of one group together.
- **How it is used:** in the Workspaces tab, create a workspace or enter an 8-character join code.
- **Main capabilities:** name, description and cover image; a list with Active, Archived and All filters; search by workspace name, code or manager.
- **Connects to:** Home, members, tasks and announcements.

#### Workspace overview

- **What it does:** opens a workspace on a summary page with sections for its content.
- **Why it exists:** it shows the state of the workspace at a glance.
- **How it is used:** tap a workspace, then move between Overview, Announcements, Tasks and Members.
- **Main capabilities:** cover, description, open tasks, recent announcements, managers and members. Managers also see the invite code, ready to copy.
- **Connects to:** all workspace features.

#### Workspace management

- **What it does:** lets the right people edit, archive, restore, delete or leave a workspace.
- **Why it exists:** workspaces change and eventually end.
- **How it is used:** through the workspace actions menu.
- **Main capabilities:** a confirmation before important actions; the last admin cannot leave without appointing another admin.
- **Connects to:** roles, listed below.

#### Members and roles

- **What it does:** lists members and controls what each one may do.
- **Why it exists:** managers and members have different responsibilities.
- **How it is used:** open Members. Admins can add people by name, username or email, or share the invite code.
- **Main capabilities:** member search, role changes, member removal, and starting a private chat with a member.
- **Connects to:** permissions for tasks, announcements and submissions; direct chat.

| Action | Admin | Moderator | Member |
| --- | :---: | :---: | :---: |
| Read published announcements and tasks, and comment | Yes | Yes | Yes |
| Submit work | No* | No* | Yes |
| Create announcements | Yes | Yes | No |
| Edit or delete an announcement | Yes | Own only | No |
| Pin an announcement | Yes | No | No |
| Create, edit, publish and delete tasks | Yes | Yes | No |
| Review and score submissions | Yes | Yes | No |
| Add or remove members, change roles | Yes | No | No |
| Edit, archive or restore the workspace | Yes | No | No |
| Delete the workspace | Only the owner | No | No |

\* The app presents tasks to managers for review, not for submission.

### 6.5 Announcements

#### Announcements and comments

- **What it does:** publishes updates to everyone in a workspace, with a comment thread on each one.
- **Why it exists:** official updates need a place where chat cannot bury them.
- **How it is used:** managers post from the Announcements section. Members read, open attachments and comment.
- **Main capabilities:** title, content and attached files (up to 50 MB each); editing, deleting and pinning; adding, editing and deleting comments. Managers can also delete other people's comments.
- **Connects to:** Home, activity notifications and the workspace overview.

### 6.6 Tasks & Submissions

#### Task management (managers)

- **What it does:** creates tasks and controls when members see them.
- **Why it exists:** it turns work into clear items with a deadline and a value.
- **How it is used:** create a task, save it as a draft or publish it, then manage it from its menu.
- **Main capabilities:** title, description, deadline, points and attached files (up to 50 MB each); draft, published and closed stages; editing, deleting and filters.
- **Connects to:** submissions, Home deadlines and comments.

#### Task list and submission (members)

- **What it does:** shows a member's tasks and accepts their work.
- **Why it exists:** members need to know what is due and hand it in easily.
- **How it is used:** open Tasks, choose a task, attach files and submit.
- **Main capabilities:** tasks grouped as Overdue, Next 7 days, Later, No due date and Done; several files per submission; updating the files before the deadline; read-only view after the deadline; the score and feedback; a shortcut to message the instructor when a task is locked.
- **Connects to:** Home, review and direct chat.

#### Reviewing submissions (managers)

- **What it does:** shows who has submitted, and records a score and feedback.
- **Why it exists:** it replaces manual tracking.
- **How it is used:** open a task → View submissions → open one → enter a score and optional feedback.
- **Main capabilities:** counts of submitted and reviewed work; separate lists for work to review, reviewed work and members who have not submitted; opening submitted files; reviewing again. The score cannot exceed the task's points, and a task without points cannot be scored.
- **Connects to:** the member's task view.

#### Task comments

- **What it does:** adds a discussion to each task.
- **Why it exists:** questions stay beside the work they concern.
- **How it is used:** open the comments of a task and write.
- **Main capabilities:** add, edit and delete own comments. Managers can delete any comment.
- **Connects to:** tasks and members.

### 6.7 Chat & Communication

Chat is the largest part of the app. It is described in [Section 7](#7-detailed-chat--messaging-features).

### 6.8 Search & Discovery

| Feature | What it searches |
| --- | --- |
| Chat search | Conversation names, people, and message text saved on the device |
| In-conversation search | Messages in one chat, with a counter and previous/next |
| Shared content search | Media, documents, links and stickers in a chat |
| Workspace search | Workspace name, code or manager |
| Member search | Members of a workspace or group |
| People search | Users, by name, username or email |

- **Why it exists:** information is only useful if it can be found again.
- **How it is used:** type in the search field of the relevant screen. A message result opens the chat at that message.
- **Connects to:** chat, workspaces and the discoverability privacy option. People who turn that option off do not appear in people search.

### 6.9 Notifications

#### Chat notifications (Android)

- **What it does:** alerts the user to new messages, including when the app is closed.
- **Why it exists:** messages should reach people who do not have the app open.
- **How it is used:** allow notifications, then tap one to open its conversation.
- **Main capabilities:** messages grouped by conversation; the alert is cleared when the chat is read; tapping an alert opens the right chat.
- **Connects to:** chat, sign-in and unread indicators.

#### Activity page

- **What it does:** lists deadlines that are overdue or due soon, and recent announcements.
- **Why it exists:** it offers one place to catch up on workspace activity.
- **How it is used:** tap the bell on Home. A dot marks announcements not yet seen.
- **Main capabilities:** opens the related task or announcement.
- **Connects to:** Home, tasks and announcements.

### 6.10 Settings & Preferences

| Setting | What it offers |
| --- | --- |
| Language | English, Arabic, or the phone's language |
| Appearance | Light, dark, or same as the phone |
| Chat bubble color | 10 color themes for the user's own messages, saved on the device |
| Media auto-download | Separate choices for Wi-Fi and mobile data: photos, audio, videos, documents |
| Read receipts | Turn sending and viewing read status on or off |
| Discoverability | Choose whether people search can find the user |

- **Why it exists:** it adapts the app to personal preference, data limits and privacy needs.
- **How it is used:** open Profile and choose a setting. Changes apply without restarting.
- **Connects to:** chat, notifications, search and profiles.

### 6.11 Local Storage & Offline Use

#### Offline access

- **What it does:** keeps the app useful without a connection.
- **Why it exists:** mobile connections are not always reliable.
- **How it is used:** automatic. The app shows an offline label with the time the data was saved.
- **Main capabilities:** saved chats and messages; the last loaded Home, workspaces, tasks, announcements and members; queued messages that are sent after reconnecting.
- **Connects to:** chat, Home and workspaces.

---

## 7. Detailed Chat & Messaging Features

### 7.1 Conversation types

| Type | Description |
| --- | --- |
| **Direct chat** | A private conversation between two people. Starting a chat with someone reopens the existing one. |
| **Group chat** | A named conversation with several people, an optional description, and member roles. |

A new chat starts from the Chats tab, from a workspace member, or from a person in a group. The new-chat screen suggests people from the user's workspaces.

### 7.2 Conversation list

Each row shows the avatar, name, last message, time, unread count and, for the user's own last message, its delivery ticks.

| Capability | Details |
| --- | --- |
| **Filters** | All, Unread, Groups |
| **Search** | Conversations, people and message text together |
| **Pin** | Keeps a chat at the top |
| **Mark as read / unread** | By swiping the row or with a long press |
| **Drafts** | An unsent message is kept and shown as "Draft:" |
| **Typing** | "typing…" replaces the last message while someone writes |
| **Streak** | A 🔥 badge for chats with messages on consecutive days |
| **Connection state** | Shows when the app is connecting, waiting for the network, or displaying saved chats |

Pins and manual unread marks are stored on the phone.

### 7.3 Sending messages

| Content | Capabilities |
| --- | --- |
| **Text** | Arabic and English in the correct direction, emoji panel, bold with `*text*`, long messages shortened with "Read more" |
| **Links** | Tappable, with a preview card when the page provides one |
| **Photos** | Camera or gallery, several at once, captions, albums, and a review step before sending |
| **Photo editing** | Crop, rotate, draw and add text |
| **Videos** | Picked from the gallery and played inside the app |
| **Documents** | PDF, Office files and other supported types, up to 1 GB per file |
| **Voice messages** | Hold to record, slide to cancel, lock, pause and continue; an interrupted recording is kept as a draft; playback at 1x, 1.5x and 2x |
| **Stickers** | Included packs, favourites, recent stickers, a sticker creator, and packs made from the user's own images |

Personal stickers and packs are stored on the device.

### 7.4 Message status

| Status | Meaning |
| --- | --- |
| **Pending** | Saved on the device, waiting to be sent |
| **Sent** | Accepted by the server |
| **Delivered** | Reached the recipient's device |
| **Read** | Opened by the recipient, shown with red ticks |
| **Failed** | Not sent; can be retried or deleted |

- **Message info** shows when a message was delivered and read. In groups it lists who has read or received it and how many remain.
- **Read receipts** follow the privacy setting. A user who turns them off does not send them and cannot see others' read status.

### 7.5 Unread indicators

- An unread count on each conversation, and a dot on the Chats tab.
- An "unread messages" divider inside the conversation.
- A jump-to-latest button that counts new messages received while reading older ones.

### 7.6 Working with messages

| Action | Available for |
| --- | --- |
| **Reply** | Any sent message, also by swiping. Tapping the quote jumps to the original. |
| **React** | Any sent message. Six quick emojis, more in a panel, and double tap for ❤️. |
| **Edit** | The user's own sent text messages. Edited messages are labelled. |
| **Copy** | Messages with text |
| **Forward** | Sent messages, to up to 5 chats at once |
| **Delete for me** | Removes the message on this device only |
| **Delete for everyone** | The user's own messages. Group owners and admins can also remove others' messages. |
| **Select several** | Copy, forward or delete together |
| **Make a sticker** | From a photo in the chat |

A long press opens the message menu.

### 7.7 Media, documents and links

- A full-screen viewer for photos and videos, with save, share, forward, delete, "open with" and "edit and send".
- A shared content page for each chat, with Media, Docs, Links and Stickers.
- Downloads follow the auto-download rules. Voice messages always download so they can be played at once.

### 7.8 Group conversations

| Action | Owner | Admin | Member |
| --- | :---: | :---: | :---: |
| Send messages, react and reply | Yes | Yes | Yes |
| Edit the group's name and description | Yes | Yes | No |
| Add members | Yes | Yes | No |
| Remove ordinary members | Yes | Yes | No |
| Remove an admin | Yes | No | No |
| Promote a member to admin | Yes | Yes | No |
| Change an existing admin's role | Yes | No | No |
| Delete the group for everyone | Yes | Yes | No |

Group avatars are generated by the app.

### 7.9 Real-time communication

- New messages, edits, deletions, reactions, delivery and read updates, typing and group changes arrive live.
- The app reconnects by itself, with growing delays between attempts, and then collects what it missed.
- Typing indicators name the people writing in a group and disappear on their own if the signal stops.

### 7.10 Local storage and offline behavior

| Situation | What happens |
| --- | --- |
| Opening a chat | Saved messages appear first, then updates arrive |
| Reading offline | Saved conversations stay readable and searchable |
| Sending offline | Text and attachments are queued and sent after reconnecting |
| Closing the chat or app during an upload | The upload continues, or resumes on the next connection. After 24 hours the item is shown as not sent so the user can decide. |
| Several failed messages | "Retry all" sends them again |

---

## 8. User Experience and Application Navigation

### 8.1 Application map

```text
Launch
├── Not signed in → Sign in → Verification code
│                 └ Restore my account → Verification code
└── Signed in
    ├── Home
    │   ├── Activity (bell)
    │   ├── Profile → Edit profile · Privacy · Auto-download · Language · Appearance
    │   └── Task / Announcement / Workspace
    ├── Workspaces
    │   ├── Create · Join · Search
    │   └── Workspace
    │       ├── Overview
    │       ├── Announcements → Comments
    │       ├── Tasks → Details → Submit or Review · Comments
    │       └── Members
    └── Chats
        ├── New chat / New group
        └── Conversation
            ├── Conversation info → Members · Shared content
            ├── Search · Message info · Forward
            └── Media viewer · Photo editor · Sticker creator
```

### 8.2 Typical journeys

**A member hands in work:** Home → tap the next deadline → attach files → submit → later, open the task to read the score and feedback.

**A manager runs a task:** Workspace → Tasks → New task → publish → View submissions → score and comment.

**A new user starts:** sign in → join with a code, or create a workspace → open Members → message a colleague.

### 8.3 Experience principles

- **Bilingual:** Arabic and English, with the layout mirrored for Arabic.
- **Light and dark** appearance across the app.
- **Larger screens:** the chat list and the conversation appear side by side.
- **Clear feedback:** loading, empty, error and offline states with a retry option.
- **Safety:** confirmation before destructive actions.
- **Accessibility support:** labels for screen readers, and motion that respects the device's reduced-motion setting.

---

## 9. Technical Overview

### 9.1 Architecture at a glance

```text
Flutter app
  │  HTTPS (REST)              │  Secure WebSocket (live chat)
  ▼                            ▼
API gateway                WebSocket gateway
  │  gRPC                      │  gRPC
  ▼                            ▼
Auth · Users · Workspaces · Messaging · Assets · Email · Notifications
  │
  ▼
PostgreSQL · Cassandra · Redis · Kafka · Object storage
```

### 9.2 Frontend

| Area | Technology |
| --- | --- |
| Framework | Flutter and Dart |
| State management | Flutter's built-in state, `ValueNotifier` and shared service classes. No external state library. |
| Navigation | Flutter's Navigator, with a three-tab main layout |
| Local database | SQLite, separate for each account |
| Session storage | The platform's secure storage |
| Preferences | Shared preferences |
| Networking | HTTP client and WebSocket |
| Push | Firebase Cloud Messaging, with local notifications |
| Localization | Flutter's generated localizations (English, Arabic) |

**Main folders:** `screens` (pages), `widgets` (reusable parts and the design system), `services` (server access and app logic), `local_storage` (database), `models` (data), `navigation`, `search`, `l10n` (translations).

### 9.3 Backend

The backend is a set of **Go microservices** behind two entry points.

| Service | Responsibility |
| --- | --- |
| API gateway | REST entry point, access checks and rate limits |
| WebSocket gateway | Live chat connections |
| Auth | One-time codes and sessions |
| Users | Profiles, privacy settings and people search |
| Workspaces | Workspaces, members, announcements, tasks and submissions |
| Messaging | Conversations, messages, receipts and reactions |
| Assets | File storage and access links |
| Email | Delivery of one-time codes |
| Notifications | Device registration and push delivery |

Services communicate with **gRPC** and exchange events through **Kafka**.

### 9.4 How the app and backend work together

- **REST** handles accounts, profiles, workspaces, tasks, announcements and conversation management.
- **WebSocket** handles live messaging, receipts, reactions, typing and catching up after a disconnection.
- **Files** are uploaded to and downloaded from object storage through temporary links issued by the backend.
- **Push** wakes the Android app, which then fetches the message itself from the server.

### 9.5 Authentication approach

1. The user requests a code by email.
2. The backend checks the code. It has a short lifetime and a limited number of attempts.
3. The app receives a short-lived access token and a longer-lived refresh token.
4. The app stores them in secure storage and renews the session automatically.

### 9.6 Automated testing

The Flutter project contains more than 140 automated test files covering sign-in, workspaces, chat, storage, notifications and interface behavior.

---

## 10. Summary: What NEXUS Offers

NEXUS combines **team workspaces** and **messaging** in one bilingual mobile app.

- **For members:** one place to see what is due, hand in work, read feedback and talk to the team.
- **For managers:** tools to organize people, publish updates, assign tasks and follow submissions.
- **For everyone:** a full chat experience with voice, media, stickers, reactions, search and offline support.

### Planned AI assistant tools

Your phone will be required to search personal Gmail or schedule Calendar meetings. In **Profile > Agent permissions**, you'll choose which actions to allow, confirm each time, or turn off. The assistant will be able to work with company chats and workspaces without your phone.
