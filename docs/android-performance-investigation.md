# Android performance investigation — 8 November 2026

Scope: responsiveness, CPU and memory first; download/install size separately. Preserve appearance, features, freshness and chat correctness. User identified Home and Chats as the apparent-refresh screens. No application code was changed. Existing untracked `scripts/` was left untouched.

## Evidence limits

Reviewed commit `5397f935217130b2933a8db99d02a64b56d639a8`. No repository AGENTS.md, architecture document, glossary or ADR was found. Read README, build/dependency configuration, navigation/state code, storage, chat/Home loading and relevant tests. Applied the five requested skills; the architecture skill was located in the installed plugin cache. One independent review completed before the user requested no future subagents; no further delegation will be used without an explicit request.

Flutter, Dart, adb and Java were not on PATH; targeted SDK/tool searches found no usable Flutter or adb installation. The Android SDK directory contains emulator/system-image resources but no platform-tools. No APK, AAB or size-analysis JSON was available. Thus device connectivity could not be enumerated; this does not prove no phone is physically connected. No toolchain installation, test run, app launch or release build was performed.

The affected device, Android version and installed build mode remain unknown. `pubspec.lock` requires Dart >=3.12.2 <4.0.0 and Flutter >=3.44.0; these are constraints, **not measured installed versions**. `.metadata` records a historical revision, not the current SDK. README's `flutter run` defaults to debug; that is not evidence that the reported app is debug. Android compileSdk is 36; targetSdk comes from Flutter. Release uses debug signing, which does not itself make the build debug.

| Requested measurement | Result here |
|---|---|
| Cold/warm chat opening and navigation latency | Not measured; physical profile run needed |
| Scroll build/raster frame times and missed frames | Not measured |
| Heap, external memory, process PSS and growth | Not measured |
| Actual repeated HTTP/WebSocket requests | Not captured; duplicate call paths established statically |
| Release/download/installed size | Not measured; source assets counted below |

No runtime cause of the user's observed lag is claimed proven. The findings below distinguish definite code behavior from its still-unmeasured effect.

## Confirmed code behavior and likely consequences

### 1. Saved messages wait behind network work

[lib/screens/chat_detail_screen.dart:267](/home/gamal/Project/NEXUS-Flutter/lib/screens/chat_detail_screen.dart:267) awaits privacy settings, user identity, public profile and avatar before loading SQLite messages at line 296. Public profile ([lib/services/workspace_service.dart:918](/home/gamal/Project/NEXUS-Flutter/lib/services/workspace_service.dart:918)) and avatar (`:2439`) independently GET the same user resource; avatar then resolves a download URL and fetches bytes when an asset exists. Those are serial dependencies even when message history is already saved.

Additionally, [lib/services/chat_service.dart:3354](/home/gamal/Project/NEXUS-Flutter/lib/services/chat_service.dart:3354) calls attachment hydration at line 3421 with its default `resolveMissingMetadata: true` (`:876`). Missing attachment metadata can therefore make network requests (`:944`) inside the method called `loadCachedMessages`. Passing false in the screen's subsequent hydration step does not prevent that earlier work.

**Conclusion:** the cached-message first-paint path is not reliably local-only. It can be delayed by profile/avatar and attachment metadata requests. Endpoint timeouts are configuration, not observed latency. Exact delay and frequency need tracing.

Recommended experiment: publish saved text, statuses and locally available metadata first; enrich names/photos/metadata asynchronously with existing fallbacks. Preserve privacy gating, account isolation, deletion filtering and ordering. Explicitly separate local reads from remote enrichment at the existing chat loading seam.

### 2. One Chats transition has multiple refresh owners

[lib/screens/main_layout.dart:204](/home/gamal/Project/NEXUS-Flutter/lib/screens/main_layout.dart:204) refreshes unread state on tap; `:224` repeats it on page change. Both call the full `fetchChats` path (`:150`). First ChatScreen mount adds `_loadChats` (`lib/screens/chat_screen.dart:43,75`). [lib/services/chat_service.dart:1749](/home/gamal/Project/NEXUS-Flutter/lib/services/chat_service.dart:1749) has no in-flight coalescing; it fetches conversations, resolves names, previews and unread counts. Successful conversation fetches use GET `/api/v1/conversations` (`:1656`). Returning from a detail screen also refreshes ([lib/screens/chat_screen.dart:320](/home/gamal/Project/NEXUS-Flutter/lib/screens/chat_screen.dart:320)).

**Static count:** transitioning from another tab to Chats schedules two shell fetches, plus one on first ChatScreen mount. This is a call-path count, not a network capture; failures, auth retries and timing can change actual request totals. Shell startup and conversation-update events add other refresh paths.

Recommended experiment: choose one transition refresh owner; coalesce overlapping equivalent fetches and publish their result to interested consumers. Retain explicit refresh and reconciliation after mutations. A change arriving during a fetch may require one follow-up; do not indiscriminately suppress it or replace freshness with a long TTL.

### 3. History and media work scale with the entire conversation

[lib/local_storage/daos/messages_dao.dart:706](/home/gamal/Project/NEXUS-Flutter/lib/local_storage/daos/messages_dao.dart:706) reads all conversation messages without LIMIT. [lib/services/chat_service.dart:3354](/home/gamal/Project/NEXUS-Flutter/lib/services/chat_service.dart:3354) maps them, looks up sender names, and hydrates attachments serially. The screen hydrates again ([lib/screens/chat_detail_screen.dart:510](/home/gamal/Project/NEXUS-Flutter/lib/screens/chat_detail_screen.dart:510)), sorts/resolves replies and allocates keys for every loaded message (`:360,398`). Its message list is already lazy (`:3161`), but the underlying history is not windowed.

After loading, `_preloadInlineImages` (`:694`) traverses all image messages, reads/downloads bytes and retains them in `_inlineImageBytes`; missing-duration audio also gets scanned/preloaded (`:744`). Each image completion calls screen-level setState. Image preload lacks the explicit in-flight ID guard used for voice preload; overlap is a hypothesis requiring request traces. These are async I/O operations; async does not eliminate the subsequent allocations or Dart processing.

28 px avatars ([lib/widgets/conversation_message_bubble.dart:699](/home/gamal/Project/NEXUS-Flutter/lib/widgets/conversation_message_bubble.dart:699)) and inline images (`:1234`) omit decode-size hints. Actual image dimensions and memory pressure are unknown. Retained encoded bytes and decoded image cache memory must be measured separately.

Recommended experiments: first measure history and asset-size scaling. Then consider a bounded visible history window, batched metadata reads and visible/near-visible media loading with bounded concurrency. Preserve search across history, reply jumps, pending sends, receipts, deletion semantics, offline access and full-resolution viewing. Thumbnail decode dimensions must account for device pixel ratio. Do not simply enlarge caches.

### 4. Scroll processing contains history-wide work

[lib/screens/chat_detail_screen.dart:2522](/home/gamal/Project/NEXUS-Flutter/lib/screens/chat_detail_screen.dart:2522) calls `_firstVisibleDay` while away from the bottom. That method (`:2555`) scans message keys from the beginning until it finds a visible row, so work can grow with the loaded history preceding the viewport. Sticky-day/jump changes rebuild the screen. `_buildMessagesArea` copies all message dates and schedules a streak calculation on each build (`:3145`); [lib/widgets/chat_theme.dart:249](/home/gamal/Project/NEXUS-Flutter/lib/widgets/chat_theme.dart:249) rebuilds a set of dates.

This is confirmed avoidable repeated work; its frame-time contribution is unknown. Profile first. Candidate fix: recompute streak on message/day changes, and derive visible-day information from visible rows rather than searching all history. Keep day rollover and streak semantics. Introduce narrowly scoped notifications only where traces show useful savings.

### 5. Home refresh performs a fan-out, not one request

[lib/services/home_service.dart:63](/home/gamal/Project/NEXUS-Flutter/lib/services/home_service.dart:63) fetches profile then workspaces, then tasks and announcements for each workspace (`:99–142`). Workspaces run concurrently; within each workspace tasks precede announcements. Home also independently fetches workspaces for its strip (`lib/screens/home_screen.dart:88,210`).

**Static service-call model:** for W returned workspaces, the aggregator invokes 2 + 2W fetch methods, plus the independent strip load. W is requested with pageSize 20. These are not wire-request measurements: underlying methods can perform more work. Duplicate workspace work and waiting for the slowest workspace are testable hypotheses for initial Home latency. Share an equivalent in-flight workspace result where parameters match; investigate bounded concurrency or aggregation only after measuring. Preserve all deadlines and current freshness behavior.

## What does “refresh” mean?

| Hypothesis | Evidence and status |
|---|---|
| Chats rows replay their entrance | Strong candidate. `chat_screen.dart:471` wraps rows in RiseIn. A new RiseIn State starts a 700 ms animation (`nexus_glass.dart:255`) from opacity zero (`:297`), with row delay up to 480 ms. Offscreen sliver children can be destroyed/recreated. Keys do not keep disposed State alive. Not reproduced on this device-less environment. |
| Home vertical rows replay because of recycling | Not supported by the primary layout: `home_screen.dart:261` uses SingleChildScrollView + Column. Its vertical sections remain mounted during ordinary scrolling. Do not apply the Chats diagnosis to Home without a trace. |
| Intentional pull-to-refresh | Both Home (`home_screen.dart:258`) and Chats (`chat_screen.dart:396`) implement RefreshIndicator with AlwaysScrollableScrollPhysics. Overscrolling at the top can legitimately refetch; returning to the top without arming refresh should not. Gesture and callback traces are needed. |
| Tab state is discarded | Main tabs are already stored once and kept alive (`main_layout.dart:41,465`). No evidence supports replacing navigation or keeping more screens alive. |
| Refresh on reentry/resume | Home intentionally refreshes after 30 seconds when shown/resumed, with a 400 ms event debounce (`home_screen.dart:45,104,111`). There is no periodic 30-second polling timer. Existing data remains visible during refresh. Chats refreshes on detail return and conversation events. |
| Images download again on every scroll | Not established. Chat detail byte maps belong to the screen and survive row recycling (`chat_detail_screen.dart:81,713,3175`). Decode-cache eviction, new byte identities or missing asset data need separate observation. |
| Lost scroll anchor during async updates | Possible: chat loading scrolls to bottom after cache and sync (`chat_detail_screen.dart:314,347`). No scroll-refetch listener was found in its `_onScroll`. Test opening, scrolling before sync completes, and error-triggered reloads. |

For animation replay, track first presentation by conversation ID at screen lifetime only if regression testing confirms the problem. Preserve the first entrance, theme and motion preferences; do not retain every row's State.

## Other hypotheses, not established bottlenecks

- Full chat synchronization uses a shared serialized queue (`chat_service.dart:3450`), while background catch-up walks cached conversations (`:2318`). A foreground chat can wait behind background work. Serialization protects an uncorrelated protocol; do not parallelize it. Measure queue wait and consider foreground priority between safe sync units. `lastSeqId: 0` is resolved to the stored cursor (`:3509`), **not necessarily a full network-history download**.
- Glass surfaces blur/saturate their backdrop (`nexus_glass.dart:103`) and background blobs animate continuously (`nexus_backdrop.dart:94,119`). No raster trace proves they are responsible. Profile paint/raster time and hidden-tab activity; preserve the visible effects. Only gate invisible animation or adjust equivalent rendering after visual verification.
- JSON decoding, list transformations and audio parsing execute in the normal Dart execution path. No CPU trace proves they need an isolate. Offload only a measured expensive pure computation, accounting for transfer/startup cost.
- No memory leak is proven. Detail dispose cancels subscriptions/timers and releases audio/controllers (`chat_detail_screen.dart:214`). Async completion after exit and shared-session lifetimes still need repeated-route heap tests.

## Prioritized improvement plan

All impact estimates are qualitative. Confidence describes the code evidence, not an unmeasured speedup. S = roughly a focused day, M = several days, L = multi-day design/integration work after baselines.

| Priority | Action after baseline | Expected impact | Confidence | Effort | Risk |
|---|---|---|---|---|---|
| P0 | Capture physical-device baseline and classify Home/Chats refresh | Enables correct decisions | Required evidence missing | M | Low |
| P1 | Make saved-chat first paint local-only; defer enrichment | High for cached chat opens on slow networks | High code evidence | M | Medium: privacy, ordering, races |
| P1 | Remove duplicate transition refresh; coalesce equivalent requests | Medium responsiveness/network/CPU benefit | High code evidence | S–M | Low–medium: freshness |
| P1 | Stop recycled Chats rows replaying entrance, if reproduced | High perceived improvement for that symptom | Medium–high | S | Low: preserve initial animation |
| P2 | Move history-derived work out of scroll/build paths | Medium, potentially high for long chats | High repeated-work evidence | S–M | Medium: dates and visible-row tracking |
| P2 | Bound media loading and thumbnail decode size | Potentially high memory/I/O benefit for media chats | High pattern, unknown magnitude | M | Medium: quality/offline behavior |
| P2 | Window local history and batch hydration | Potentially high for large histories | High scaling evidence | L | High: search, replies, receipts |
| P2 | Coalesce equivalent Home workspace work; measure fan-out | Medium for initial Home load | High call-path evidence | M | Medium: freshness and partial failures |
| P3 | Prioritize foreground sync without concurrent protocol requests | High only when queue wait dominates | Medium | M–L | High: sync correctness |
| P3 | Optimize invisible animation/raster or isolate CPU work | Unknown pending traces | Low runtime confidence | M | Medium visual/complexity risk |

Architecture should serve these specific fixes: deepen the existing chat-loading module around local snapshot plus enrichment, and give refresh coordination one owner. That improves locality and test leverage at an existing seam. Use production and deterministic test adapters to exercise lifecycle behavior through the same interface. Do not introduce a new state-management framework, wholesale split ChatService, replace dependencies, or rewrite navigation. The shared socket, serialized sync, lazy message widget list, scoped storage and Home refresh policy are useful existing foundations.

## Download/install size — separate workstream

Measured source-file bytes using Python stat (not APK contributions):

| Item | Bytes |
|---|---:|
| assets/images/screen.png | 698,761 |
| assets/images/logo.jpeg | 34,511 |
| Total declared asset directory, 2 files | 733,272 |
| Android main res tree, 41 files | 1,560,336 |

`screen.png` is approximately 95.3% of declared source-asset bytes; no literal reference was found in lib. Verify dynamic use and the release manifest before excluding it. This is a possible ~0.67 MiB raw-asset saving, not a measured compressed-download saving. Several density/night splash images repeat identical sizes, but packaging and density selection mean their source sum is not installed size.

No custom font assets are declared; the theme names Inter without a font declaration. Do not add/change fonts as a performance fix: that could alter the current appearance. Inspect actual release Material/Cupertino icon/font contributions and tree shaking. grpc/protobuf/fixnum have no direct package imports found in lib; unused Dart code may already be tree-shaken, so removing a dependency is not evidence of a meaningful release saving. Audio, picker, database and other plugin/native contributions cannot be ranked from pubspec alone.

On a provisioned build machine, with the existing locked dependencies and recorded Flutter version:

```bash
flutter --version
flutter doctor -v
flutter pub get
flutter build apk --release --analyze-size --target-platform=android-arm64
flutter build appbundle --release
```

Inspect the generated analysis JSON in DevTools and the APK/AAB in APK Analyzer. Rank compressed and uncompressed assets, fonts, DEX, resources and each native library by ABI; compare one change at a time. An arm64 analysis APK is for attribution, not the Play download estimate. Use bundletool with a physical device spec:

```bash
java -jar bundletool.jar get-device-spec --output=/tmp/nexus-device.json
java -jar bundletool.jar build-apks --bundle=build/app/outputs/bundle/release/app-release.aab --output=/tmp/nexus-release.apks --device-spec=/tmp/nexus-device.json
java -jar bundletool.jar get-size total --apks=/tmp/nexus-release.apks --device-spec=/tmp/nexus-device.json
```

Use fresh output names if these files exist. Record tool versions/signing configuration. This estimates compressed delivery; do not upload or publish to obtain it. Measure installed app bytes and app data/cache separately in Android Settings before first use and after the same chat/media workload. Play Console figures, if already available, provide another distribution-specific reference. Runtime heap/external/PSS is a third metric; shrinking an unused asset need not improve scrolling.

## Reproducible before/after verification

1. Use at least one representative physical Android phone, then validate on a lower-memory/slower phone and another refresh-rate/API configuration. General recommendations should survive this matrix; one fast device is insufficient. Record model, OS/API, RAM, display refresh rate, battery/thermal state, renderer, SDK versions, commit, network and backend dataset. Keep the UI/theme and accessibility settings fixed.
2. Run `adb devices -l`, `flutter devices`, then `flutter run --profile -d <serial>`. Capture `adb -s <serial> shell getprop ro.product.model`, `getprop ro.build.version.release` and `getprop ro.build.version.sdk`. Confirm build mode in run output. Debug can support functional tests but cannot establish release performance. Repeat user-visible checks in release.
3. Define cold-process runs as force-stop/relaunch with disk data retained. Treat a fresh test account/empty fixture database separately as cold-data; do not clear the user's live app. Warm runs reopen the same chat in the same process. Keep network, conversation size and cache state matched before/after.
4. Capture at least 10 cold-process and 30 warm repetitions per primary flow; report sample count, median, p95, range and variability. Increase samples if results are noisy; do not claim a gain within noise. Include small/large text histories, media-heavy histories, direct/group chats and offline/reconnection cases.
5. Measure tap→route first frame, tap→first usable cached message, tap→fresh reconciled content separately. Instrument trace spans around profile, SQLite, hydration, sync queue wait, sync pages and first rendered message. Navigation's configured 300 ms page animation is intentional duration, not measured processing latency.
6. For Home and Chats, scroll down one viewport and back without top overscroll; separately leave rows far beyond the cache extent and return. Repeat while a request is delayed, after 30 seconds, on resume, after tab switches, and after deliberate pull-to-refresh. Record screen/row mount/dispose, scroll anchor, refresh reason, HTTP counts and RiseIn progress alongside a screen recording.
7. Capture Flutter frame timings: UI and raster p50/p95/p99, worst frames and fraction over device frame budget (16.67 ms at 60 Hz, 8.33 ms at 120 Hz). Track input response and missed frames separately from intended animation duration. Run normal traces first; enable detailed widget-build/layout/paint tracing only for diagnosis, then disable it for comparison.
8. Record DevTools CPU, allocation and heap snapshots at idle, after opening media chat, after 20 open/back cycles and after quiescence/GC. Compare retained objects and retaining paths, not just peak heap. Also capture `adb -s <serial> shell dumpsys meminfo com.example.untitled` for total process/native context. Measure Dart external/image memory and byte-map totals; distinguish a stable bounded cache from monotonic retained growth.
9. Count HTTP requests by endpoint/reason and WebSocket sync frames by conversation/cursor. Record payload sizes/times without tokens or message bodies. A persistent socket is not a new request per frame. Confirm duplicate paths with successful requests and auth-retry cases separately.
10. Land one experiment at a time. Keep only improvements exceeding baseline variability, with no visual or correctness regression. Save before/after traces, fixture sizes, size reports and a kept/reverted ledger. Do not set invented absolute latency targets before the baseline; frame budget follows actual device refresh rate.

Regression tests to add when implementing:

- Home ordinary scroll down/back: no fetch, same data and anchor. Deliberate pull invokes refresh; fresh tab reentry does not; stale reentry/resume does. Preserve existing event coalescing, follow-up fetch and stale-response protection.
- Chats row eviction/recreation: no new data request and no repeated entrance for an already-presented ID; new rows still animate. Search/filter changes and reorder retain identity and appropriate position.
- Chats transition: one chosen reconciliation path, including cold first mount. Concurrent equivalent callers share work; mutation during fetch produces at most the required follow-up and cannot lose fresh data.
- Seed SQLite, delay all profile/avatar/metadata network responses: cached messages become visible before those responses. Verify deleted-for-me messages stay hidden and quotes remain intact.
- Delay sync while user scrolls up: completion, receipt updates and new offscreen messages do not steal the reading anchor. Explicit jump-to-latest still works.
- If paging: far-history search/reply jumps, prepended-page anchor, outbox retry, deduplication, receipts, deletion rollback and account switch remain correct.
- Image scrolling/reopen: count downloads/decodes, verify single in-flight work per asset if introduced, bounded retained bytes and full-resolution viewing. Golden/screenshot checks cover light/dark modes, device pixel ratios and reduced motion.
- After repeated navigation/logout: one session socket, expected listeners only, no late publication into disposed screens/accounts.

Existing tests inspected include `test/home_refresh_test.dart`, `test/chat_search_navigation_test.dart`, plus reconnect/connection-recovery, message-contract and voice-test coverage. Home tests already specify stale-only reentry, event coalescing and keeping old content during refresh; search tests cover lazily built far-away rows. They do not establish Android performance or the reported scroll replay. Run focused tests followed by `flutter test` and `flutter analyze` on a provisioned machine. No tests were run here.

## Official guidance and applicability

- [Flutter profiling](https://docs.flutter.dev/perf/ui-performance): physical-device profile mode and separate UI/raster diagnosis; applies to every proposed speed claim.
- [Flutter ListView lifecycle](https://api.flutter.dev/flutter/widgets/ListView-class.html): explicit child construction versus builders and offscreen child destruction; supports the Chats animation-recreation hypothesis, not a Home refetch conclusion.
- [Performance best practices](https://docs.flutter.dev/perf/best-practices): control build cost and investigate expensive rendering; relevant to whole-history work and glass effects. No visual effect should be removed merely because it appears on a checklist.
- [Image.memory](https://api.flutter.dev/flutter/widgets/Image/Image.memory.html): cacheWidth/cacheHeight control decode dimensions independently of layout size; relevant to thumbnails, with visual-quality checks.
- [DevTools memory](https://docs.flutter.dev/tools/devtools/memory) and [Android dumpsys](https://developer.android.com/tools/dumpsys): inspect retained Dart allocations and process memory separately.
- [DevTools network](https://docs.flutter.dev/tools/devtools/network): inspect Dart HTTP/HTTPS/WebSocket traffic; needed to distinguish actual refetch from animation or image decoding.
- [Dart isolates](https://dart.dev/language/isolates): a candidate for sufficiently expensive computation, not a substitute for measuring or fixing redundant I/O.
- [Flutter app size](https://docs.flutter.dev/perf/app-size), [DevTools size analysis](https://docs.flutter.dev/tools/devtools/app-size), and [Android bundletool](https://developer.android.com/tools/bundletool): analyze release contents and device-specific delivery, separating download size from runtime memory.

Sources consulted during this investigation. Recommendations are code-grounded inferences; no cited guidance supplies missing NEXUS benchmarks.
