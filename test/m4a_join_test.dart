import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/models/chat_models.dart';
import 'package:nexus/models/voice_waveform.dart';
import 'package:nexus/utils/m4a_join.dart';

void main() {
  final two = File('test/fixtures/voice_2s.m4a').readAsBytesSync();
  final other = File('test/fixtures/voice_1s_48k.m4a').readAsBytesSync();

  test('two recordings become one with both lengths, again and again', () {
    final four = joinM4a(two, two)!;
    expect(parseM4aDuration(four)!.inMilliseconds, closeTo(4000, 120));
    final six = joinM4a(four, two)!;
    expect(parseM4aDuration(six)!.inMilliseconds, closeTo(6000, 180));
  });

  test('different or damaged files are refused, never thrown', () {
    expect(joinM4a(two, other), isNull);
    expect(joinM4a(two, Uint8List(0)), isNull);
    for (var cut = 0; cut < two.length; cut += 97) {
      expect(joinM4a(two, Uint8List.sublistView(two, 0, cut)), isNull);
    }
  });

  test('the bars of both share the width by length', () {
    const second = Duration(seconds: 1);
    final bars = joinVoiceWaveforms([1.0], second * 3, [.5], second)!;
    expect(bars.where((b) => b == 1), hasLength(18));
    expect(bars.where((b) => b == .5), hasLength(6));
    expect(joinVoiceWaveforms(null, second, null, second), isNull);
  });
}
