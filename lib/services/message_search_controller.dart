import 'dart:async';
import 'dart:math';

import 'package:flutter/widgets.dart';

import '../local_storage/daos/message_search.dart';
import '../local_storage/daos/messages_dao.dart';
import 'chat_service.dart';
import 'token_storage.dart';

/// One per search field. Revisions invalidate both pending pages and refreshes.
class MessageSearchController extends ChangeNotifier
    with WidgetsBindingObserver {
  MessageSearchController(this.service, {this.chat, this._account}) {
    _session = TokenStorage.accountChanges.listen((id) {
      if (id == null || (_account != null && id != _account)) {
        _account = null;
        change('', reset: true);
      }
    });
    MessagesDao.searchRevision.addListener(refresh);
    WidgetsBinding.instance.addObserver(this);
  }

  late final StreamSubscription<String?> _session;
  final ChatService service;
  final String? chat;
  List<MessageHit> hits = const [];
  String query = '';
  int index = -1;
  bool loading = false, failed = false;
  SearchCursor? _next;
  Timer? _timer;
  int _generation = 0;
  String? _account;
  bool _appending = false;
  Future<void>? _activeScan;

  bool get hasMore => _next != null;
  MessageHit? get selected => index < 0 ? null : hits[index];

  bool accountReset = false;

  void bindAccount(String account) => _account = account;

  void change(String value, {bool reset = false}) {
    accountReset = reset;
    _timer?.cancel();
    _generation++;
    query = value.trim();
    hits = const [];
    index = -1;
    _next = null;
    failed = false;
    loading = query.isNotEmpty;
    notifyListeners();
    if (loading) _schedule(const Duration(milliseconds: 16));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) refresh();
  }

  void refresh() {
    if (query.isEmpty) return;
    _generation++;
    _schedule(const Duration(milliseconds: 200));
  }

  void _schedule(Duration delay) {
    _timer?.cancel();
    _timer = Timer(delay, () => _load(false));
  }

  void more() {
    if (!loading && hasMore) _load(true);
  }

  void retry() => _load(_appending);

  Future<void> _load(bool append) async {
    if (query.isEmpty) return;
    _timer?.cancel();
    final generation = ++_generation;
    bool current() => generation == _generation;
    _appending = append;
    failed = false;
    loading = true;
    notifyListeners();
    // Let an obsolete SQLite batch finish before starting another. Only
    // the newest pending query survives a burst of changes.
    await _activeScan;
    if (!current()) return;
    final done = Completer<void>();
    _activeScan = done.future;
    try {
      final search = await service.localSearch();
      if (!current()) return;
      if (_account != null && _account != search.account) {
        _account = null;
        change('', reset: true);
        return;
      }
      _account = search.account;
      final page = await search.search(
        query,
        conversationId: chat,
        after: append ? _next : null,
        limit: append ? 30 : max(30, hits.length),
        current: current,
      );
      if (!current()) return;
      final id = selected?.localId;
      if (append) {
        final seen = hits.map((hit) => hit.localId).toSet();
        hits = [...hits, ...page.hits.where((hit) => seen.add(hit.localId))];
      } else {
        hits = page.hits;
      }
      _next = page.next;
      if (chat != null) {
        final kept = hits.indexWhere((h) => h.localId == id);
        index = kept >= 0
            ? kept
            : index < 0
            ? hits.length - 1
            : min(index, hits.length - 1);
      }
    } catch (_) {
      if (!current()) return;
      if (!append) {
        hits = const [];
        index = -1;
        _next = null;
      }
      failed = true;
    } finally {
      _activeScan = null;
      done.complete();
    }
    loading = false;
    notifyListeners();
  }

  @override
  void dispose() {
    _generation++;
    _timer?.cancel();
    _session.cancel();
    MessagesDao.searchRevision.removeListener(refresh);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}
