import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/models/chat_models.dart';
import 'package:nexus/screens/main_layout.dart';
import 'package:nexus/widgets/conversation_attachment_preview.dart';
import 'package:nexus/widgets/conversation_message_bubble.dart';
import 'package:nexus/widgets/conversation_composer.dart';
import 'package:nexus/widgets/nexus_ui/nexus_ui.dart';

void main() {
  testWidgets('incoming direct messages omit the sender name and avatar', (
    tester,
  ) async {
    await tester.pumpWidget(_chat(_incoming(text: 'Hello there')));

    expect(find.text('Hello there', findRichText: true), findsOneWidget);
    expect(find.text('Ada Lovelace', findRichText: true), findsNothing);
    expect(find.byType(NexusPersonAvatar), findsNothing);
  });

  testWidgets('a group run shows the name first and the avatar last', (
    tester,
  ) async {
    await tester.pumpWidget(
      _chat(
        _incoming(text: 'First in the run'),
        isGroup: true,
        showSenderAvatar: false,
        groupedWithNext: true,
      ),
    );

    expect(find.text('Ada Lovelace', findRichText: true), findsOneWidget);
    expect(find.byType(NexusPersonAvatar), findsNothing);
    final firstTextLeft = tester
        .getTopLeft(find.text('First in the run', findRichText: true))
        .dx;

    await tester.pumpWidget(
      _chat(
        _incoming(text: 'Next in the run'),
        isGroup: true,
        showSenderHeader: false,
        groupedWithPrevious: true,
      ),
    );

    final nextText = find.text('Next in the run', findRichText: true);
    expect(nextText, findsOneWidget);
    expect(tester.getTopLeft(nextText).dx, firstTextLeft);
    expect(find.text('Ada Lovelace', findRichText: true), findsNothing);
    expect(find.byType(NexusPersonAvatar), findsOneWidget);
  });

  testWidgets('attachment preview cancels and confirms only once', (tester) async {
    final confirmed = <bool>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(builder: (context) => TextButton(
          onPressed: () async {
            confirmed.add(await confirmConversationAttachment(
              context, name: 'notes.pdf', mimeType: 'application/pdf', size: 4096,
            ));
          },
          child: const Text('Attach'),
        )),
      ),
    ));

    await tester.tap(find.text('Attach'));
    await tester.pumpAndSettle();
    expect(find.text('notes.pdf'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(confirmed, [false]);

    await tester.tap(find.text('Attach'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(confirmed, [false, false]);

    await tester.tap(find.text('Attach'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Send'));
    await tester.tap(find.text('Send'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(confirmed, [false, false, true]);
    expect(find.text('Attach'), findsOneWidget);
  });

  testWidgets('recording bars follow microphone levels', (tester) async {
    final controller = TextEditingController();
    final levels = ValueNotifier<List<double>>([]);
    addTearDown(controller.dispose);
    addTearDown(levels.dispose);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: ConversationComposer(
      controller: controller,
      replyingTo: null,
      pendingOfflineCount: 0,
      isRecording: true,
      recordingLevels: levels,
      onSendText: () {},
      onCancelReply: () {},
      onRetryAll: () {},
    ))));
    final waveform = find.byKey(const ValueKey('live-recording-waveform'));
    expect(tester.widget<Row>(waveform).children, isEmpty);
    levels.value = [0, .5, 1];
    await tester.pump();
    final bars = find.descendant(of: waveform, matching: find.byType(Container));
    expect(tester.widgetList<Container>(bars).map((bar) => bar.constraints?.maxHeight),
        [2, 14, 26]);
  });

  testWidgets('unloaded photos do not display the raw image filename', (
    tester,
  ) async {
    const fileName = 'IMG_20261118_123456.jpg';
    await tester.pumpWidget(
      _chat(
        _incoming(
          text: fileName,
          attachment: const ChatAttachment(
            assetId: 'photo-1',
            fileName: fileName,
            mimeType: 'image/jpeg',
            sizeBytes: 128,
          ),
        ),
      ),
    );

    expect(find.text('Loading photo…'), findsOneWidget);
    expect(find.text(fileName, findRichText: true), findsNothing);
  });

  testWidgets('photo fills the bubble to its top edge and contains the timestamp', (tester) async {
    await tester.pumpWidget(_chat(_incoming(
      attachment: const ChatAttachment(
        assetId: 'photo', fileName: 'photo.jpg', mimeType: 'image/jpeg',
        sizeBytes: 128, pixelWidth: 640, pixelHeight: 480,
      ),
    )));
    final clip = find.ancestor(of: find.text('Loading photo…'), matching: find.byType(ClipRRect)).first;
    final outer = find.ancestor(of: clip, matching: find.byWidgetPredicate(
      (widget) => widget is DecoratedBox && widget.decoration is ShapeDecoration &&
          (widget.decoration as ShapeDecoration).shape is ChatBubbleShape,
    )).first;
    final clipWidget = tester.widget<ClipRRect>(clip);
    final shape = (tester.widget<DecoratedBox>(outer).decoration as ShapeDecoration)
        .shape as ChatBubbleShape;
    // As in WhatsApp: no frame on top, the photo's corners are the bubble's.
    expect(clipWidget.borderRadius.resolve(TextDirection.ltr).topLeft,
        shape.radius.topLeft);
    // The tail would be a lone triangle beside the photo.
    expect(shape.tail, isFalse);
    expect(tester.getTopLeft(clip).dy, tester.getTopLeft(outer).dy);
    final date = DateTime.utc(2026, 11, 18, 12).toLocal();
    final label = MaterialLocalizations.of(tester.element(clip)).formatTimeOfDay(
      TimeOfDay.fromDateTime(date),
    );
    expect(find.descendant(of: clip, matching: find.text(label)), findsOneWidget);
  });

  test('photo frames use known dimensions or the legacy aspect ratio', () {
    expect(chatPhotoFrameSize(300, 1200, 800), const Size(300, 200));
    final legacy = chatPhotoFrameSize(220, null, null);
    expect(legacy.width, 220);
    expect(legacy.height, closeTo(145, .001));
    expect(chatPhotoFrameSize(220, 0, 800), legacy);
  });

  test('photo frames bound the height of extreme aspect ratios', () {
    expect(chatPhotoFrameSize(280, 1600, 400), const Size(280, 120));
    expect(chatPhotoFrameSize(420, 400, 1600), const Size(360, 360));
  });

  testWidgets('stickers keep their 150 by 150 footprint when bytes arrive', (
    tester,
  ) async {
    final sticker = _incoming(
      attachment: const ChatAttachment(
        assetId: 'sticker-1',
        fileName: 'sticker_star.png',
        mimeType: 'image/png',
        sizeBytes: 68,
      ),
    );
    final bytes = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+X2ZsAAAAASUVORK5CYII=',
    );
    final frame = find.descendant(
      of: find.byType(ConversationMessageBubble),
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is SizedBox && widget.width == 150 && widget.height == 150,
      ),
    );

    await tester.pumpWidget(_chat(sticker));
    expect(tester.getSize(frame), const Size(150, 150));

    await tester.pumpWidget(_chat(sticker, inlineImageBytes: bytes));
    expect(find.byType(Image), findsOneWidget);
    expect(tester.getSize(frame), const Size(150, 150));
  });

  testWidgets(
    'compact composer keeps actions usable with narrow RTL and an IME',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      tester.view.viewInsets = const FakeViewPadding(bottom: 220);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetViewInsets);
      final controller = TextEditingController();
      addTearDown(controller.dispose);
      final actions = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              return MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: TextScaler.linear(2)),
                child: Directionality(
                  textDirection: TextDirection.rtl,
                  child: Scaffold(
                    body: Align(
                      alignment: Alignment.bottomCenter,
                      child: ConversationComposer(
                        controller: controller,
                        replyingTo: null,
                        pendingOfflineCount: 0,
                        isRecording: false,
                        onSendText: () => actions.add('send'),
                        onCancelReply: () {},
                        onRetryAll: () {},
                        onAttachmentPressed: () => actions.add('attach'),
                        onStickerPressed: () => actions.add('stickers'),
                        onStartVoiceRecording: () async =>
                            actions.add('record'),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      );

      for (final tooltip in [
        'Stickers and emoji',
        'Attach file',
        'Record voice message',
      ]) {
        // The mic has no tooltip (it would steal hold-to-record).
        final target = tooltip == 'Record voice message'
            ? find.byKey(const ValueKey('composer-mic-hold'))
            : find.byTooltip(tooltip);
        expect(tester.getSize(target).shortestSide, greaterThanOrEqualTo(48));
        expect(tester.getBottomRight(target).dy, lessThanOrEqualTo(420));
        await tester.tap(target);
      }
      final field = find.byType(TextField);
      await tester.enterText(field, 'رسالة test');
      await tester.pump();
      expect(find.bySemanticsLabel(RegExp('^Record voice message')), findsNothing);
      await tester.tap(find.byTooltip('Send message'));
      expect(actions, ['stickers', 'attach', 'record', 'send']);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('bottom tab press uses the burgundy ink over the whole tab', (
    tester,
  ) async {
    final taps = <int>[];
    await tester.pumpWidget(_tabBar(page: 0, onTap: taps.add));
    final tab = find.descendant(
      of: _tab('Workspaces'),
      matching: find.byType(InkWell),
    );
    final ink = tester.widget<InkWell>(tab);
    // Docked bar (round 7): the ripple fills the tab, the target users hit.
    expect(ink.customBorder, isNull);
    expect(
      ink.overlayColor?.resolve({WidgetState.pressed}),
      NexusPalette.light.primary.withValues(alpha: .10),
    );
    expect(tester.getSize(_tab('Workspaces')).height,
        greaterThanOrEqualTo(NexusSize.navBar));
    await tester.tap(tab);
    expect(taps, [1]);
  });

  testWidgets('navigation labels and hit areas stay fixed during swipes', (
    tester,
  ) async {
    const labels = ['Home', 'Workspaces', 'Chats'];
    await tester.pumpWidget(_tabBar(page: 0));
    final initial = labels.map((label) => tester.getRect(_tab(label))).toList();
    expect(
      initial.map((rect) => rect.width),
      everyElement(closeTo(initial.first.width, .01)),
    );
    expect(
      initial.map((rect) => rect.height),
      everyElement(greaterThanOrEqualTo(48)),
    );

    final indicator = find.byKey(const ValueKey('shell-tab-indicator'));
    final initialIndicator = tester.getCenter(indicator);
    await tester.pumpWidget(_tabBar(page: .5, selectedIndex: 1));
    expect(
      tester.getCenter(indicator).dx,
      closeTo(initialIndicator.dx + initial.first.width / 2, .01),
    );
    for (var i = 0; i < labels.length; i++) {
      expect(tester.getRect(_tab(labels[i])), initial[i]);
      expect(find.text(labels[i]), findsOneWidget);
    }
    expect(
      tester.widget<Semantics>(_tab('Workspaces')).properties.selected,
      isTrue,
    );
  });

  testWidgets('narrow RTL navigation keeps labels and announces unread chats', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 660);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() => ChatUnreadIndicator.setHasUnread(false));
    final taps = <int>[];
    ChatUnreadIndicator.setHasUnread(true);
    await tester.pumpWidget(
      _tabBar(page: 2, selectedIndex: 2, onTap: taps.add, largeRtl: true),
    );

    expect(tester.takeException(), isNull);
    expect(
      tester.getCenter(_tab('Home')).dx,
      greaterThan(tester.getCenter(_tab('Chats')).dx),
    );
    expect(tester.getSize(_tab('Workspaces')).width, greaterThanOrEqualTo(48));
    final chats = tester.widget<Semantics>(_tab('Chats'));
    expect(chats.properties.selected, isTrue);
    expect(chats.properties.value, 'Unread messages');
    await tester.tap(find.text('Workspaces'));
    expect(taps, [1]);
  });
}

Widget _tabBar({
  required double page,
  int selectedIndex = 0,
  ValueChanged<int>? onTap,
  bool largeRtl = false,
}) {
  return MaterialApp(
    home: Builder(
      builder: (context) {
        final scaffold = Scaffold(
          bottomNavigationBar: ChatTabBar(
            page: page,
            selectedIndex: selectedIndex,
            onTap: onTap ?? (_) {},
          ),
        );
        if (!largeRtl) return scaffold;
        return Directionality(
          textDirection: TextDirection.rtl,
          child: MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(2)),
            child: scaffold,
          ),
        );
      },
    ),
  );
}

Finder _tab(String label) => find.byWidgetPredicate(
  (widget) => widget is Semantics && widget.properties.label == label,
);

ChatMessage _incoming({String? text, ChatAttachment? attachment}) {
  return ChatMessage(
    localId: 'message-1',
    conversationId: 'conversation-1',
    senderId: 'user-1',
    senderName: 'Ada Lovelace',
    isMe: false,
    kind: attachment == null
        ? ChatMessageKind.text
        : ChatMessageKind.attachment,
    text: text,
    attachment: attachment,
    status: ChatMessageStatus.sent,
    createdAt: DateTime.utc(2026, 11, 18, 12),
  );
}

Widget _chat(
  ChatMessage message, {
  bool isGroup = false,
  bool showSenderHeader = true,
  bool showSenderAvatar = true,
  bool groupedWithNext = false,
  bool groupedWithPrevious = false,
  Uint8List? inlineImageBytes,
}) {
  return MaterialApp(
    home: Scaffold(
      body: ConversationMessageBubble(
        message: message,
        isHighlighted: false,
        searchQuery: '',
        onRetry: () {},
        isGroup: isGroup,
        showSenderHeader: showSenderHeader,
        showSenderAvatar: showSenderAvatar,
        groupedWithNext: groupedWithNext,
        groupedWithPrevious: groupedWithPrevious,
        inlineImageBytes: inlineImageBytes,
      ),
    ),
  );
}
