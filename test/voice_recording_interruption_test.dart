import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/screens/chat_detail_screen.dart';
import 'package:record/record.dart';

void main() {
  group('isRecordingInterruption', () {
    test('a pause or stop while recording is an interruption', () {
      for (final state in [RecordState.pause, RecordState.stop]) {
        expect(
          isRecordingInterruption(
            state,
            recording: true,
            finishing: false,
          ),
          isTrue,
          reason: '$state',
        );
      }
    });

    test('our own pause / send / cancel and the record state are not', () {
      expect(
        isRecordingInterruption(
          RecordState.stop,
          recording: true,
          finishing: true,
        ),
        isFalse,
        reason: 'stop() from Send',
      );
      expect(
        isRecordingInterruption(
          RecordState.record,
          recording: true,
          finishing: false,
        ),
        isFalse,
      );
      expect(
        isRecordingInterruption(
          RecordState.pause,
          recording: false,
          finishing: false,
        ),
        isFalse,
      );
    });
  });
}
