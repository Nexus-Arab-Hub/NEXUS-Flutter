import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/models/chat_models.dart';
import 'package:nexus/screens/media_auto_download_screen.dart';
import 'package:nexus/services/media_auto_download.dart';
import 'package:nexus/widgets/conversation_message_bubble.dart';
import 'package:shared_preferences/shared_preferences.dart';

const mb = 1024 * 1024;

ChatMessage photo({int sizeBytes = mb + mb ~/ 5}) => ChatMessage(
  localId: 'm1',
  clientLabel: 'c1',
  conversationId: 'c1',
  senderId: 'them',
  senderName: 'Them',
  senderUsername: 'them',
  senderAvatar: '',
  isMe: false,
  kind: ChatMessageKind.attachment,
  isDeleted: false,
  text: 'beach.jpg',
  status: ChatMessageStatus.sent,
  seqId: 1,
  createdAt: DateTime(2026, 12, 15, 9),
  attachment: ChatAttachment(
    assetId: 'asset-p',
    fileName: 'beach.jpg',
    mimeType: 'image/jpeg',
    sizeBytes: sizeBytes,
  ),
);

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await MediaAutoDownload.resetForTest();
  });

  group('chatNetworkFrom', () {
    test('Wi-Fi or a cable is Wi-Fi, even with mobile data on too', () {
      expect(chatNetworkFrom([ConnectivityResult.wifi]), ChatNetwork.wifi);
      expect(
        chatNetworkFrom([ConnectivityResult.mobile, ConnectivityResult.wifi]),
        ChatNetwork.wifi,
      );
      expect(chatNetworkFrom([ConnectivityResult.ethernet]), ChatNetwork.wifi);
    });

    test('mobile, VPN alone and other count as mobile', () {
      expect(chatNetworkFrom([ConnectivityResult.mobile]), ChatNetwork.mobile);
      expect(chatNetworkFrom([ConnectivityResult.vpn]), ChatNetwork.mobile);
      expect(chatNetworkFrom([ConnectivityResult.other]), ChatNetwork.mobile);
    });

    test('nothing is none', () {
      expect(chatNetworkFrom([]), ChatNetwork.none);
      expect(chatNetworkFrom([ConnectivityResult.none]), ChatNetwork.none);
    });
  });

  group('AutoDownloadSettings', () {
    const d = AutoDownloadSettings.defaults;

    test('defaults: everything on Wi-Fi, photos only on mobile data', () {
      for (final m in AutoDownloadMedia.values) {
        expect(d.allows(m, ChatNetwork.wifi), isTrue, reason: m.name);
        expect(d.allows(m, ChatNetwork.none), isFalse, reason: m.name);
      }
      expect(d.allows(AutoDownloadMedia.photos, ChatNetwork.mobile), isTrue);
      expect(d.allows(AutoDownloadMedia.videos, ChatNetwork.mobile), isFalse);
      expect(
        d.allows(AutoDownloadMedia.documents, ChatNetwork.mobile),
        isFalse,
      );
    });

    test('toggled changes one network only', () {
      final next = d.toggled(
        ChatNetwork.mobile,
        AutoDownloadMedia.videos,
        true,
      );
      expect(next.allows(AutoDownloadMedia.videos, ChatNetwork.mobile), isTrue);
      expect(next.wifi, d.wifi);

      final off = d.toggled(ChatNetwork.wifi, AutoDownloadMedia.photos, false);
      expect(off.allows(AutoDownloadMedia.photos, ChatNetwork.wifi), isFalse);
      expect(off.mobile, d.mobile);
    });
  });

  test('choices are saved and read back; nothing saved = defaults', () async {
    await MediaAutoDownload.loadForTest();
    expect(MediaAutoDownload.settings.value, AutoDownloadSettings.defaults);

    final chosen = const AutoDownloadSettings(
      wifi: {AutoDownloadMedia.photos},
      mobile: {},
    );
    await MediaAutoDownload.update(chosen);
    await MediaAutoDownload.resetForTest();
    await MediaAutoDownload.loadForTest();
    expect(MediaAutoDownload.settings.value, chosen);
  });

  test('allows follows the current network', () {
    MediaAutoDownload.network.value = ChatNetwork.mobile;
    expect(MediaAutoDownload.allows(AutoDownloadMedia.videos), isFalse);
    MediaAutoDownload.network.value = ChatNetwork.wifi;
    expect(MediaAutoDownload.allows(AutoDownloadMedia.videos), isTrue);
  });

  testWidgets('settings screen: a tap turns videos on for mobile data', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: MediaAutoDownloadScreen()),
    );
    final row = find.byKey(const ValueKey('auto-download-mobile-videos'));
    expect(row, findsOneWidget);
    expect(find.text('When using mobile data'), findsOneWidget);
    expect(find.text('When connected on Wi-Fi'), findsOneWidget);

    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(
      MediaAutoDownload.settings.value.allows(
        AutoDownloadMedia.videos,
        ChatNetwork.mobile,
      ),
      isTrue,
    );
    final prefs = await SharedPreferences.getInstance();
    expect(
      prefs.getStringList('media_auto_download_mobile_v1'),
      ['photos', 'videos'],
    );
  });

  group('photo bubble', () {
    Future<void> pump(WidgetTester tester, {required bool waits}) =>
        tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ConversationMessageBubble(
                message: photo(),
                isHighlighted: false,
                searchQuery: '',
                onRetry: () {},
                inlineImageWaitsForTap: waits,
              ),
            ),
          ),
        );

    testWidgets('waiting for a tap: badge and size', (tester) async {
      await pump(tester, waits: true);
      expect(
        find.byKey(const ValueKey('photo-tap-to-download')),
        findsOneWidget,
      );
      expect(find.text('Tap to download · 1.2 MB'), findsOneWidget);
    });

    testWidgets('otherwise: the usual loading text', (tester) async {
      await pump(tester, waits: false);
      expect(find.byKey(const ValueKey('photo-tap-to-download')), findsNothing);
      expect(find.text('Loading photo…'), findsOneWidget);
    });
  });
}
