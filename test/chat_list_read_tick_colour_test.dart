import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/models/chat_models.dart';
import 'package:nexus/widgets/message_status_tick.dart';
import 'package:nexus/widgets/nexus_ui/nexus_ui.dart';

void main() {
  Future<Icon> tick(WidgetTester tester, NexusPalette p,
      ChatMessageStatus status) async {
    await tester.pumpWidget(MaterialApp(
      home: NexusScope(
        palette: p,
        child: ChatListMessageTick(
          status: status,
          isGroup: true,
          readReceiptsEnabled: true,
        ),
      ),
    ));
    return tester.widget<Icon>(find.byKey(const ValueKey('chat-list-tick')));
  }

  testWidgets('read ticks on the Chat List are the app red, not blue', (
    tester,
  ) async {
    final light = await tick(tester, NexusPalette.light, ChatMessageStatus.read);
    expect(light.color, NexusPalette.light.primary);
    final dark = await tick(tester, NexusPalette.night, ChatMessageStatus.read);
    expect(dark.color, NexusPalette.night.accent);
    expect(light.color, isNot(kChatListReadTickColor));
  });

  testWidgets('delivered ticks stay grey', (tester) async {
    final icon =
        await tick(tester, NexusPalette.light, ChatMessageStatus.delivered);
    expect(icon.color, NexusPalette.light.ink3);
  });
}
