# Issue 23 implementation checklist

- [x] Search the active SQLite database with stable keyset pages. Cover literal snippets, ties, sparse pages, cross-chat scope, pending sends and account isolation.
- [x] Resolve targets again and load bounded adjacent rows. Test both directions, hidden gaps, pending acknowledgement, edits, deletion and unavailable conversations.
- [x] Verify the schema upgrade, storage regressions and history paging.
- [x] Replace eager in-chat loading. Check counts, refresh, navigation boundaries and rapid clearing.
- [x] Connect Chats, cached People, pagination retry, phone Back and repeated wide-pane selections.
- [x] Run the 13 focused test files, including English navigation and Arabic matching. All 120 tests passed.
- [ ] Complete device acceptance with a signed-in account. Check mixed-direction rendering, screen reader labels, airplane mode, read receipts and frame timing on a large history.
- [ ] Compare Android SQLite trigram support and costs against the Dart scan before considering an FTS migration.

## Verification record

- [x] Flutter analysis of lib and test passed. The repository-wide pass also reported five pre-existing visible-for-testing warnings in test_ux.
- [x] The ARM64 profile build succeeded with the preview flag. The APK label, package and signing certificate were checked before installation.
- [x] Installed and launched Nexus Search on the connected Android device. Both packages remained installed, the original package update time was unchanged and no fatal startup or unhandled Flutter exception was detected in the preview process.
