import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/services/chat_connection_manager.dart';

class FakeConnectivity implements ConnectivitySource {
  FakeConnectivity({this.online = true});

  bool online;
  final StreamController<bool> controller = StreamController<bool>.broadcast();

  void set(bool value) {
    online = value;
    controller.add(value);
  }

  @override
  Future<bool> isOnline() async => online;

  @override
  Stream<bool> get onlineChanges => controller.stream;
}

/// Scripted socket: each connect() either succeeds or throws the next
/// queued error.
class FakeSocket {
  bool connected = false;
  int attempts = 0;
  final List<Object> failures = [];

  Future<void> connect() async {
    attempts++;
    if (failures.isNotEmpty) throw failures.removeAt(0);
    connected = true;
  }
}

void main() {
  late FakeSocket socket;
  late FakeConnectivity network;
  late ChatConnectionManager manager;
  var resumeSyncs = 0;

  ChatConnectionManager build() {
    resumeSyncs = 0;
    return ChatConnectionManager(
      connect: socket.connect,
      isConnected: () => socket.connected,
      onResumedWhileConnected: () async => resumeSyncs++,
      connectivityFactory: () => network,
      random: math.Random(7),
    );
  }

  setUp(() {
    socket = FakeSocket();
    network = FakeConnectivity();
  });

  tearDown(() => manager.dispose());

  testWidgets('start online connects exactly once', (tester) async {
    manager = build();
    await manager.start();
    await manager.start(); // idempotent

    expect(socket.attempts, 1);
    expect(manager.state.value, ChatConnectionState.connected);
  });

  testWidgets('start offline waits, then connects when the network returns',
      (tester) async {
    network.online = false;
    manager = build();
    await manager.start();
    await tester.pump(const Duration(minutes: 2));

    expect(socket.attempts, 0, reason: 'no futile retries while offline');
    expect(manager.state.value, ChatConnectionState.offline);

    network.set(true);
    await tester.pump();
    expect(socket.attempts, 1, reason: 'immediate attempt on network return');
    expect(manager.state.value, ChatConnectionState.connected);
  });

  testWidgets('a dropped socket reconnects after a jittered backoff',
      (tester) async {
    manager = build();
    await manager.start();
    socket.connected = false;

    manager.handleConnectionLost('socket closed');
    expect(manager.state.value, ChatConnectionState.reconnecting);
    expect(socket.attempts, 1, reason: 'not immediate');

    await tester.pump(const Duration(milliseconds: 1000));
    expect(socket.attempts, 2);
    expect(manager.state.value, ChatConnectionState.connected);
  });

  testWidgets('repeated failures back off and never overlap (no storm)',
      (tester) async {
    manager = build();
    socket.failures.addAll(List.filled(6, StateError('server down')));
    await manager.start();
    expect(socket.attempts, 1);

    // Many loss signals at once still leave exactly one pending retry.
    for (var i = 0; i < 5; i++) {
      manager.handleConnectionLost('noise');
    }

    final attemptTimes = <int>[];
    for (var second = 1; second <= 120; second++) {
      await tester.pump(const Duration(seconds: 1));
      if (socket.attempts > attemptTimes.length + 1) attemptTimes.add(second);
    }

    // 1 initial + 6 failures retried + 1 success = 7 attempts in 2 minutes,
    // not hundreds, and gaps grow.
    expect(socket.attempts, 7);
    expect(manager.state.value, ChatConnectionState.connected);
    expect(manager.consecutiveFailures, 0, reason: 'reset on success');
    final gaps = [
      for (var i = 1; i < attemptTimes.length; i++)
        attemptTimes[i] - attemptTimes[i - 1],
    ];
    expect(gaps.last, greaterThanOrEqualTo(gaps.first));
  });

  testWidgets('backoff is capped and jittered', (tester) async {
    manager = build();
    for (var n = 0; n < 12; n++) {
      final delay = manager.delayForAttempt(n);
      final full = math.min(1000 * math.pow(2, n), 30000);
      expect(delay.inMilliseconds, greaterThanOrEqualTo((full / 2).floor()));
      expect(delay.inMilliseconds, lessThanOrEqualTo(full.ceil()));
    }
    expect(manager.delayForAttempt(40).inMilliseconds, lessThanOrEqualTo(30000));
  });

  testWidgets('authentication failure stops retrying', (tester) async {
    manager = build();
    socket.failures.add(ChatAuthRequiredException('session expired'));
    await manager.start();

    expect(manager.state.value, ChatConnectionState.authRequired);
    await tester.pump(const Duration(minutes: 5));
    expect(socket.attempts, 1, reason: 'no retry loop on a dead session');
    expect(manager.hasPendingRetry, isFalse);
  });

  testWidgets('losing the network cancels the pending retry', (tester) async {
    manager = build();
    await manager.start();
    socket.connected = false;
    manager.handleConnectionLost('socket closed');
    expect(manager.hasPendingRetry, isTrue);

    network.set(false);
    await tester.pump();
    expect(manager.hasPendingRetry, isFalse);
    expect(manager.state.value, ChatConnectionState.offline);

    await tester.pump(const Duration(minutes: 1));
    expect(socket.attempts, 1);

    network.set(true);
    await tester.pump();
    expect(socket.attempts, 2);
  });

  testWidgets('background pauses retries; resume reconnects immediately',
      (tester) async {
    manager = build();
    await manager.start();
    socket.connected = false;
    manager.handleConnectionLost('socket closed');

    manager.didChangeAppLifecycleState(AppLifecycleState.paused);
    expect(manager.hasPendingRetry, isFalse);
    await tester.pump(const Duration(minutes: 3));
    expect(socket.attempts, 1, reason: 'no dialing from the background');

    manager.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await tester.pump();
    expect(socket.attempts, 2);
    expect(manager.state.value, ChatConnectionState.connected);
  });

  testWidgets('a still-open socket is caught up after a long background stay',
      (tester) async {
    manager = build();
    await manager.start();

    manager.didChangeAppLifecycleState(AppLifecycleState.paused);
    manager.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await tester.pump();
    expect(resumeSyncs, 0, reason: 'short pause: no extra sync');

    // A real 30s+ background stay (the manager reads the wall clock).
    manager.didChangeAppLifecycleState(AppLifecycleState.paused);
    await tester.runAsync(
      () => Future<void>.delayed(manager.resumeSyncAfter + const Duration(milliseconds: 50)),
    );
    manager.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await tester.pump();
    expect(resumeSyncs, 1);
    expect(socket.attempts, 1, reason: 'no new socket when already connected');
  }, timeout: const Timeout(Duration(seconds: 90)));

  testWidgets('dispose stops all retries', (tester) async {
    manager = build();
    await manager.start();
    socket.connected = false;
    manager.handleConnectionLost('socket closed');

    manager.dispose();
    await tester.pump(const Duration(minutes: 1));
    network.set(false);
    network.set(true);
    await tester.pump();
    expect(socket.attempts, 1);
    expect(manager.state.value, ChatConnectionState.disconnected);
  });
}
