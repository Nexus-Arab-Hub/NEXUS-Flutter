import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nexus/models/chat_models.dart';
import 'package:nexus/services/link_preview_service.dart';
import 'package:nexus/widgets/conversation_message_bubble.dart';

const page = '''
<html><head>
<title>Fallback title</title>
<meta property="og:title" content="Nexus &amp; friends">
<meta property="og:description" content='A short &quot;summary&quot;'>
<meta property="og:image" content="/img/cover.png">
<meta property="og:site_name" content="Nexus Blog">
</head><body>hello</body></html>
''';

ChatMessage text(String t) => ChatMessage(
      localId: 'm1',
      clientLabel: 'c1',
      conversationId: 'c1',
      senderId: 'me',
      senderName: 'Me',
      senderUsername: 'me',
      senderAvatar: '',
      isMe: true,
      kind: ChatMessageKind.text,
      isDeleted: false,
      text: t,
      status: ChatMessageStatus.sent,
      seqId: 2,
      createdAt: DateTime(2026, 12, 8, 21, 19),
    );

void main() {
  test('reads Open Graph tags, resolving the image against the page', () {
    final p = parseLinkPreview(page, 'https://example.com/post/1')!;
    expect(p.title, 'Nexus & friends');
    expect(p.description, 'A short "summary"');
    expect(p.imageUrl, 'https://example.com/img/cover.png');
    expect(p.siteName, 'Nexus Blog');
  });

  test('falls back to <title>; no title, no card', () {
    expect(
      parseLinkPreview('<title> Just  a page </title>', 'https://a.com')!.title,
      'Just a page',
    );
    expect(parseLinkPreview('<p>nothing</p>', 'https://a.com'), isNull);
  });

  test('never fetches this phone or the local network', () {
    for (final u in [
      'http://localhost:8080',
      'http://127.0.0.1/x',
      'http://192.168.1.5',
      'http://10.0.0.2',
      'http://172.20.1.1',
      'http://printer.local',
      'ftp://example.com',
      'file:///etc/passwd',
    ]) {
      expect(isFetchableUri(Uri.parse(u)), isFalse, reason: u);
    }
    expect(isFetchableUri(Uri.parse('https://example.com/a')), isTrue);
  });

  test('only HTML is read, and a page is fetched once', () async {
    var calls = 0;
    final service = LinkPreviewService(client: MockClient((req) async {
      calls++;
      if (req.url.path == '/file.pdf') {
        return http.Response('x', 200, headers: {'content-type': 'application/pdf'});
      }
      return http.Response(page, 200,
          headers: {'content-type': 'text/html; charset=utf-8'});
    }));
    expect(await service.preview('https://example.com/file.pdf'), isNull);
    final a = await service.preview('https://example.com/post');
    final b = await service.preview('https://example.com/post');
    expect(a!.title, 'Nexus & friends');
    expect(identical(a, b), isTrue);
    expect(calls, 2);
  });

  testWidgets('a message with a link shows the card above the text',
      (tester) async {
    LinkPreviewService.instance = LinkPreviewService(
      client: MockClient((_) async => http.Response(
            page.replaceAll('/img/cover.png', ''),
            200,
            headers: {'content-type': 'text/html'},
          )),
    );
    addTearDown(() => LinkPreviewService.instance =
        LinkPreviewService(enabled: false));
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ConversationMessageBubble(
          message: text('look at this https://example.com/post ok'),
          isHighlighted: false,
          searchQuery: '',
          onRetry: () {},
          onDeleteUnsent: () {},
        ),
      ),
    ));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    expect(find.byKey(const ValueKey('link-preview-card')), findsOneWidget);
    expect(find.text('Nexus & friends'), findsOneWidget);
    expect(find.text('Nexus Blog'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('no link, no card', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ConversationMessageBubble(
          message: text('just words'),
          isHighlighted: false,
          searchQuery: '',
          onRetry: () {},
          onDeleteUnsent: () {},
        ),
      ),
    ));
    expect(find.byKey(const ValueKey('link-preview-card')), findsNothing);
  });
}
