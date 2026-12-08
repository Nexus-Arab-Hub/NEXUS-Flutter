import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/l10n/app_localizations.dart';
import 'package:nexus/screens/chat_detail_screen.dart';
import 'package:nexus/widgets/conversation_composer.dart';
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
            alreadyInterrupted: false,
          ),
          isTrue,
          reason: '$state',
        );
      }
    });

    test('our own send / cancel, the record state, and repeats are not', () {
      expect(
        isRecordingInterruption(
          RecordState.stop,
          recording: true,
          finishing: true,
          alreadyInterrupted: false,
        ),
        isFalse,
        reason: 'stop() from Send',
      );
      expect(
        isRecordingInterruption(
          RecordState.record,
          recording: true,
          finishing: false,
          alreadyInterrupted: false,
        ),
        isFalse,
      );
      expect(
        isRecordingInterruption(
          RecordState.pause,
          recording: false,
          finishing: false,
          alreadyInterrupted: false,
        ),
        isFalse,
      );
      expect(
        isRecordingInterruption(
          RecordState.stop,
          recording: true,
          finishing: false,
          alreadyInterrupted: true,
        ),
        isFalse,
      );
    });
  });

  Future<void> pumpComposer(
    WidgetTester tester, {
    required bool interrupted,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        home: Scaffold(
          body: ConversationComposer(
            controller: TextEditingController(),
            replyingTo: null,
            pendingOfflineCount: 0,
            isRecording: true,
            recordingDuration: const Duration(seconds: 7),
            recordingInterrupted: interrupted,
            onSendText: () {},
            onCancelReply: () {},
            onRetryAll: () {},
            onCancelVoiceRecording: () async {},
            onSendVoiceRecording: () async {},
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
  }

  testWidgets('an interrupted recording says only the captured part is sent',
      (tester) async {
    await pumpComposer(tester, interrupted: true);
    expect(
      find.text(
        'Recording stopped by your phone. Only the first 00:07 can be sent.',
      ),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('recording-interrupted-icon')),
        findsOneWidget);
    expect(find.text('00:07'), findsOneWidget);
    // Send and discard stay available.
    expect(find.byTooltip('Send voice message'), findsOneWidget);
  });

  testWidgets('a live recording shows no interruption note', (tester) async {
    await pumpComposer(tester, interrupted: false);
    expect(find.byKey(const ValueKey('recording-interrupted-note')),
        findsNothing);
    expect(find.byKey(const ValueKey('recording-interrupted-icon')),
        findsNothing);
  });
}
