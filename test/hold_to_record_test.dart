import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/l10n/l10n.dart';
import 'package:nexus/widgets/conversation_composer.dart';

class _Harness extends StatefulWidget {
  const _Harness({required this.log, this.recorded = const Duration(seconds: 3)});
  final List<String> log;
  final Duration recorded;
  @override
  State<_Harness> createState() => _HarnessState();
}

class _HarnessState extends State<_Harness> {
  final controller = TextEditingController();
  bool recording = false;

  @override
  Widget build(BuildContext context) {
    return ConversationComposer(
      controller: controller,
      replyingTo: null,
      pendingOfflineCount: 0,
      isRecording: recording,
      recordingDuration: recording ? widget.recorded : Duration.zero,
      onSendText: () {},
      onCancelReply: () {},
      onRetryAll: () {},
      onStartVoiceRecording: () async {
        widget.log.add('start');
        setState(() => recording = true);
      },
      onCancelVoiceRecording: () async {
        widget.log.add('cancel');
        setState(() => recording = false);
      },
      onSendVoiceRecording: () async {
        widget.log.add('send');
        setState(() => recording = false);
      },
    );
  }
}

void main() {
  late List<String> log;
  setUp(() => log = []);

  Future<void> pump(WidgetTester tester, {Duration? recorded}) async {
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: Align(
          alignment: Alignment.bottomCenter,
          child: _Harness(
            log: log,
            recorded: recorded ?? const Duration(seconds: 3),
          ),
        ),
      ),
    ));
  }

  Future<TestGesture> hold(WidgetTester tester) async {
    final mic = tester.getCenter(find.byKey(const ValueKey('composer-mic-hold')));
    final g = await tester.startGesture(mic);
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump();
    return g;
  }

  testWidgets('hold records, release sends', (tester) async {
    await pump(tester);
    final g = await hold(tester);
    expect(log, ['start']);
    expect(find.byKey(const ValueKey('recording-hold')), findsOneWidget);
    expect(find.text('Slide to cancel'), findsOneWidget);
    expect(find.byKey(const ValueKey('hold-lock')), findsOneWidget);
    await g.up();
    await tester.pumpAndSettle();
    expect(log, ['start', 'send']);
  });

  testWidgets('slide up locks: keeps recording with delete and send',
      (tester) async {
    await pump(tester);
    final g = await hold(tester);
    await g.moveBy(const Offset(0, -40));
    await g.moveBy(const Offset(0, -40));
    await tester.pump();
    await g.up();
    await tester.pump(const Duration(milliseconds: 300));
    expect(log, ['start']);
    expect(find.byKey(const ValueKey('recording-controls')), findsOneWidget);
  });

  testWidgets('slide towards the start cancels', (tester) async {
    await pump(tester);
    final g = await hold(tester);
    for (var i = 0; i < 4; i++) {
      await g.moveBy(const Offset(-30, 0));
    }
    await tester.pump();
    expect(log, ['start', 'cancel']);
    await g.up();
    await tester.pumpAndSettle();
    expect(log, ['start', 'cancel']);
  });

  testWidgets('a too-short hold is dropped, with a hint', (tester) async {
    await pump(tester, recorded: const Duration(milliseconds: 300));
    final g = await hold(tester);
    await g.up();
    await tester.pump();
    expect(log, ['start', 'cancel']);
    expect(find.text('Hold to record, release to send'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('a tap still starts the hands-free recording', (tester) async {
    await pump(tester);
    await tester.tap(find.byKey(const ValueKey('composer-mic-hold')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(log, ['start']);
    expect(find.byKey(const ValueKey('recording-controls')), findsOneWidget);
  });
}
