import 'dart:async';
import 'dart:collection';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:open_filex/open_filex.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/chat_models.dart';
import '../services/chat_service.dart';
import '../services/chat_media_preview.dart';
import '../services/sticker_store.dart';
import '../widgets/nexus_ui/nexus_ui.dart';
import '../l10n/l10n.dart';
import '../utils/text_direction.dart';

// URL regex matching web links
final RegExp _urlRegex = RegExp(
  r'((https?:\/\/)|(www\.))[^\s]+',
  caseSensitive: false,
);

/// Representation of a photo or video item sent in the conversation.
class ConversationMediaItem {
  final ChatMessage message;
  final ChatAttachment attachment;

  const ConversationMediaItem({
    required this.message,
    required this.attachment,
  });

  String get assetId => attachment.assetId.trim();
  String get fileName => attachment.fileName.trim();
  String get mimeType => attachment.mimeType.trim();
  int get sizeBytes => attachment.sizeBytes;
  DateTime get createdAt => message.createdAt;
  String get senderName =>
      message.senderName.trim().isNotEmpty ? message.senderName : currentL10n().member;
  bool get isMe => message.isMe;
  Duration? get duration => attachment.duration;

  bool get isSticker =>
      isStickerName(message.text) || isStickerName(attachment.fileName);

  bool get isVideo {
    final mime = mimeType.toLowerCase();
    if (mime.startsWith('video/')) return true;
    final ext = _extensionOf(fileName);
    return const {
      'mp4',
      'mov',
      'm4v',
      'mkv',
      'avi',
      'webm',
      '3gp',
      'flv',
      'wmv',
    }.contains(ext);
  }

  bool get isImage {
    final mime = mimeType.toLowerCase();
    if (mime.startsWith('image/')) return true;
    final ext = _extensionOf(fileName);
    return const {
      'jpg',
      'jpeg',
      'png',
      'gif',
      'webp',
      'bmp',
      'svg',
      'heic',
      'heif',
    }.contains(ext);
  }
}

/// Representation of a document or file attachment sent in the conversation.
class ConversationDocItem {
  final ChatMessage message;
  final ChatAttachment attachment;

  const ConversationDocItem({
    required this.message,
    required this.attachment,
  });

  String get assetId => attachment.assetId.trim();
  String get fileName {
    final name = attachment.fileName.trim();
    if (name.isNotEmpty && name != assetId) return name;
    final text = (message.text ?? '').trim();
    if (text.isNotEmpty && text != assetId) return text;
    return currentL10n().attachDocument;
  }

  String get mimeType => attachment.mimeType.trim();
  int get sizeBytes => attachment.sizeBytes;
  DateTime get createdAt => message.createdAt;
  String get senderName =>
      message.senderName.trim().isNotEmpty ? message.senderName : currentL10n().member;
  bool get isMe => message.isMe;

  String get extension => _extensionOf(fileName);

  String get readableSize => attachment.readableSize;

  DocCategory get category {
    final mime = mimeType.toLowerCase();
    final ext = extension.toLowerCase();

    if (mime == 'application/pdf' || ext == 'pdf') {
      return DocCategory.pdf;
    }
    if (mime.contains('wordprocessingml') ||
        mime == 'application/msword' ||
        ext == 'doc' ||
        ext == 'docx' ||
        ext == 'rtf' ||
        ext == 'txt') {
      return DocCategory.word;
    }
    if (mime.contains('spreadsheetml') ||
        mime == 'application/vnd.ms-excel' ||
        ext == 'xls' ||
        ext == 'xlsx' ||
        ext == 'csv') {
      return DocCategory.excel;
    }
    if (mime.contains('presentationml') ||
        mime == 'application/vnd.ms-powerpoint' ||
        ext == 'ppt' ||
        ext == 'pptx') {
      return DocCategory.powerpoint;
    }
    if (mime.startsWith('audio/') ||
        mime.contains('voice') ||
        const {'mp3', 'm4a', 'wav', 'aac', 'ogg', 'opus', 'flac', 'amr'}
            .contains(ext)) {
      return DocCategory.audio;
    }
    if (const {'zip', 'rar', '7z', 'tar', 'gz', 'bz2'}.contains(ext)) {
      return DocCategory.archive;
    }
    if (const {
      'json',
      'xml',
      'html',
      'css',
      'js',
      'ts',
      'dart',
      'py',
      'go',
      'java',
      'c',
      'cpp',
      'sql',
    }.contains(ext)) {
      return DocCategory.code;
    }
    return DocCategory.other;
  }
}

enum DocCategory {
  pdf,
  word,
  excel,
  powerpoint,
  audio,
  archive,
  code,
  other,
}

/// Representation of a link/URL extracted from a message.
class ConversationLinkItem {
  final ChatMessage message;
  final String url;
  final String launchUrl;
  final String domain;
  final String contextText;

  const ConversationLinkItem({
    required this.message,
    required this.url,
    required this.launchUrl,
    required this.domain,
    required this.contextText,
  });

  DateTime get createdAt => message.createdAt;
  String get senderName =>
      message.senderName.trim().isNotEmpty ? message.senderName : currentL10n().member;
}

String _extensionOf(String fileName) {
  final text = fileName.trim().toLowerCase();
  if (!text.contains('.')) return '';
  final ext = text.split('.').last.trim();
  if (ext.contains('/') || ext.contains('\\')) return '';
  return ext;
}

enum ConversationMediaTab {
  media('Media'),
  docs('Docs'),
  links('Links');

  const ConversationMediaTab(this.label);
  final String label;
}

class ConversationMediaIndex {
  final List<ConversationMediaItem> media;
  final List<ConversationDocItem> documents;
  final List<ConversationLinkItem> links;
  final List<ConversationMediaItem> stickers;

  const ConversationMediaIndex._(
    this.media,
    this.documents,
    this.links,
    this.stickers,
  );

  /// Shared items shown on the media page. Stickers are kept apart (so
  /// they never land in Media or Docs) and are not listed there.
  int get count => media.length + documents.length + links.length;

  factory ConversationMediaIndex.fromMessages(List<ChatMessage> messages) {
    final media = <ConversationMediaItem>[];
    final docs = <ConversationDocItem>[];
    final links = <ConversationLinkItem>[];
    final stickers = <ConversationMediaItem>[];

    for (final message in messages) {
      if (message.isDeleted ||
          message.kind == ChatMessageKind.deleted ||
          message.kind == ChatMessageKind.voice) {
        continue;
      }

      final attachment = message.attachment;
      if (attachment != null && attachment.assetId.trim().isNotEmpty) {
        final item = ConversationMediaItem(
          message: message,
          attachment: attachment,
        );
        if (item.isSticker) {
          stickers.add(item);
        } else if (item.isImage || item.isVideo) {
          media.add(item);
        } else {
          docs.add(
            ConversationDocItem(message: message, attachment: attachment),
          );
        }
      }

      // Check text for URLs
      final text = message.text?.trim() ?? '';
      if (text.isNotEmpty) {
        final matches = _findUrlsInText(text);
        for (final m in matches) {
          links.add(
            ConversationLinkItem(
              message: message,
              url: m.url,
              launchUrl: m.launchUrl,
              domain: m.domain,
              contextText: text,
            ),
          );
        }
      }
    }

    // Sort descending by creation date (newest first)
    media.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    docs.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    links.sort((a, b) => b.createdAt.compareTo(a.createdAt));

    stickers.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return ConversationMediaIndex._(media, docs, links, stickers);
  }
}

List<_ExtractedUrl> _findUrlsInText(String text) {
  final results = <_ExtractedUrl>[];
  for (final match in _urlRegex.allMatches(text)) {
    var raw = text.substring(match.start, match.end);
    const trailingChars = '.,!?;:\'"“”‘’)]}>';
    while (raw.isNotEmpty && trailingChars.contains(raw[raw.length - 1])) {
      if (raw[raw.length - 1] == ')') {
        final opens = '('.allMatches(raw).length;
        final closes = ')'.allMatches(raw).length;
        if (opens >= closes) break;
      }
      raw = raw.substring(0, raw.length - 1);
    }
    if (raw.isEmpty) continue;

    final launch =
        raw.toLowerCase().startsWith('www.') ? 'https://$raw' : raw;

    String domain = raw;
    try {
      final uri = Uri.parse(launch);
      domain = uri.host.isNotEmpty ? uri.host : raw;
    } catch (_) {}

    results.add(_ExtractedUrl(url: raw, launchUrl: launch, domain: domain));
  }
  return results;
}


Future<Uint8List?> loadConversationThumbnail(
  ChatService service,
  ConversationMediaItem item,
) async {
  const maxAutomaticVideoBytes = 12 * 1024 * 1024;
  const maxImageBytes = 32 * 1024 * 1024;
  try {
    File? file;
    if (item.assetId.startsWith('local_file:')) {
      file = File(item.assetId.substring('local_file:'.length));
    } else {
      file = await service.getCachedAttachmentFile(item.assetId);
      final seqId = item.message.seqId;
      final mayDownload = item.isVideo
          ? supportsLocalChatMediaPreview && item.sizeBytes > 0 &&
              item.sizeBytes <= maxAutomaticVideoBytes
          : item.sizeBytes <= maxImageBytes;
      if (file == null && seqId != null && seqId > 0 && mayDownload) {
        file = await service.downloadAndCacheAttachmentFile(
          conversationId: item.message.conversationId,
          assetId: item.assetId,
          seqId: seqId,
          fallbackFileName: item.fileName,
          fallbackMimeType: item.mimeType,
        );
      }
    }
    if (file == null) return null;
    if (item.isVideo) return await localChatVideoThumbnail(file.path);
    if (await file.length() > maxImageBytes) return null;
    return await file.readAsBytes();
  } catch (_) {
    return null;
  }
}

class ConversationMediaScreen extends StatefulWidget {
  final ChatConversation chat;
  final ConversationMediaTab initialTab;
  final ChatService? service;

  const ConversationMediaScreen({
    super.key,
    required this.chat,
    this.initialTab = ConversationMediaTab.media,
    this.service,
  });

  @override
  State<ConversationMediaScreen> createState() =>
      _ConversationMediaScreenState();
}

class _ConversationMediaScreenState extends State<ConversationMediaScreen>
    with SingleTickerProviderStateMixin {

  late final ChatService _service = widget.service ?? ChatService.shared;

  late final TabController _tabController;
  final TextEditingController _searchController = TextEditingController();

  StreamSubscription<Map<String, dynamic>>? _frameSub;

  bool _isLoading = true;
  String _searchQuery = '';

  List<ConversationMediaItem> _mediaItems = [];
  List<ConversationDocItem> _docItems = [];
  List<ConversationLinkItem> _linkItems = [];

  // Memory cache of thumbnail bytes for fast UI rendering. Bounded by total
  // size (oldest out first): the bytes are whole image files, so an
  // unbounded map grew with every photo in the conversation.
  final LinkedHashMap<String, Uint8List> _thumbnailBytes = LinkedHashMap();
  int _thumbnailBytesTotal = 0;
  static const int _maxThumbnailBytes = 48 * 1024 * 1024;

  /// One load per asset at a time, shared by every rebuild of its tile.
  final Map<String, Future<Uint8List?>> _thumbnailLoads = {};
  final Set<String> _downloadingDocIds = {};

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: ConversationMediaTab.values.length,
      vsync: this,
      initialIndex: widget.initialTab.index,
      animationDuration: const Duration(milliseconds: 220),
    );
    _loadItems();
    _listenToLiveUpdates();
  }

  @override
  void dispose() {
    _frameSub?.cancel();
    _tabController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _listenToLiveUpdates() {
    _frameSub = _service.frames.listen((frame) {
      final type = _service.frameType(frame);
      if (type == 'PUSH_MESSAGE' ||
          type == 'BATCH_PUSH' ||
          type == 'MESSAGE_EDITED' ||
          type == 'MESSAGE_DELETED') {
        _reloadFromCache();
      }
    });
  }

  Future<void> _loadItems() async {
    setState(() => _isLoading = true);
    await _reloadFromCache();
    if (!mounted) return;
    setState(() => _isLoading = false);

    // Refresh the cached list without blocking its first render.
    try {
      await _service.syncConversation(widget.chat.id);
      await _reloadFromCache();
    } catch (_) {}

  }

  Future<void> _reloadFromCache() async {
    try {
      final messages = await _service.loadCachedMessages(
        widget.chat.id,
        resolveMissingMetadata: false,
      );
      _processMessages(messages);
      // Thumbnails load as their tiles are built (see _thumbnailFor), not
      // every cached file up front on each reload.
    } catch (e) {
      debugPrint('MEDIA_SCREEN: Error loading messages: $e');
    }
  }

  void _processMessages(List<ChatMessage> messages) {
    final index = ConversationMediaIndex.fromMessages(messages);
    if (!mounted) return;
    setState(() {
      _mediaItems = index.media;
      _docItems = index.documents;
      _linkItems = index.links;
    });
  }

  void _keepThumbnail(String assetId, Uint8List bytes) {
    final previous = _thumbnailBytes.remove(assetId);
    if (previous != null) _thumbnailBytesTotal -= previous.length;
    _thumbnailBytes[assetId] = bytes;
    _thumbnailBytesTotal += bytes.length;
    while (_thumbnailBytesTotal > _maxThumbnailBytes &&
        _thumbnailBytes.length > 1) {
      final oldest = _thumbnailBytes.keys.first;
      _thumbnailBytesTotal -= _thumbnailBytes.remove(oldest)!.length;
    }
  }

  Uint8List? _cachedThumbnail(String assetId) {
    final bytes = _thumbnailBytes.remove(assetId);
    if (bytes == null) return null;
    _thumbnailBytes[assetId] = bytes; // most recently used
    return bytes;
  }

  Future<Uint8List?> _thumbnailFor(ConversationMediaItem item) {
    final assetId = item.assetId;
    return _thumbnailLoads[assetId] ??=
        _loadOrDownloadThumbnail(item).whenComplete(() {
      _thumbnailLoads.remove(assetId);
    });
  }

  Future<Uint8List?> _loadOrDownloadThumbnail(
    ConversationMediaItem item,
  ) async {
    final cached = _cachedThumbnail(item.assetId);
    if (cached != null) return cached;
    final bytes = await loadConversationThumbnail(_service, item);
    if (bytes != null && mounted) _keepThumbnail(item.assetId, bytes);
    return bytes;
  }

  Future<void> _openMediaItem(ConversationMediaItem item) async {
    if (item.isImage || item.isSticker) {
      _openImageViewer(item);
      return;
    }

    // Video: download and open with system viewer
    await _downloadAndOpenFile(
      assetId: item.assetId,
      seqId: item.message.seqId,
      fileName: item.fileName,
      mimeType: item.mimeType,
    );
  }

  void _openImageViewer(ConversationMediaItem item) {
    Navigator.of(context).push(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (ctx) => _FullScreenMediaViewer(
          item: item,
          conversationId: widget.chat.id,
          service: _service,
          initialBytes: _cachedThumbnail(item.assetId),
        ),
      ),
    );
  }

  Future<void> _downloadAndOpenFile({
    required String assetId,
    required int? seqId,
    required String fileName,
    required String mimeType,
  }) async {
    if (_downloadingDocIds.contains(assetId)) return;

    setState(() => _downloadingDocIds.add(assetId));

    try {
      final file = await _service.downloadAndCacheAttachmentFile(
        conversationId: widget.chat.id,
        assetId: assetId,
        seqId: seqId ?? 1,
        fallbackFileName: fileName,
        fallbackMimeType: mimeType,
      );

      final result = await OpenFilex.open(file.path);
      if (result.type != ResultType.done && mounted) {
        _showSnackBar(result.message.isNotEmpty
            ? result.message
            : context.l10n.couldNotOpenFile);
      }
    } catch (e) {
      if (mounted) {
        _showSnackBar(
          e is ChatServiceException ? e.message : context.l10n.failedToDownloadFile,
        );
      }
    } finally {
      if (mounted) {
        setState(() => _downloadingDocIds.remove(assetId));
      }
    }
  }

  Future<void> _openLink(String targetUrl) async {
    try {
      final uri = Uri.parse(targetUrl);
      final launched = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );
      if (!launched && mounted) {
        _showSnackBar(context.l10n.couldNotOpenLink);
      }
    } catch (e) {
      if (mounted) _showSnackBar(context.l10n.couldNotOpenLink);
    }
  }

  void _copyToClipboard(String text, String message) {
    Clipboard.setData(ClipboardData(text: text));
    _showSnackBar(message);
  }

  void _showSnackBar(String text) {
    if (!mounted) return;
    showNexusSnack(context, text);
  }

  // --- Filtering based on search query ---
  List<ConversationMediaItem> _filterMedia(List<ConversationMediaItem> items) {
    if (_searchQuery.isEmpty) return items;
    final q = _searchQuery.toLowerCase();
    return items.where((item) {
      return item.fileName.toLowerCase().contains(q) ||
          item.senderName.toLowerCase().contains(q);
    }).toList();
  }

  List<ConversationDocItem> get _filteredDocs {
    if (_searchQuery.isEmpty) return _docItems;
    final q = _searchQuery.toLowerCase();
    return _docItems.where((item) {
      return item.fileName.toLowerCase().contains(q) ||
          item.extension.toLowerCase().contains(q) ||
          item.senderName.toLowerCase().contains(q);
    }).toList();
  }

  List<ConversationLinkItem> get _filteredLinks {
    if (_searchQuery.isEmpty) return _linkItems;
    final q = _searchQuery.toLowerCase();
    return _linkItems.where((item) {
      return item.url.toLowerCase().contains(q) ||
          item.domain.toLowerCase().contains(q) ||
          item.contextText.toLowerCase().contains(q) ||
          item.senderName.toLowerCase().contains(q);
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final totalItems =
        _mediaItems.length + _docItems.length + _linkItems.length;
    final media = _filterMedia(_mediaItems);
    final tabCounts = [media.length, _filteredDocs.length, _filteredLinks.length];

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: NexusBackdrop(
        child: SafeArea(
          bottom: false,
          child: Builder(builder: (context) {
            final p = NexusScope.of(context);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                  child: RiseIn(
                    offsetY: 8,
                    child: NexusTopRow(
                      title: widget.chat.name.isNotEmpty
                          ? widget.chat.name
                          : context.l10n.groupMedia,
                      subtitle: '$totalItems items shared',
                      onBack: () => Navigator.of(context).pop(),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: GlassSurface(
                    radius: 18,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    blurSigma: 12,
                    child: SizedBox(
                      height: 50,
                      child: Row(
                        children: [
                          Icon(Icons.search_rounded, size: 20, color: p.ink3),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TypingDirection(
                              controller: _searchController,
                              builder: (_, typingDirection) => TextField(
                                textDirection: typingDirection,
                              controller: _searchController,
                              cursorColor: p.focusBorder,
                              style: TextStyle(fontSize: 14, color: p.ink),
                              decoration: InputDecoration(
                                hintText: context.l10n.searchSharedContent,
                                hintStyle:
                                    TextStyle(fontSize: 14, color: p.ink3),
                                border: InputBorder.none,
                                isDense: true,
                                contentPadding: EdgeInsets.zero,
                              ),
                              onChanged: (val) =>
                                  setState(() => _searchQuery = val.trim()),
                            )),
                          ),
                          if (_searchQuery.isNotEmpty)
                            GestureDetector(
                              onTap: () => setState(() {
                                _searchController.clear();
                                _searchQuery = '';
                              }),
                              child: Icon(
                                Icons.close_rounded,
                                size: 18,
                                color: p.ink3,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: AnimatedBuilder(
                    animation: _tabController.animation!,
                    builder: (context, _) {
                      final position = _tabController.animation!.value;
                      return NexusSegmentedTabs(
                        labels: [for (final tab in ConversationMediaTab.values) tab.label],
                        counts: MediaQuery.textScalerOf(context).scale(13) > 17
                            ? null
                            : tabCounts,
                        selected: position.round(),
                        indicatorPosition: position,
                        onChanged: _tabController.animateTo,
                      );
                    },
                  ),
                ),
                const SizedBox(height: 6),
                Expanded(
                  child: _isLoading
                      ? const NexusLoader()
                      : TabBarView(
                          controller: _tabController,
                          children: [
                            _buildMediaTab(media),
                            _buildDocsTab(),
                            _buildLinksTab(),
                          ],
                        ),
                ),
              ],
            );
          }),
        ),
      ),
    );
  }

  Widget _groupLabel(String title) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 14, 2, 8),
      child: NexusOverLabel(title),
    );
  }

  // ==========================================
  // MEDIA TAB (Photos & Videos)
  // ==========================================
  Widget _buildMediaTab(
    List<ConversationMediaItem> items, {
    bool isStickers = false,
  }) {
    final p = NexusScope.of(context);
    if (items.isEmpty) {
      final type = isStickers ? 'stickers' : 'media';
      return _buildEmptyState(
        icon: isStickers
            ? Icons.emoji_emotions_outlined
            : Icons.photo_library_outlined,
        title: _searchQuery.isNotEmpty
            ? 'No matching $type'
            : 'No $type shared yet',
        subtitle: _searchQuery.isNotEmpty
            ? context.l10n.trySearchingWithADifferentTerm
            : isStickers
            ? context.l10n.stickersSentInThisChatWill
            : context.l10n.photosAndVideosSentInThis,
      );
    }

    final grouped = _groupItemsByDate<ConversationMediaItem>(
      items,
      (item) => item.createdAt,
    );

    return RefreshIndicator(
      color: p.primary,
      onRefresh: _reloadFromCache,
      child: ListView.builder(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
        itemCount: grouped.keys.length,
        itemBuilder: (context, index) {
          final groupTitle = grouped.keys.elementAt(index);
          final groupItems = grouped[groupTitle]!;

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _groupLabel(groupTitle),
              GridView.builder(
                padding: EdgeInsets.zero,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  crossAxisSpacing: 8,
                  mainAxisSpacing: 8,
                  childAspectRatio: 1.0,
                ),
                itemCount: groupItems.length,
                itemBuilder: (context, i) {
                  return _buildMediaGridItem(groupItems[i]);
                },
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildMediaGridItem(ConversationMediaItem item) {
    final assetId = item.assetId;
    final cachedBytes = _cachedThumbnail(assetId);
    // Decode at tile size (3 columns), not the photo's full resolution.
    final tileWidth = (MediaQuery.sizeOf(context).width - 56) / 3;
    final decodeWidth =
        (tileWidth * MediaQuery.devicePixelRatioOf(context)).round();

    return PressScale(
      pressedScale: .95,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Material(
          color: item.isSticker
              ? NexusScope.of(context).glassTop
              : const Color(0xFFE7DFE3),
          child: InkWell(
            onTap: () => _openMediaItem(item),
            child: Stack(
              fit: StackFit.expand,
              children: [
                _MediaGridThumbnail(
                  key: ValueKey((assetId, item.fileName, item.sizeBytes)),
                  load: () => _thumbnailFor(item),
                  cachedBytes: cachedBytes,
                  decodeWidth: decodeWidth,
                  fit: item.isSticker ? BoxFit.contain : BoxFit.cover,
                  fallback: _buildMediaFallback(item),
                ),

                // Video indicator overlay
                if (item.isVideo)
                  Center(
                    child: Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.35),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.play_arrow_rounded,
                        color: Colors.white,
                        size: 20,
                      ),
                    ),
                  ),
                if (item.isVideo && item.duration != null)
                  Positioned(
                    bottom: 6,
                    right: 6,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.5),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        item.attachment.readableDuration,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMediaFallback(ConversationMediaItem item) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFFF7A59), Color(0xFFF2A93B), Color(0xFF5B8DEF)],
        ),
      ),
      child: Center(
        child: Icon(
          item.isVideo ? Icons.videocam_rounded : Icons.image_rounded,
          color: Colors.white,
          size: 30,
        ),
      ),
    );
  }

  // ==========================================
  // DOCS TAB (PDFs, Office docs, Files, Audio)
  // ==========================================
  Widget _buildDocsTab() {
    final p = NexusScope.of(context);
    final items = _filteredDocs;
    if (items.isEmpty) {
      return _buildEmptyState(
        icon: Icons.insert_drive_file_outlined,
        title: _searchQuery.isNotEmpty
            ? context.l10n.noMatchingDocuments
            : context.l10n.noDocumentsSharedYet,
        subtitle: _searchQuery.isNotEmpty
            ? context.l10n.trySearchingWithADifferentTerm
            : context.l10n.pdfsSpreadsheetsAndFilesSentIn,
      );
    }

    final grouped = _groupItemsByDate<ConversationDocItem>(
      items,
      (item) => item.createdAt,
    );

    return RefreshIndicator(
      color: p.primary,
      onRefresh: _reloadFromCache,
      child: ListView.builder(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
        itemCount: grouped.keys.length,
        itemBuilder: (context, index) {
          final groupTitle = grouped.keys.elementAt(index);
          final groupItems = grouped[groupTitle]!;

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _groupLabel(groupTitle),
              for (var i = 0; i < groupItems.length; i++) ...[
                if (i > 0) const SizedBox(height: 8),
                _buildDocListItem(groupItems[i]),
              ],
            ],
          );
        },
      ),
    );
  }

  Widget _buildDocListItem(ConversationDocItem item) {
    final p = NexusScope.of(context);
    final isDownloading = _downloadingDocIds.contains(item.assetId);
    final (icon, iconColor, _) = _getDocStyle(item.category);

    final extLabel = item.extension.isNotEmpty
        ? item.extension.toUpperCase()
        : 'FILE';

    final dateLabel = _formatItemDate(item.createdAt);
    void open() => _downloadAndOpenFile(
          assetId: item.assetId,
          seqId: item.message.seqId,
          fileName: item.fileName,
          mimeType: item.mimeType,
        );

    return GlassSurface(
      radius: 18,
      padding: EdgeInsets.zero,
      blurSigma: 12,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: open,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: iconColor,
                    borderRadius: BorderRadius.circular(13),
                  ),
                  alignment: Alignment.center,
                  child: extLabel.length <= 4
                      ? Text(
                          extLabel,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                          ),
                        )
                      : Icon(icon, color: Colors.white, size: 20),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.fileName,
                        style: NexusText.strong(p),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${item.readableSize} • $dateLabel',
                        style: NexusText.cap(p),
                      ),
                      Text(
                        'Sent by ${item.isMe ? context.l10n.you : item.senderName}',
                        style: NexusText.cap(p),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                if (isDownloading)
                  SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.2,
                      color: p.primary,
                    ),
                  )
                else
                  NexusButton(
                    label: context.l10n.open,
                    tone: NexusButtonTone.soft,
                    compact: true,
                    onPressed: open,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  (IconData, Color, Color) _getDocStyle(DocCategory category) {
    switch (category) {
      case DocCategory.pdf:
        return (
          Icons.picture_as_pdf_rounded,
          const Color(0xFFE0466A),
          const Color(0xFFFBE1E7),
        );
      case DocCategory.word:
        return (
          Icons.description_rounded,
          const Color(0xFF5B8DEF),
          const Color(0xFFDCE6F2),
        );
      case DocCategory.excel:
        return (
          Icons.table_chart_rounded,
          const Color(0xFF2F9E6B),
          const Color(0xFFE3F1EA),
        );
      case DocCategory.powerpoint:
        return (
          Icons.slideshow_rounded,
          const Color(0xFFFF7A59),
          const Color(0xFFFFE4DA),
        );
      case DocCategory.audio:
        return (
          Icons.audiotrack_rounded,
          const Color(0xFF7A1426),
          const Color(0xFFF6DCDF),
        );
      case DocCategory.archive:
        return (
          Icons.folder_zip_rounded,
          const Color(0xFFF2A93B),
          const Color(0xFFFCEFD6),
        );
      case DocCategory.code:
        return (
          Icons.code_rounded,
          const Color(0xFF4F6D8F),
          const Color(0xFFDDE4EC),
        );
      case DocCategory.other:
        return (
          Icons.insert_drive_file_rounded,
          const Color(0xFF4F6D8F),
          const Color(0xFFDDE4EC),
        );
    }
  }

  // ==========================================
  // LINKS TAB (URLs extracted from messages)
  // ==========================================
  Widget _buildLinksTab() {
    final p = NexusScope.of(context);
    final items = _filteredLinks;
    if (items.isEmpty) {
      return _buildEmptyState(
        icon: Icons.link_rounded,
        title: _searchQuery.isNotEmpty
            ? context.l10n.noMatchingLinks
            : context.l10n.noLinksSharedYet,
        subtitle: _searchQuery.isNotEmpty
            ? context.l10n.trySearchingWithADifferentTerm
            : context.l10n.webLinksAndUrlsSentIn,
      );
    }

    final grouped = _groupItemsByDate<ConversationLinkItem>(
      items,
      (item) => item.createdAt,
    );

    return RefreshIndicator(
      color: p.primary,
      onRefresh: _reloadFromCache,
      child: ListView.builder(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
        itemCount: grouped.keys.length,
        itemBuilder: (context, index) {
          final groupTitle = grouped.keys.elementAt(index);
          final groupItems = grouped[groupTitle]!;

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _groupLabel(groupTitle),
              for (var i = 0; i < groupItems.length; i++) ...[
                if (i > 0) const SizedBox(height: 8),
                _buildLinkListItem(groupItems[i]),
              ],
            ],
          );
        },
      ),
    );
  }

  Widget _buildLinkListItem(ConversationLinkItem item) {
    final p = NexusScope.of(context);
    final dateLabel = _formatItemDate(item.createdAt);
    final blue = nexusToneColors(NexusTone.blue, p);

    return GlassSurface(
      radius: 20,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              NexusIconTile(
                icon: Icons.link_rounded,
                background: blue.bg,
                foreground: blue.fg,
                size: 34,
                radius: 11,
                iconSize: 17,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.url,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: NexusText.strong(p).copyWith(color: blue.fg),
                    ),
                    Text(
                      'Sent by ${item.message.isMe ? context.l10n.you : item.senderName} • $dateLabel',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: NexusText.cap(p),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (item.contextText.isNotEmpty && item.contextText != item.url) ...[
            const SizedBox(height: 8),
            Text(
              item.contextText,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: NexusText.body(p).copyWith(fontSize: 13),
            ),
          ],
          const SizedBox(height: 10),
          Row(
            children: [
              NexusButton(
                label: context.l10n.copyLink,
                leadingIcon: Icons.copy_rounded,
                tone: NexusButtonTone.soft,
                compact: true,
                onPressed: () => _copyToClipboard(
                  item.url,
                  context.l10n.linkCopied,
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: SizedBox(
                  width: 110,
                  child: NexusGlassButton(
                    label: context.l10n.open,
                    icon: Icons.open_in_new_rounded,
                    onPressed: () => _openLink(item.launchUrl),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // --- Empty state UI ---
  Widget _buildEmptyState({
    required IconData icon,
    required String title,
    required String subtitle,
  }) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
      children: [
        NexusEmptyCard(
          icon: icon,
          tone: NexusTone.blue,
          title: title,
          text: subtitle,
        ),
      ],
    );
  }

  // --- Date grouping helper ---
  Map<String, List<T>> _groupItemsByDate<T>(
    List<T> items,
    DateTime Function(T) getDate,
  ) {
    final map = <String, List<T>>{};
    final now = DateTime.now();

    for (final item in items) {
      final dt = getDate(item);
      final diffDays = now.difference(dt).inDays;

      String key;
      if (diffDays <= 7 && now.month == dt.month && now.year == dt.year) {
        key = 'Recent';
      } else if (now.month == dt.month && now.year == dt.year) {
        key = 'This month';
      } else {
        key = _monthYearLabel(dt);
      }

      map.putIfAbsent(key, () => []).add(item);
    }

    return map;
  }

  String _monthYearLabel(DateTime dt) {
    const months = [
      'January',
      'February',
      'March',
      'April',
      'May',
      'June',
      'July',
      'August',
      'September',
      'October',
      'November',
      'December'
    ];
    return '${months[dt.month - 1]} ${dt.year}';
  }

  String _formatItemDate(DateTime dt) {
    final now = DateTime.now();
    if (now.year == dt.year && now.month == dt.month && now.day == dt.day) {
      final h = dt.hour.toString().padLeft(2, '0');
      final m = dt.minute.toString().padLeft(2, '0');
      return 'Today at $h:$m';
    }

    final yesterday = now.subtract(const Duration(days: 1));
    if (yesterday.year == dt.year &&
        yesterday.month == dt.month &&
        yesterday.day == dt.day) {
      return context.l10n.timeYesterday;
    }

    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec'
    ];
    return '${months[dt.month - 1]} ${dt.day}, ${dt.year}';
  }
}

class _MediaGridThumbnail extends StatefulWidget {
  final Future<Uint8List?> Function() load;
  final Uint8List? cachedBytes;
  final int decodeWidth;
  final BoxFit fit;
  final Widget fallback;

  const _MediaGridThumbnail({
    super.key,
    required this.load,
    required this.cachedBytes,
    required this.decodeWidth,
    required this.fit,
    required this.fallback,
  });

  @override
  State<_MediaGridThumbnail> createState() => _MediaGridThumbnailState();
}

class _MediaGridThumbnailState extends State<_MediaGridThumbnail> {
  late final Future<Uint8List?>? _preview;

  @override
  void initState() {
    super.initState();
    _preview = widget.cachedBytes == null ? widget.load() : null;
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Uint8List?>(
      future: _preview,
      initialData: widget.cachedBytes,
      builder: (context, snapshot) {
        final bytes = snapshot.data;
        return bytes == null
            ? widget.fallback
            : Image.memory(
                bytes, fit: widget.fit,
                cacheWidth: widget.decodeWidth > 0 ? widget.decodeWidth : null,
                errorBuilder: (_, _, _) => widget.fallback,
              );
      },
    );
  }
}

class _ExtractedUrl {
  final String url;
  final String launchUrl;
  final String domain;

  const _ExtractedUrl({
    required this.url,
    required this.launchUrl,
    required this.domain,
  });
}

// ==========================================
// FULL-SCREEN MEDIA VIEWER FOR IMAGES
// ==========================================
class _FullScreenMediaViewer extends StatefulWidget {
  final ConversationMediaItem item;
  final String conversationId;
  final ChatService service;
  final Uint8List? initialBytes;

  const _FullScreenMediaViewer({
    required this.item,
    required this.conversationId,
    required this.service,
    this.initialBytes,
  });

  @override
  State<_FullScreenMediaViewer> createState() => _FullScreenMediaViewerState();
}

class _FullScreenMediaViewerState extends State<_FullScreenMediaViewer> {
  Uint8List? _bytes;
  bool _isLoading = false;
  String? _localFilePath;

  @override
  void initState() {
    super.initState();
    _bytes = widget.initialBytes;
    _loadFile();
  }

  Future<void> _loadFile() async {
    final assetId = widget.item.assetId;
    try {
      final localFile = await widget.service.getCachedAttachmentFile(assetId);
      if (localFile != null) {
        _localFilePath = localFile.path;
        if (_bytes == null) {
          final data = await localFile.readAsBytes();
          if (mounted) setState(() => _bytes = data);
        }
        return;
      }

      final seqId = widget.item.message.seqId;
      if (seqId != null && seqId > 0 && _bytes == null) {
        setState(() => _isLoading = true);
        final file = await widget.service.downloadAndCacheAttachmentFile(
          conversationId: widget.conversationId,
          assetId: assetId,
          seqId: seqId,
          fallbackFileName: widget.item.fileName,
          fallbackMimeType: widget.item.mimeType,
        );
        _localFilePath = file.path;
        final data = await file.readAsBytes();
        if (mounted) {
          setState(() {
            _bytes = data;
            _isLoading = false;
          });
        }
      }
    } catch (e) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _openExternal() async {
    if (_localFilePath != null) {
      await OpenFilex.open(_localFilePath!);
    } else if (widget.item.message.seqId != null) {
      try {
        final file = await widget.service.downloadAndCacheAttachmentFile(
          conversationId: widget.conversationId,
          assetId: widget.item.assetId,
          seqId: widget.item.message.seqId!,
          fallbackFileName: widget.item.fileName,
          fallbackMimeType: widget.item.mimeType,
        );
        await OpenFilex.open(file.path);
      } catch (_) {}
    }
  }

  @override
  Widget build(BuildContext context) {
    final sender =
        widget.item.isMe ? context.l10n.you : widget.item.senderName;
    final dateStr =
        '${widget.item.createdAt.month}/${widget.item.createdAt.day}/${widget.item.createdAt.year}';

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black.withValues(alpha: 0.8),
        iconTheme: const IconThemeData(color: Colors.white),
        elevation: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              sender,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 15.5,
                fontWeight: FontWeight.w700,
              ),
            ),
            Text(
              dateStr,
              style: const TextStyle(
                color: Colors.white70,
                fontSize: 12,
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.open_in_new_rounded),
            tooltip: context.l10n.openInExternalViewer,
            onPressed: _openExternal,
          ),
        ],
      ),
      body: Center(
        child: _isLoading
            ? const CircularProgressIndicator(color: Colors.white)
            : _bytes != null
                ? InteractiveViewer(
                    minScale: 0.8,
                    maxScale: 4.0,
                    child: Image.memory(
                      _bytes!,
                      fit: BoxFit.contain,
                      errorBuilder: (_, _, _) => Center(
                        child: Text(
                          context.l10n.couldNotRenderImage,
                          style: TextStyle(color: Colors.white70),
                        ),
                      ),
                    ),
                  )
                : Center(
                    child: Text(
                      context.l10n.imagePreviewNotAvailable,
                      style: TextStyle(color: Colors.white70),
                    ),
                  ),
      ),
      bottomNavigationBar: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        color: Colors.black.withValues(alpha: 0.8),
        child: SafeArea(
          child: Row(
            children: [
              Expanded(
                child: Text(
                  widget.item.fileName,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (widget.item.sizeBytes > 0)
                Text(
                  widget.item.attachment.readableSize,
                  style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 12,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
