import 'dart:async';

import 'package:flutter/foundation.dart';

/// Like `Future.wait(items.map(task))`, but with at most [limit] tasks
/// running at once, so a list of hundreds of items doesn't fire hundreds of
/// requests in the same instant. Results keep the order of [items].
///
/// As with `Future.wait`, every task runs to completion; if any failed, the
/// first error to occur is rethrown afterwards.
Future<List<R>> mapWithConcurrency<T, R>(
  Iterable<T> items,
  Future<R> Function(T item) task, {
  int limit = 4,
}) async {
  final list = items.toList(growable: false);
  if (list.isEmpty) return <R>[];

  final results = List<R?>.filled(list.length, null);
  Object? firstError;
  StackTrace? firstStack;
  var next = 0;

  Future<void> worker() async {
    while (next < list.length) {
      final index = next++;
      try {
        results[index] = await task(list[index]);
      } catch (e, st) {
        if (firstError == null) {
          firstError = e;
          firstStack = st;
        }
      }
    }
  }

  final workers = limit < 1 ? 1 : (limit < list.length ? limit : list.length);
  await Future.wait([for (var i = 0; i < workers; i++) worker()]);

  if (firstError != null) {
    Error.throwWithStackTrace(firstError!, firstStack!);
  }
  return results.cast<R>();
}

/// Runs [VoidCallback]s passed to [schedule] at most once per [delay]:
/// many results arriving together (e.g. member photos) cause one rebuild
/// instead of one rebuild each.
class CoalescedUpdate {
  CoalescedUpdate({this.delay = const Duration(milliseconds: 50)});

  final Duration delay;
  Timer? _timer;
  VoidCallback? _pending;

  void schedule(VoidCallback update) {
    _pending = update;
    _timer ??= Timer(delay, () {
      _timer = null;
      final run = _pending;
      _pending = null;
      run?.call();
    });
  }

  void dispose() {
    _timer?.cancel();
    _timer = null;
    _pending = null;
  }
}
