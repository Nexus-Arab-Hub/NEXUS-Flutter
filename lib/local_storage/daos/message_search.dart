import 'package:flutter/widgets.dart';
import 'package:sqflite/sqflite.dart';

import '../../models/chat_models.dart';
import '../../models/message_format.dart';
import '../../models/text_match.dart';
import '../app_database.dart';
import '../models/message_row.dart';
import 'messages_dao.dart';

typedef SearchRange = ({int start, int end});
typedef SearchPage = ({List<MessageHit> hits, SearchCursor? next});
typedef SearchTarget = ({MessageHit hit, String query});
typedef SearchWindow = ({List<MessageRow> rows, bool older, bool newer});

class SearchCursor {
  final String _account, _query, _time, _id;
  const SearchCursor._(this._account, this._query, this._time, this._id);
}

class MessageHit {
  final String account, conversationId, localId, senderId, createdAt, snippet;
  final int? seqId;
  final List<SearchRange> ranges;
  const MessageHit._(
    this.account,
    this.conversationId,
    this.localId,
    this.senderId,
    this.createdAt,
    this.seqId,
    this.snippet,
    this.ranges,
  );

  static int timelineOrder(MessageHit a, MessageHit b) {
    final x = a.seqId, y = b.seqId;
    if (x != null && y != null) return x.compareTo(y);
    if (x != null) return -1;
    if (y != null) return 1;
    final order = DateTime.parse(
      a.createdAt,
    ).compareTo(DateTime.parse(b.createdAt));
    return order != 0 ? order : a.localId.compareTo(b.localId);
  }
}

/// Keep grapheme boundaries for the context and UTF-16 offsets for spans.
({String text, List<SearchRange> ranges}) searchSnippet(
  String body,
  List<SearchRange> matches,
) {
  final first = matches.first;
  var start = 0, end = 0;
  for (final cluster in body.characters) {
    end += cluster.length;
    if (end <= first.start - 28) start = end;
    if (end >= first.end + 52) break;
  }
  final prefix = start == 0 ? '' : '…';
  final shift = prefix.length - start;
  return (
    text: '$prefix${body.substring(start, end)}${end < body.length ? "…" : ""}',
    ranges: [
      for (final m in matches.takeWhile((m) => m.end <= end))
        (start: m.start + shift, end: m.end + shift),
    ],
  );
}

class MessageSearch {
  final String account;
  final bool Function(String) excluded;
  const MessageSearch(this.account, this.excluded);

  Future<Database> _database() async {
    final db = await AppDatabase.instance.databaseForAccount(account);
    if (db == null || account.isEmpty) {
      throw StateError('Search account changed');
    }
    return db;
  }

  static String _select(String body) =>
      '''
    SELECT messages.local_id, conversation_id, sender_id, seq_id,
           messages.created_at, $body AS text, messages.asset_id, a.file_name
    FROM messages JOIN conversations c ON c.id = messages.conversation_id
    LEFT JOIN asset_cache a ON a.asset_id = messages.asset_id
    WHERE messages.status != 'DELETED' AND text IS NOT NULL AND text != ''
      AND ${MessagesDao.notLocallyDeleted}''';

  MessageHit? _match(Map<String, Object?> row, String query, bool preview) {
    final id = row['local_id'] as String;
    if (excluded(id)) return null;
    final raw = row['text'] as String?;
    ({String text, List<SearchRange> ranges})? snippet;
    // A null projection means SQLite already confirmed a plain scoped hit.
    if (raw != null) {
      final asset = row['asset_id'] as String?;
      final written = asset == null
          ? raw
          : attachmentCaption(raw, asset, row['file_name'] as String? ?? '');
      if (written == null) return null;
      final body = MessageFormat.of(written).text;
      final matches = findSearchMatches(body, query);
      if (matches.isEmpty) return null;
      if (preview) snippet = searchSnippet(body, matches);
    }
    return MessageHit._(
      account,
      row['conversation_id'] as String,
      id,
      row['sender_id'] as String,
      row['created_at'] as String,
      row['seq_id'] as int?,
      snippet?.text ?? '',
      snippet?.ranges ?? const [],
    );
  }

  // Arabic queries need Dart's letter and digit folding. SQLite's literal
  // comparison can only confirm matches for the supported query characters.
  static final _unsupported = RegExp(
    r'[^\x01-\x7f\u{1F300}-\u{1FAFF}]',
    unicode: true,
  );
  static final _letters = RegExp('[a-z]');
  static final _digits = RegExp('[0-9]');

  // Keep these candidates even when the raw text fails the SQL comparison.
  // Dart removes formatting, folds Arabic text for digit queries, and handles
  // the two non-ASCII characters whose lowercase forms can match ASCII.
  static String _needsDart(String query) =>
      '''
    messages.text GLOB '*[*_~`>-]*'
    ${_digits.hasMatch(query) ? "OR messages.text GLOB '*[\u0600-\u06ff]*'" : ''}
    ${query.contains('k') ? "OR instr(messages.text, 'K') > 0" : ''}
    ${query.contains('i') ? "OR instr(messages.text, 'İ') > 0" : ''}
  ''';

  /// A scoped scan projects message bodies only when Dart needs to check them.
  Future<SearchPage> search(
    String input, {
    String? conversationId,
    SearchCursor? after,
    int limit = 30,
    bool Function()? current,
  }) async {
    final query = input.trim();
    const empty = (hits: <MessageHit>[], next: null);
    if (query.isEmpty) return empty;
    final global = conversationId == null;
    if (limit < 1 ||
        (after != null &&
            (!global || after._account != account || after._query != query))) {
      throw ArgumentError('Invalid search page');
    }
    final db = await _database();
    final hits = <MessageHit>[];
    var time = after?._time, id = after?._id;
    final folded = query.toLowerCase();
    final needsDart = _needsDart(folded);
    final sqlBody = _letters.hasMatch(folded)
        ? 'lower(messages.text)'
        : 'messages.text';
    final filter = _unsupported.hasMatch(folded)
        ? ''
        : 'AND (instr($sqlBody, ?) > 0 OR $needsDart)';
    final batch = global && filter.isNotEmpty ? 64 : 192;
    // Scoped results need no snippets. Return the body for each candidate that
    // SQLite could not confirm and for attachments that need caption extraction.
    final select = _select(
      global || filter.isEmpty
          ? 'messages.text'
          : 'CASE WHEN messages.asset_id IS NOT NULL OR $needsDart '
                'THEN messages.text END',
    );
    while (current?.call() ?? true) {
      final rows = await db.rawQuery(
        '''
        $select
        $filter
        ${global ? '' : 'AND conversation_id = ?'}
        ${time == null ? '' : 'AND (messages.created_at, local_id) < (?, ?)'}
        ORDER BY messages.created_at DESC, local_id DESC LIMIT ?
      ''',
        [
          if (filter.isNotEmpty) folded,
          if (!global) conversationId,
          if (time != null) ...[time, id],
          batch,
        ],
      );
      if (!(current?.call() ?? true)) return empty;
      for (final row in rows) {
        final hit = _match(row, query, global);
        if (hit == null) continue;
        if (global && hits.length == limit) {
          final last = hits.last;
          await _database();
          return (
            hits: hits,
            next: SearchCursor._(account, query, last.createdAt, last.localId),
          );
        }
        hits.add(hit);
      }
      if (rows.length < batch) break;
      time = rows.last['created_at'] as String;
      id = rows.last['local_id'] as String;
    }
    await _database();
    if (!global) hits.sort(MessageHit.timelineOrder);
    return (hits: hits, next: null);
  }

  Future<MessageHit?> resolve(SearchTarget target) async {
    final hit = target.hit;
    if (hit.account != account) return null;
    final db = await _database();
    final rows = await db.rawQuery(
      '${_select('messages.text')} AND conversation_id = ? AND local_id = ?',
      [hit.conversationId, hit.localId],
    );
    await _database();
    return rows.isEmpty ? null : _match(rows.single, target.query, false);
  }

  /// Read the anchor and both sides from one snapshot. Pending rows follow
  /// sequenced history. Hidden gaps do not consume the visible page limit.
  Future<SearchWindow?> window(
    String chat,
    String id, {
    required int before,
    required int after,
  }) async {
    final db = await _database();
    final result = await db.transaction((txn) async {
      const visible =
          'conversation_id = ? AND ${MessagesDao.notLocallyDeleted}';
      final rows = await txn.query(
        'messages',
        where: '$visible AND local_id = ?',
        whereArgs: [chat, id],
      );
      if (rows.isEmpty || excluded(id)) return null;
      final center = MessageRow.fromMap(rows.single);
      final seq = center.seqId;
      Future<List<MessageRow>> side(bool newer, int count) async {
        final op = newer ? '>' : '<';
        final order = newer ? 'ASC' : 'DESC';
        final found = <MessageRow>[];
        for (final pending in (newer ? [false, true] : [true, false])) {
          if (found.length > count) break;
          if (pending != (seq == null) && pending != newer) continue;
          final same = pending == (seq == null);
          final key = pending ? '(created_at, local_id)' : 'seq_id';
          final bound = pending ? '(?, ?)' : '?';
          final part = await txn.query(
            'messages',
            where:
                "$visible AND seq_id IS ${pending ? '' : 'NOT'} NULL ${same ? 'AND $key $op $bound' : ''}",
            whereArgs: [chat, if (same) ...pendingArgs(center)],
            orderBy: pending
                ? 'created_at $order, local_id $order'
                : 'seq_id $order',
            limit: count + 1 - found.length,
          );
          found.addAll(
            part.map(MessageRow.fromMap).where((r) => !excluded(r.localId)),
          );
        }
        return found;
      }

      final left = await side(false, before);
      final right = await side(true, after);
      return (
        rows: [
          ...left.take(before).toList().reversed,
          center,
          ...right.take(after),
        ],
        older: left.length > before,
        newer: right.length > after,
      );
    });
    await _database();
    return result;
  }

  static List<Object?> pendingArgs(MessageRow row) =>
      row.seqId == null ? [row.createdAt, row.localId] : [row.seqId];
}
