// TEMPORARY measurement harness (not part of the app; delete after use).
// Opens the app shell, swipes Chats <-> Workspaces with synthetic 60 Hz
// touches, and prints Flutter's own FrameTiming statistics.
//
//   flutter run --profile -d <device> -t lib/dev_swipe_perf.dart
import 'dart:async';
import 'dart:convert';
import 'dart:ui';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:sqflite/sqflite.dart' show ConflictAlgorithm;

import 'local_storage/app_database.dart';
import 'screens/main_layout.dart';
import 'services/notification_service.dart';
import 'services/token_storage.dart';

String _jwt(String sub) {
  String part(Map<String, Object> m) =>
      base64Url.encode(utf8.encode(jsonEncode(m))).replaceAll('=', '');
  return '${part({'alg': 'none'})}.${part({'sub': sub, 'exp': 4102444800})}.s';
}

/// A signed-in local session with 30 chats, so the Chats page has real
/// rows (avatars, previews, ticks, unread badges) during the swipes.
Future<void> _seed() async {
  await TokenStorage().saveTokens(
    accessToken: _jwt('perf-me'),
    refreshToken: 'perf',
  );
  final db = await AppDatabase.instance.database;
  final batch = db.batch();
  const statuses = ['SENT', 'DELIVERED', 'READ'];
  for (var c = 0; c < 30; c++) {
    final id = 'perf-c$c';
    final group = c % 4 == 0;
    final at = DateTime.utc(2026, 11, 22, 9).subtract(Duration(minutes: c * 7));
    batch.insert('conversations', {
      'id': id,
      'type': group ? 'GROUP' : 'DIRECT',
      'title': group ? 'Study group $c' : 'Classmate $c',
      'created_at': at.toIso8601String(),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    for (final user in ['perf-me', 'perf-u$c', if (group) 'perf-v$c']) {
      batch.insert('conversation_members', {
        'conversation_id': id,
        'user_id': user,
        'role': 'MEMBER',
        'joined_at': at.toIso8601String(),
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }
    for (var m = 1; m <= 4; m++) {
      final mine = (c + m) % 2 == 0;
      final when = at.add(Duration(seconds: m)).toIso8601String();
      batch.insert('messages', {
        'local_id': '$id-m$m',
        'conversation_id': id,
        'sender_id': mine ? 'perf-me' : 'perf-u$c',
        'seq_id': m,
        'text': 'Message $m about the assignment for week $c',
        'status': mine ? statuses[(c + m) % 3] : 'DELIVERED',
        'created_at': when,
        'updated_at': when,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }
  }
  await batch.commit(noResult: true);
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await NotificationService.instance.init();
  } catch (_) {}
  await _seed();
  runApp(MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      scaffoldBackgroundColor: const Color(0xFFFAF9FC),
      fontFamily: 'Inter',
    ),
    home: const MainLayout(),
  ));
  Timer(const Duration(seconds: 10), () => unawaited(_run()));
}

final List<FrameTiming> _timings = [];
bool _recording = false;
int _pointer = 9000;

Future<void> _swipe(double fromX, double toX, double y) async {
  final pointer = ++_pointer;
  final binding = GestureBinding.instance;
  const steps = 18; // 18 x 16.7 ms = 300 ms, like a quick finger swipe
  var t = Duration(microseconds: DateTime.now().microsecondsSinceEpoch);
  binding.handlePointerEvent(PointerDownEvent(
    pointer: pointer,
    position: Offset(fromX, y),
    timeStamp: t,
  ));
  for (var i = 1; i <= steps; i++) {
    await Future<void>.delayed(const Duration(microseconds: 16667));
    t += const Duration(microseconds: 16667);
    final x = fromX + (toX - fromX) * i / steps;
    binding.handlePointerEvent(PointerMoveEvent(
      pointer: pointer,
      position: Offset(x, y),
      delta: Offset((toX - fromX) / steps, 0),
      timeStamp: t,
    ));
  }
  binding.handlePointerEvent(PointerUpEvent(
    pointer: pointer,
    position: Offset(toX, y),
    timeStamp: t,
  ));
}

double _median(List<double> v) {
  if (v.isEmpty) return 0;
  final s = [...v]..sort();
  return s[s.length ~/ 2];
}

double _p90(List<double> v) {
  if (v.isEmpty) return 0;
  final s = [...v]..sort();
  return s[(s.length * .9).floor().clamp(0, s.length - 1)];
}

Future<void> _run() async {
  final view = PlatformDispatcher.instance.views.first;
  final size = view.physicalSize / view.devicePixelRatio;
  final y = size.height * .45;
  final right = size.width * .85;
  final left = size.width * .15;

  // Home -> Workspaces -> Chats (not measured).
  await _swipe(right, left, y);
  await Future<void>.delayed(const Duration(milliseconds: 900));
  await _swipe(right, left, y);
  await Future<void>.delayed(const Duration(milliseconds: 1500));

  SchedulerBinding.instance.addTimingsCallback((t) {
    if (_recording) _timings.addAll(t);
  });

  for (var round = 1; round <= 3; round++) {
    _timings.clear();
    _recording = true;
    // Six swipes: Chats -> Workspaces -> Chats, three times.
    for (var i = 0; i < 3; i++) {
      await _swipe(left, right, y); // to Workspaces
      await Future<void>.delayed(const Duration(milliseconds: 700));
      await _swipe(right, left, y); // back to Chats
      await Future<void>.delayed(const Duration(milliseconds: 700));
    }
    await Future<void>.delayed(const Duration(milliseconds: 500));
    _recording = false;

    final frames = [..._timings]
      ..sort((a, b) => a
          .timestampInMicroseconds(FramePhase.vsyncStart)
          .compareTo(b.timestampInMicroseconds(FramePhase.vsyncStart)));
    final build = [
      for (final f in frames) f.buildDuration.inMicroseconds / 1000,
    ];
    final raster = [
      for (final f in frames) f.rasterDuration.inMicroseconds / 1000,
    ];
    final total = [
      for (final f in frames) f.totalSpan.inMicroseconds / 1000,
    ];
    final intervals = <double>[];
    for (var i = 1; i < frames.length; i++) {
      final gap = (frames[i].timestampInMicroseconds(FramePhase.rasterFinish) -
              frames[i - 1].timestampInMicroseconds(FramePhase.rasterFinish)) /
          1000;
      // Gaps over 100 ms are idle time between swipes, not stutter.
      if (gap < 100) intervals.add(gap);
    }
    final slow = intervals.where((g) => g >= 33).length;
    final overBudget = build.where((b) => b > 16.7).length;
    // ignore: avoid_print
    print('SWIPE_PERF round=$round frames=${frames.length} '
        'build_ms median=${_median(build).toStringAsFixed(2)} '
        'p90=${_p90(build).toStringAsFixed(2)} '
        'over16ms=$overBudget | '
        'raster_ms median=${_median(raster).toStringAsFixed(2)} '
        'p90=${_p90(raster).toStringAsFixed(2)} | '
        'total_ms median=${_median(total).toStringAsFixed(2)} | '
        'intervals=${intervals.length} '
        'ge33ms=$slow (${intervals.isEmpty ? 0 : (100 * slow / intervals.length).toStringAsFixed(0)}%) '
        'max=${intervals.isEmpty ? 0 : intervals.reduce((a, b) => a > b ? a : b).toStringAsFixed(1)}');
    await Future<void>.delayed(const Duration(seconds: 1));
  }
  // ignore: avoid_print
  print('SWIPE_PERF DONE');
}
