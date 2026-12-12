# On-device message search

[Issue 23](https://github.com/Nexus-Arab-Hub/NEXUS-Flutter/issues/23) · [UX and acceptance scenarios](../docs/client-side-chat-search.md) · [Work checklist](todo.md)

## Storage and correctness

Use the signed-in account's existing SQLite handle and current conversation list. Recheck the account after awaits. Exclude orphan conversations, terminal deletes and local hides before matching. Use displayed text and genuine captions only. Match with findSearchMatches and rebase original UTF-16 ranges after cropping the first hit. Cover short and literal punctuation queries, mixed scripts, grapheme boundaries, case expansion, empty content and repeated hits.

Scan lightweight projections in bounded keyset batches. Global pages sort by stored time then local ID descending. Scan through sparse matches and use one extra hit to distinguish exhaustion. Scoped navigation stores lightweight identities in timeline order with pending sends last. Cancel stale work on query, session, scope or navigation changes. Refresh on committed changes, return and resume. Keep queries out of logs.

## Reveal and interaction

Resolve by conversation and local ID again before revealing. A pending send can now have a sequence. Reject disappeared or changed matches and discard inaccessible chats. Load adjacent local rows on either side, with independent older and newer bounds. Protect the window from initial loads, background sync, incoming messages and stale scroll callbacks. Preserve read position and avoid acknowledging unseen newer history. Keep normal reply jumps and explicit return to latest usable.

Replace eager in-chat history loading first. Count messages once, select newest, preserve selection by ID and clamp after deletion. Then attach global pages to Chats, independent of filters. Keep People local while typing. Retain query and scroll on Back, deliver repeated selections to an existing pane, and preserve loaded pages on retry. Localize errors, coverage and accessibility labels.

## Release checks

Use the configured SDK serially. Compare results with an exhaustive fixture, run widget and storage regressions and analyze. On Android profile compare short, selective and absent queries after debounce on large data, measure frame times and memory, and trace requests offline and online. Compare an experimental FTS5 trigram candidate with the scan for parity, latency, backfill cost and disk usage before adopting any index. Keep the scan for short or unsupported queries. An index would require transactional maintenance across writers, upgrade interruption, replay, replace and rebuild tests. No speculative FTS migration.

## Implementation notes

Schema v12 adds ordinary SQLite indexes on the global and conversation-scoped paging keys. Their creation is idempotent. Each batch projects up to 192 rows. The Chats view initially requests 30 hits and keeps them during pagination failure. The initial timeline window contains the target and up to 25 neighbors in each direction. Search uses cached People suggestions. A cold directory can therefore show fewer suggestions until populated elsewhere.

A development-machine SQLite 3.46.1 experiment on 50,000 synthetic rows showed that trigram retrieval missed single-letter and single-emoji queries. Backfill took about 112 ms and added 3.71 MB. For a common substring, the indexed candidate join took about 23 ms against less than 1 ms for a scan that stopped after 30 results. For a selective phrase the timings were 0.23 ms and 25 ms respectively. These are SQL-only host measurements. The Flutter matcher, platform channels and the phone's SQLite runtime still need device profiling.

## Android preview

The installed app and local builds use different signing certificates. With NEXUS_SEARCH_PREVIEW=true the profile build uses com.example.untitled.search and the label Nexus Search. The original package, its data and its Firebase registration stay separate. Sign in to the preview and let normal sync download messages before offline testing. The default build still uses the original package and Firebase configuration.

1. Search a phrase present in older messages in two chats. Change the Unread and Groups chips and check that only the Chats section changes.
2. Open an old result, scroll both directions, then return. Check the query and result position. Try two different results from the same chat in a wide window.
3. In a conversation, type a single Arabic letter, an emoji, punctuation and a repeated phrase. Check the counter, both ends, rapid clear and a deleted match.
4. Repeat offline after sync. Check a pending send, reconnect and verify its identity after acknowledgement. Check that a hidden message stays hidden and a different account has no previous results.
