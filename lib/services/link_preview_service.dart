import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// What a link's card shows: read from the page's Open Graph tags (the
/// same ones WhatsApp reads), falling back to its <title>.
class LinkPreview {
  const LinkPreview({
    required this.url,
    required this.title,
    this.description = '',
    this.imageUrl,
    this.siteName = '',
  });

  final String url;
  final String title;
  final String description;
  final String? imageUrl;
  final String siteName;

  String get host => Uri.tryParse(url)?.host ?? '';
}

/// Fetches and caches link previews for chat messages.
///
/// Safe by design: only http(s) pages on public hosts (no localhost or
/// local network addresses), only HTML, at most [maxBytes] read, a short
/// timeout, and no cookies or credentials sent.
class LinkPreviewService {
  LinkPreviewService({http.Client? client, this.enabled = true})
    : _client = client ?? http.Client();

  // Off under `flutter test` (no real network there); tests inject one.
  static LinkPreviewService _instance = LinkPreviewService(
    enabled: kIsWeb || !Platform.environment.containsKey('FLUTTER_TEST'),
  );
  static LinkPreviewService get instance => _instance;
  @visibleForTesting
  static set instance(LinkPreviewService service) => _instance = service;

  static const maxBytes = 512 * 1024;
  static const timeout = Duration(seconds: 6);
  static const _maxCached = 200;

  final http.Client _client;
  final bool enabled;
  final Map<String, Future<LinkPreview?>> _cache = {};

  /// The preview for [url], or null when the page has none / can't be read.
  /// The same URL is fetched once (results, including "none", are kept).
  Future<LinkPreview?> preview(String url) {
    if (!enabled) return Future.value();
    final cached = _cache.remove(url);
    if (cached != null) {
      _cache[url] = cached; // most recently used last
      return cached;
    }
    if (_cache.length >= _maxCached) _cache.remove(_cache.keys.first);
    return _cache[url] = _fetch(url);
  }

  /// Synchronous look-up of a finished preview (no flicker on rebuilds).
  final Map<String, LinkPreview?> _done = {};
  bool isKnown(String url) => !enabled || _done.containsKey(url);
  LinkPreview? known(String url) => _done[url];

  Future<LinkPreview?> _fetch(String url) async {
    LinkPreview? result;
    try {
      result = await _load(url);
    } catch (e) {
      debugPrint('LINK_PREVIEW: failed: ${e.runtimeType}');
      result = null;
    }
    _done[url] = result;
    if (_done.length > _maxCached) _done.remove(_done.keys.first);
    return result;
  }

  Future<LinkPreview?> _load(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null || !isFetchableUri(uri)) return null;

    final request = http.Request('GET', uri)
      ..followRedirects = true
      ..maxRedirects = 4
      ..headers['Accept'] = 'text/html,application/xhtml+xml'
      ..headers['User-Agent'] =
          'Mozilla/5.0 (compatible; LinkPreview/1.0)';
    final response = await _client.send(request).timeout(timeout);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      return null;
    }
    final type = response.headers['content-type'] ?? '';
    if (!type.contains('html')) return null;

    // Read the head only: the tags are near the top.
    final bytes = <int>[];
    await for (final chunk in response.stream.timeout(timeout)) {
      bytes.addAll(chunk);
      if (bytes.length >= maxBytes) break;
    }
    final html = utf8.decode(bytes, allowMalformed: true);
    return parseLinkPreview(html, url);
  }
}

/// Only public http(s) addresses: never this phone or the local network.
bool isFetchableUri(Uri uri) {
  if (uri.scheme != 'http' && uri.scheme != 'https') return false;
  final host = uri.host.toLowerCase();
  if (host.isEmpty || !host.contains('.')) return false;
  if (host == 'localhost' ||
      host.endsWith('.localhost') ||
      host.endsWith('.local') ||
      host.endsWith('.internal')) {
    return false;
  }
  if (host.contains(':')) return false; // IPv6 literals
  final ip = RegExp(r'^(\d+)\.(\d+)\.(\d+)\.(\d+)$').firstMatch(host);
  if (ip != null) {
    final a = int.parse(ip[1]!), b = int.parse(ip[2]!);
    if (a == 10 ||
        a == 127 ||
        a == 0 ||
        (a == 169 && b == 254) ||
        (a == 172 && b >= 16 && b <= 31) ||
        (a == 192 && b == 168) ||
        (a == 100 && b >= 64 && b <= 127)) {
      return false;
    }
  }
  return true;
}

/// Reads the card from a page's HTML: og:/twitter: tags, then <title>.
@visibleForTesting
LinkPreview? parseLinkPreview(String html, String url) {
  final meta = <String, String>{};
  for (final tag in RegExp(r'<meta\b[^>]*>', caseSensitive: false)
      .allMatches(html)) {
    final attrs = _attributes(tag[0]!);
    final key = (attrs['property'] ?? attrs['name'] ?? '').toLowerCase();
    final content = attrs['content'];
    if (key.isEmpty || content == null) continue;
    meta.putIfAbsent(key, () => _decode(content).trim());
  }
  String pick(List<String> keys) {
    for (final k in keys) {
      final v = meta[k];
      if (v != null && v.isNotEmpty) return v;
    }
    return '';
  }

  var title = pick(['og:title', 'twitter:title']);
  if (title.isEmpty) {
    final t = RegExp(r'<title[^>]*>([\s\S]*?)</title>', caseSensitive: false)
        .firstMatch(html);
    title = t == null ? '' : _decode(t[1]!).replaceAll(RegExp(r'\s+'), ' ');
  }
  title = title.trim();
  if (title.isEmpty) return null;

  String? image = pick(['og:image:secure_url', 'og:image', 'twitter:image']);
  if (image.isEmpty) {
    image = null;
  } else {
    final resolved = Uri.tryParse(url)?.resolve(image);
    image = resolved != null &&
            (resolved.scheme == 'https' || resolved.scheme == 'http') &&
            isFetchableUri(resolved)
        ? resolved.toString()
        : null;
  }

  return LinkPreview(
    url: url,
    title: _clip(title, 140),
    description: _clip(
      pick(['og:description', 'twitter:description', 'description']),
      240,
    ),
    imageUrl: image,
    siteName: _clip(pick(['og:site_name']), 60),
  );
}

Map<String, String> _attributes(String tag) {
  final out = <String, String>{};
  for (final m in RegExp(
    r'''([a-zA-Z:_-]+)\s*=\s*("([^"]*)"|'([^']*)'|([^\s>]+))''',
  ).allMatches(tag)) {
    out[m[1]!.toLowerCase()] = m[3] ?? m[4] ?? m[5] ?? '';
  }
  return out;
}

String _decode(String s) => s
    .replaceAllMapped(RegExp(r'&#(\d+);'), (m) {
      final code = int.tryParse(m[1]!);
      return code == null || code > 0x10FFFF ? '' : String.fromCharCode(code);
    })
    .replaceAllMapped(RegExp(r'&#x([0-9a-fA-F]+);'), (m) {
      final code = int.tryParse(m[1]!, radix: 16);
      return code == null || code > 0x10FFFF ? '' : String.fromCharCode(code);
    })
    .replaceAll('&quot;', '"')
    .replaceAll('&#39;', "'")
    .replaceAll('&apos;', "'")
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&nbsp;', ' ')
    .replaceAll('&amp;', '&');

String _clip(String s, int max) =>
    s.length <= max ? s : '${s.substring(0, max - 1).trimRight()}…';
