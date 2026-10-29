import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nexus/models/chat_models.dart';
import 'package:nexus/services/chat_service.dart';
import 'package:nexus/services/user_search_ranking.dart';

ChatUserSummary user(String id, String display, String username) =>
    ChatUserSummary(id: id, displayName: display, username: '@$username');

List<String> ids(List<ChatUserSummary> users) => [for (final u in users) u.id];

void main() {
  group('rankUserMatches tiers', () {
    // Deliberately in the backend's alphabetical-by-username order, worst
    // matches first, to prove the order comes from the ranking.
    final substring = user('substring', 'Lisa Ahmed', 'aaron_x'); // "sa" mid-word
    final emailOnly = user('email', 'Omar Khaled', 'bob'); // no visible match
    final wordPrefix = user('word', 'Mona Sami', 'cmona'); // 2nd word starts
    final prefix = user('prefix', 'Sarah Lee', 'dlee'); // name starts
    final exact = user('exact', 'Sa', 'esa'); // whole name equals

    test('exact, prefix, word-prefix, substring, then email-only', () {
      final ranked = rankUserMatches(
        'sa',
        [substring, emailOnly, wordPrefix, prefix, exact],
      );
      expect(ids(ranked), ['exact', 'prefix', 'word', 'substring', 'email']);
    });

    test('an exact username match beats a display-name prefix', () {
      final ranked = rankUserMatches('sara', [
        user('prefix', 'Sarah Connor', 'sconnor'),
        user('exact-username', 'S. Ahmed', 'sara'),
      ]);
      expect(ids(ranked), ['exact-username', 'prefix']);
    });

    test('a username part after _ . - counts as a word prefix', () {
      final ranked = rankUserMatches('ali', [
        user('mid', 'Kalim', 'kalim'),
        user('part', 'Zed', 'zed.ali'),
      ]);
      expect(ids(ranked), ['part', 'mid']);
    });

    test('ignores case, surrounding/repeated whitespace and a leading @', () {
      final target = user('t', 'Sara   Ahmed', 'Sara_A');
      final other = user('o', 'Lisa Sarahson', 'lisa');
      for (final q in ['SARA AHMED', '  sara ahmed  ', 'sara    ahmed']) {
        expect(ids(rankUserMatches(q, [other, target])).first, 't',
            reason: 'query "$q"');
      }
      expect(ids(rankUserMatches('@sara_a', [other, target])).first, 't');
    });

    test('a multi-word query matching later words is a word-prefix match', () {
      final ranked = rankUserMatches('ahmed sa', [
        user('sub', 'Bahmed Sam', 'b'),
        user('words', 'Sara Ahmed Salem', 'c'),
      ]);
      expect(ids(ranked), ['words', 'sub']);
    });

    test('ties keep the backend order', () {
      final ranked = rankUserMatches('sa', [
        user('b1', 'Sam One', 'x'),
        user('b2', 'Sam Two', 'y'),
        user('b3', 'Sam Three', 'z'),
      ]);
      expect(ids(ranked), ['b1', 'b2', 'b3']);
    });

    test('duplicates and empty ids are dropped; nothing else is', () {
      final ranked = rankUserMatches('sa', [
        user('a', 'Sam', 'sam'),
        user('a', 'Sam (dup)', 'sam'),
        const ChatUserSummary(id: '', displayName: 'No id'),
        user('b', 'Nobody Matching', 'zz'),
      ]);
      expect(ids(ranked), ['a', 'b']);
      expect(ranked.first.displayName, 'Sam', reason: 'first occurrence kept');
    });

    test('an empty query keeps the order, deduplicated', () {
      final ranked = rankUserMatches('  ', [
        user('b', 'B', 'b'),
        user('a', 'A', 'a'),
        user('b', 'B again', 'b'),
      ]);
      expect(ids(ranked), ['b', 'a']);
    });
  });

  group('ChatService.searchUsers', () {
    setUp(() {
      FlutterSecureStorage.setMockInitialValues({'access_token': 'token'});
    });

    test('requests 50 candidates and returns them ranked', () async {
      Map<String, dynamic>? sentBody;
      final client = MockClient((request) async {
        sentBody = jsonDecode(request.body) as Map<String, dynamic>;
        // Backend order: alphabetical by username, weakest match first.
        return http.Response(
          jsonEncode({
            'users': [
              {'id': 'u1', 'username': 'aaa', 'display_name': 'Lisa Ahmed'},
              {'id': 'u2', 'username': 'bbb', 'display_name': 'Sara'},
              {'id': 'u1', 'username': 'aaa', 'display_name': 'Lisa Ahmed'},
            ],
          }),
          200,
        );
      });
      final service = ChatService(client: client);

      final result = await service.searchUsers('  sara ');

      expect(sentBody, {'query': 'sara', 'page': 1, 'page_size': 50});
      expect(ids(result), ['u2', 'u1'], reason: 'exact first, deduplicated');
    });
  });
}
