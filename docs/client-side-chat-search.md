# Client-side chat search

[GitHub implementation issue #23](https://github.com/Nexus-Arab-Hub/NEXUS-Flutter/issues/23)

## Goal

Find a message from the Chats tab or from inside a conversation, then open the timeline at that exact message. The Flutter app searches the signed-in account’s local SQLite history, including while offline. Existing message sync populates that history. Typing, paging through hits, and revealing a cached message require zero search-specific network requests.

## Current behavior

- **Chats** filters conversation names and last-message previews. It also suggests People. On wide windows it opens the selected conversation in a second pane. [Chats screen](../lib/screens/chat_screen.dart)
- **In-chat search** waits 16 ms after a keystroke, then searches the local SQLite history. It starts at the newest matching message, highlights matches, and provides a counter and arrows that stop at the ends. [Conversation screen](../lib/screens/chat_detail_screen.dart) · [Search navigation](../lib/widgets/chat_search_navigation.dart)
- SQLite stores history per account. The reviewed `main` revision uses schema v11. `local_id` identifies a message on the device. Server-sequenced messages also have a `seq_id` scoped to the conversation. **Delete for me** records visibility separately from the message row. [Database](../lib/local_storage/app_database.dart) · [Schema](../lib/local_storage/tables.dart) · [Message DAO](../lib/local_storage/daos/messages_dao.dart)

## User experience

| Surface | Behavior |
| --- | --- |
| Chats | Use the existing search field. For a nonempty query, show matching **Chats**, existing **People** suggestions, and a paginated **Messages** section. Keep the normal list and its All, Unread, and Groups filters on the empty query. For v1, those filters apply to chat rows, and the Messages section searches all chats visible to the account. |
| Message results | Show one row per matching message with conversation name, sender, date, and a snippet around the first match. Highlight using offsets into the original text. Order newest first using the stored timestamp and a stable local ID tie-breaker. Use cached metadata and the app’s existing avatar fallbacks. |
| Open a result | On a phone, open the existing conversation route. In the wide layout, open the result in the conversation pane, including when a new hit belongs to the chat already open. Reveal and highlight the selected message. Back restores the search query and result scroll position on a phone. Wide search stays visible in the list pane. |
| In a conversation | Keep the existing field, message counter, and older/newer controls. Start a new query at the newest matching message. Count matching messages once even if a message contains the query several times. Keep the selected hit stable across refreshes when it still exists. If it disappears, move to the nearest available hit or clear the selection. |

For a nonempty query, show loading, results, a local empty state such as “No matches in downloaded messages,” or an error with Retry. A failed next page keeps the results already shown. Clearing the field returns to the normal list immediately. Maintain NEXUS typography, keyboard behavior, and English and Arabic localization. Verify mixed-direction snippets and accessible labels for result rows and arrows.

The first release searches conversation names and the message’s own text. Existing People lookup remains available. Link preview titles, attachment names, OCR, sender and content-type filters, and server-wide history search are follow-up scope.

## Matching and storage

- Preserve the current trimmed, case-insensitive literal substring behavior. `ount` can find `Mount`, and queries like `B`, `3 pm`, Arabic text, and emoji remain valid. Keep common words. Use the existing Dart matcher for confirmation and highlight offsets. [Text matching](../lib/models/text_match.dart)
- Provide one asynchronous local search interface with an optional conversation scope. Each message hit carries `conversationId`, `localId`, nullable `seqId`, `senderId`, `createdAt`, snippet text, and highlight ranges relative to that snippet. Global search returns an opaque next-page cursor. In-chat search needs a matching-message count and ordered IDs or adjacent hits independent of the timeline’s loaded window.
- Start with a correctness baseline that scans lightweight SQLite projections in bounded batches and uses the Dart matcher. Use keyset pagination, continue scanning candidates until the page fills or history is exhausted, and keep expensive matching off the UI isolate when profiling shows it is needed. Preserve in-chat timeline ordering for the arrows. Wait 16 ms after typing and 200 ms after background changes. Track a request generation across query, scope, account, and pagination changes. Discard stale results on typing, clearing, navigation, or account change.
- Benchmark FTS5 trigram as a candidate index before choosing the optimization. Test the SQLite implementation actually used on supported devices and compare indexed results against the Dart baseline. FTS5 trigram `MATCH` needs at least three Unicode characters. Use the baseline for short queries, unsupported runtimes, and any query for which candidate retrieval cannot guarantee completeness. Bind query parameters and encode literal text for FTS query syntax. [SQLite FTS5 trigram tokenizer](https://sqlite.org/fts5.html#the_trigram_tokenizer)
- If the index ships, backfill existing messages, keep index writes in the same SQLite transaction as message mutations, and allow a rebuild from canonical rows. Verify inserts, edits, server deletes, replacement writes, sync replays, and interrupted upgrades. Join hit candidates back to current visible messages before returning snippets. Test **Delete for me** explicitly because it leaves the original row in SQLite. A Dart mutex would only coordinate its own isolate. The app already has a background SQLite writer. [Database configuration](../lib/local_storage/app_database.dart) · [SQLite external-content maintenance](https://sqlite.org/fts5.html#external_content_tables)
- Restrict hits to the active account’s currently visible conversations. Apply the same deletion rules during result paging and before reveal. Refresh active results from existing local message change signals after sync, edits, or deletes. Clear search state on logout or account switch. Keep queries and snippets out of remote telemetry.

## Measure local search latency

Run `flutter test --no-pub test/message_search_benchmark.dart` with the project Flutter SDK. The benchmark seeds an in-memory database with 10,000 synthetic messages and checks the result count for each query. It reports the median of five runs after one warm-up. The first timing starts when the controller receives input. The second starts after the typing delay. Both stop when the controller publishes results. These timings exclude rendering and device storage.

SQLite filters candidates for ASCII and common emoji queries with literal substring matching. Arabic queries use Dart's existing letter and digit normalization over bounded batches. Queries with Western digits also send Arabic candidates to Dart for confirmation. Global search fetches enough matches for one page. In-chat search collects every matching ID for navigation, so queries that match most messages can take longer.

## Jump to a message

1. Pass the conversation ID, local message ID, optional sequence ID, and query from the result row into the existing conversation-opening flow. A same-chat selection in the wide layout must still deliver a new reveal request.
2. Resolve the target again against visible local history. If it is already in the timeline, use the existing reveal behavior. For an older target, load a bounded window on both sides of its sequence ID. Resolve pending messages by `local_id`, including when an acknowledgement supplies a sequence ID after the result was created.
3. Switch to the anchored window and reveal after layout. Preserve normal paging toward newer and older history. Keep incoming messages and ordinary refreshes from pulling an active search back to the latest message. Use a request generation so the last selected hit wins during rapid taps.
4. If an edit or deletion invalidates a hit before opening, remove it from the results and show “Message no longer available.” If the conversation is no longer visible to the account, discard the pending navigation.

## Implementation order

| Step | Work | Verification |
| --- | --- | --- |
| 1. Local query and matching | Add the scoped DAO query, result model, and cursor. Compare the bounded scan and FTS5 candidate path on an Android device before selecting the production query. | SQLite tests cover literal matching, both scopes, paging ties, account isolation, and hidden or deleted messages. If FTS ships, compare it against the baseline and test upgrades, replacement writes, and rebuild. |
| 2. Anchored timeline | Add target lookup and bounded local window retrieval. Wire a reveal request into the existing detail screen and guard against stale requests. | A hit near the beginning of a large chat opens without materializing the intervening history. Nearby scroll works in both directions. Test a pending hit acknowledged before reveal and a hit deleted before reveal. |
| 3. In-chat flow | Replace the full-history search load with the local query. Drive the counter and arrows from search results. | Search a cached conversation in airplane mode. Verify the newest hit starts selected, repeated text counts once per message, and arrows stop at each end. Type and clear rapidly to check for stale results. |
| 4. Chats tab flow | Add paged message rows to the existing search. Connect phone and two-pane result selection to the shared reveal path. | Search for an older phrase across two conversations, open the exact hit, and return to the same results. In the wide pane, open two distinct hits from the same conversation in succession. Verify Chats and People still work. |
| 5. Device acceptance | Verify localization, offline behavior, and performance using a representative account and a synthetic large history. | Confirm zero search-triggered requests, responsive typing, bounded timeline loads, correct snippets and pagination, and coverage copy in English and Arabic. Record first-page latency after debounce and, if using FTS, index size and backfill time. |

Steps 1 and 2 establish the query and reveal paths. Step 3 verifies them together before step 4 exposes global message results.

## Verification commands

Use the Flutter SDK configured in `android/local.properties`. Run focused tests and analysis serially. Add DAO and widget regression tests with the implementation and include them in the focused run.

```sh
nexus_flutter_sdk=$(sed -n 's/^flutter.sdk=//p' android/local.properties)
"$nexus_flutter_sdk/bin/flutter" test \
  test/chat_search_test.dart test/chat_search_navigation_test.dart \
  test/chat_history_paging_test.dart test/account_scoped_database_test.dart \
  test/delete_for_me_storage_test.dart test/message_editing_test.dart
"$nexus_flutter_sdk/bin/flutter" analyze
```

For device acceptance, use the profile build workflow in `AGENTS.md`. Capture a baseline with a common short query, a selective long query, and a query with no hits. Choose the index after checking actual runtime support, query latency, and storage cost. The local search can only find downloaded history. Sync will expand coverage as messages arrive through the existing paths.
