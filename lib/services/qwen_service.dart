import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/io_client.dart';
import 'package:timezone/data/latest_10y.dart' as zones;
import 'package:timezone/timezone.dart' as tz;

import 'package:http/http.dart' as http;

import 'assistant_attachment.dart';
import 'assistant_service.dart';

enum QwenFailure implements Exception {
  denied,
  context,
  limit,
  vision,
  unsupportedFile,
  expiredSession,
  busySession,
  cancelled,
  timedOut,
  interrupted,
}

/// Device-authenticated Moltaqa streaming chat.
class QwenService extends AssistantService {
  QwenService({http.Client? client, DateTime Function()? clock})
    : _client = client ?? _chatClient(),
      _clock = clock ?? DateTime.now;

  final http.Client _client;
  static final _url = Uri.parse('https://10.101.11.177:9444/chat');
  static http.Client _chatClient() {
    // Only trust this deployment's self-signed certificate on its own port.
    final client = HttpClient(
      context: SecurityContext(withTrustedRoots: false),
    );
    client.badCertificateCallback = (cert, host, port) =>
        host == _url.host &&
        port == _url.port &&
        DateTime.now().isAfter(cert.startValidity) &&
        DateTime.now().isBefore(cert.endValidity) &&
        sha256.convert(cert.der).toString() ==
            '1a5ffc4e45cc57fa997ea3311d988a2dc80b766c051b7671784cfa8eec770916';
    return IOClient(client);
  }

  static const _storage = FlutterSecureStorage();
  static const _storageKey = 'moltaqa.chat.device.9444';
  final DateTime Function() _clock;
  static final _cairo = (() {
    zones.initializeTimeZones();
    return tz.getLocation('Africa/Cairo');
  })();
  String _day(DateTime now) =>
      tz.TZDateTime.from(now, _cairo).toIso8601String().split('T').first;
  String _token = '';
  bool get configured => _token.isNotEmpty;
  Future<void> restoreToken() async {
    if (!configured) _token = await _storage.read(key: _storageKey) ?? '';
  }

  Future<void> saveToken(String value) async {
    final token = value.trim();
    if (token.isEmpty) {
      await _storage.delete(key: _storageKey);
    } else {
      await _storage.write(key: _storageKey, value: token);
    }
    _token = token;
    _reusable = null;
  }

  Completer<void>? _active;
  String? _reusable;
  DateTime? _lastTurn;
  bool _disposed = false;

  void cancel() {
    _reusable = null;
    final active = _active;
    if (active != null && !active.isCompleted) active.complete();
  }

  @override
  Future<AssistantReply> send({
    required String prompt,
    required Iterable<String> conversationIds,
    String? sessionId,
    List<AssistantAttachment> attachments = const [],
    void Function(String)? onPartial,
    void Function(String)? onStatus,
  }) async {
    if (_disposed || _active != null) throw StateError('Chat unavailable');
    if (!configured) throw QwenFailure.denied;
    if (conversationIds.isNotEmpty) throw QwenFailure.context;
    if (prompt.trim().isEmpty && attachments.isEmpty) {
      throw ArgumentError('A prompt or attachment is required');
    }
    final abort = Completer<void>();
    _active = abort;
    try {
      final now = _clock();
      final last = _lastTurn;
      final reuse =
          sessionId != null &&
          sessionId == _reusable &&
          last != null &&
          _day(now) == _day(last) &&
          now.difference(last) < const Duration(minutes: 55);
      if (attachments.fold<int>(0, (n, f) => n + f.parts.length) > 8 ||
          attachments.fold<int>(0, (n, f) => n + f.size) >
              AssistantAttachment.maxBytes) {
        throw QwenFailure.limit;
      }
      final text = [
        for (final a in attachments)
          if (a.video)
            'Video frames from ${a.name} at 10%, 50%, and 90% in order.',
        prompt,
      ].join('\n');
      final textBytes = attachments
          .where((a) => !a.video && !a.image && a.mime != 'application/pdf')
          .fold<int>(0, (n, a) => n + a.size);
      if (utf8.encode(text).length + textBytes > 16000) throw QwenFailure.limit;
      final req =
          http.AbortableRequest('POST', _url, abortTrigger: abort.future)
            ..followRedirects = false
            ..headers.addAll({
              'Authorization': 'Bearer $_token',
              'Accept': 'text/event-stream',
              'Content-Type': 'application/json; charset=utf-8',
            })
            ..body = jsonEncode({
              'text': text,
              'format': 'text',
              if (reuse) 'sessionId': sessionId,
              if (attachments.isNotEmpty)
                'files': [for (final file in attachments) ...file.files],
            });
      if (req.bodyBytes.length > 12 * 1024 * 1024) throw QwenFailure.limit;
      final result = await _receive(
        req,
        abort,
        onPartial,
        onStatus,
      ).timeout(const Duration(seconds: 185));
      if (abort.isCompleted) throw QwenFailure.cancelled;
      _reusable = result.sessionId;
      _lastTurn = _clock();
      return result;
    } on TimeoutException {
      _reusable = null;
      throw QwenFailure.timedOut;
    } catch (error) {
      if (abort.isCompleted) throw QwenFailure.cancelled;
      if (error == QwenFailure.expiredSession ||
          error == QwenFailure.timedOut) {
        _reusable = null;
      }
      rethrow;
    } finally {
      if (!abort.isCompleted) abort.complete();
      _active = null;
    }
  }

  Future<AssistantReply> _receive(
    http.Request request,
    Completer<void> abort,
    void Function(String)? onPartial,
    void Function(String)? onStatus,
  ) async {
    final response = await _client.send(request);
    if (response.statusCode != 200) {
      await response.stream.listen(null).cancel();
      if (response.statusCode == 401 || response.statusCode == 403) {
        throw QwenFailure.denied;
      }
      if (response.statusCode == 413) throw QwenFailure.limit;
      throw http.ClientException('Chat unavailable');
    }
    final result = Completer<AssistantReply>();
    StreamSubscription<String>? subscription;
    final answer = StringBuffer();
    var event = '';
    final data = <String>[];
    String? id;

    void fail(Object error) {
      if (!result.isCompleted) result.completeError(error);
      subscription?.cancel();
    }

    void handleLine(String line) {
      if (result.isCompleted) return;
      if (abort.isCompleted) return fail(QwenFailure.cancelled);
      if (line.isNotEmpty) {
        if (line.startsWith(':')) return;
        final colon = line.indexOf(':');
        final field = colon < 0 ? line : line.substring(0, colon);
        var value = colon < 0 ? '' : line.substring(colon + 1);
        if (value.startsWith(' ')) value = value.substring(1);
        if (field == 'event') event = value;
        if (field == 'data') data.add(value);
        return;
      }
      final kind = event;
      event = '';
      if (data.isEmpty) return;
      final payload = data.join('\n');
      data.clear();
      if (!const {'status', 'delta', 'done', 'error'}.contains(kind)) return;
      try {
        final obj = jsonDecode(payload) as Map<String, dynamic>;
        switch (kind) {
          case 'status':
            id = obj['sessionId'] as String? ?? id;
            if (obj['state'] case String state) onStatus?.call(state);
          case 'delta':
            final chunk = obj['text'] as String;
            answer.write(chunk);
            if (chunk.isNotEmpty) onPartial?.call(answer.toString());
          case 'done':
            id = obj['sessionId'] as String? ?? id;
            if (answer.isEmpty) return fail(QwenFailure.interrupted);
            result.complete((
              sessionId: obj['reusable'] == true && (id?.isNotEmpty ?? false)
                  ? id
                  : null,
              reply: answer.toString(),
            ));
            subscription?.cancel();
          case 'error':
            fail(switch (obj['message']) {
              'Unknown or expired session' => QwenFailure.expiredSession,
              'Session is busy' => QwenFailure.busySession,
              'Use PNG, JPEG, WebP, PDF, UTF-8 text or Markdown. Send video as sampled image frames.' =>
                QwenFailure.unsupportedFile,
              'Request cancelled or timed out' => QwenFailure.timedOut,
              _ => QwenFailure.interrupted,
            });
        }
      } catch (error) {
        fail(error);
      }
    }

    subscription = response.stream
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(
          handleLine,
          onError: (Object error, StackTrace stack) => fail(
            abort.isCompleted ? QwenFailure.cancelled : QwenFailure.interrupted,
          ),
          onDone: () => fail(
            abort.isCompleted ? QwenFailure.cancelled : QwenFailure.interrupted,
          ),
          cancelOnError: true,
        );
    unawaited(
      abort.future.then((_) {
        if (!result.isCompleted) fail(QwenFailure.cancelled);
      }),
    );
    return result.future;
  }

  @override
  void dispose() {
    _disposed = true;
    cancel();
    _token = '';
    _client.close();
  }
}
