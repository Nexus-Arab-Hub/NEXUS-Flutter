import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:open_filex/open_filex.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/chat_models.dart';
import '../services/chat_service.dart';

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
      message.senderName.trim().isNotEmpty ? message.senderName : 'Member';
  bool get isMe => message.isMe;
  Duration? get duration => attachment.duration;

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
    if (name.isNotEmpty) return name;
    return 'Document';
  }

  String get mimeType => attachment.mimeType.trim();
  int get sizeBytes => attachment.sizeBytes;
  DateTime get createdAt => message.createdAt;
  String get senderName =>
      message.senderName.trim().isNotEmpty ? message.senderName : 'Member';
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
      message.senderName.trim().isNotEmpty ? message.senderName : 'Member';
}

String _extensionOf(String fileName) {
  final text = fileName.trim().toLowerCase();
  if (!text.contains('.')) return '';
  final ext = text.split('.').last.trim();
  if (ext.contains('/') || ext.contains('\\')) return '';
  return ext;
}

bool _isAudioOrVoice(ChatMessage message, ChatAttachment attachment) {
  if (message.kind == ChatMessageKind.voice) return true;

  final mime = attachment.mimeType.trim().toLowerCase();
  if (mime.startsWith('audio/') || mime.contains('voice')) return true;

  var ext = _extensionOf(attachment.fileName);
  if (ext.isEmpty && message.text != null) {
    ext = _extensionOf(message.text!);
  }

  return const {
    'm4a',
    'mp3',
    'wav',
    'aac',
    'ogg',
    'opus',
    'flac',
    'amr',
  }.contains(ext);
}

class ConversationMediaScreen extends StatefulWidget {
  final ChatConversation chat;

  const ConversationMediaScreen({
    super.key,
    required this.chat,
  });

  @override
  State<ConversationMediaScreen> createState() =>
      _ConversationMediaScreenState();
}

class _ConversationMediaScreenState extends State<ConversationMediaScreen>
    with SingleTickerProviderStateMixin {
  static const Color _primaryColor = Color(0xFF7D0418);
  static const Color _backgroundColor = Color(0xFFF7F7F9);
  static const Color _surfaceColor = Colors.white;

  final ChatService _service = ChatService.shared;

  late final TabController _tabController;
  final TextEditingController _searchController = TextEditingController();

  StreamSubscription<Map<String, dynamic>>? _frameSub;

  bool _isLoading = true;
  bool _isSearching = false;
  String _searchQuery = '';

  List<ConversationMediaItem> _mediaItems = [];
  List<ConversationDocItem> _docItems = [];
  List<ConversationLinkItem> _linkItems = [];

  // Memory cache of thumbnail bytes for fast UI rendering
  final Map<String, Uint8List> _thumbnailBytes = {};
  final Set<String> _loadingThumbnails = {};
  final Set<String> _downloadingDocIds = {};

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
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
          type == 'MESSAGE_DELETED') {
        _reloadFromCache();
      }
    });
  }

  Future<void> _loadItems() async {
    setState(() => _isLoading = true);
    await _reloadFromCache();

    // Trigger sync in background to fetch any newer items
    try {
      await _service.syncConversation(widget.chat.id);
      await _reloadFromCache();
    } catch (_) {}

    if (mounted) {
      setState(() => _isLoading = false);
    }
  }

  Future<void> _reloadFromCache() async {
    try {
      final messages = await _service.loadCachedMessages(widget.chat.id);
      _processMessages(messages);
      _preloadLocalThumbnails();
    } catch (e) {
      debugPrint('MEDIA_SCREEN: Error loading messages: $e');
    }
  }

  void _processMessages(List<ChatMessage> messages) {
    final media = <ConversationMediaItem>[];
    final docs = <ConversationDocItem>[];
    final links = <ConversationLinkItem>[];

    for (final message in messages) {
      if (message.isDeleted || message.kind == ChatMessageKind.deleted) {
        continue;
      }

      final attachment = message.attachment;
      if (attachment != null && attachment.assetId.trim().isNotEmpty) {
        if (!_isAudioOrVoice(message, attachment)) {
          final mediaItem = ConversationMediaItem(
            message: message,
            attachment: attachment,
          );

          if (mediaItem.isImage || mediaItem.isVideo) {
            media.add(mediaItem);
          } else {
            docs.add(ConversationDocItem(
              message: message,
              attachment: attachment,
            ));
          }
        }
      }

      // Check text for URLs
      final text = message.text?.trim() ?? '';
      if (text.isNotEmpty) {
        final matches = _findUrlsInText(text);
        for (final m in matches) {
          links.add(ConversationLinkItem(
            message: message,
            url: m.url,
            launchUrl: m.launchUrl,
            domain: m.domain,
            contextText: text,
          ));
        }
      }
    }

    // Sort descending by creation date (newest first)
    media.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    docs.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    links.sort((a, b) => b.createdAt.compareTo(a.createdAt));

    if (mounted) {
      setState(() {
        _mediaItems = media;
        _docItems = docs;
        _linkItems = links;
      });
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

  Future<void> _preloadLocalThumbnails() async {
    for (final item in _mediaItems) {
      final assetId = item.assetId;
      if (assetId.isEmpty || _thumbnailBytes.containsKey(assetId)) continue;

      try {
        final cached = await _service.assetCacheDao.getAssetCache(assetId);
        final path = cached?.localPath;
        if (path != null && path.isNotEmpty) {
          final file = File(path);
          if (await file.exists()) {
            final bytes = await file.readAsBytes();
            if (mounted) {
              setState(() => _thumbnailBytes[assetId] = bytes);
            }
          }
        }
      } catch (_) {}
    }
  }

  Future<Uint8List?> _loadOrDownloadThumbnail(
      ConversationMediaItem item) async {
    final assetId = item.assetId;
    if (_thumbnailBytes.containsKey(assetId)) {
      return _thumbnailBytes[assetId];
    }

    if (_loadingThumbnails.contains(assetId)) {
      return null;
    }

    _loadingThumbnails.add(assetId);

    try {
      // 1. Check local file
      final localFile = await _service.getCachedAttachmentFile(assetId);
      if (localFile != null) {
        final bytes = await localFile.readAsBytes();
        if (mounted) {
          setState(() {
            _thumbnailBytes[assetId] = bytes;
            _loadingThumbnails.remove(assetId);
          });
        }
        return bytes;
      }

      // 2. Download via ChatService if seqId exists
      final seqId = item.message.seqId;
      if (seqId != null && seqId > 0) {
        final file = await _service.downloadAndCacheAttachmentFile(
          conversationId: widget.chat.id,
          assetId: assetId,
          seqId: seqId,
          fallbackFileName: item.fileName,
          fallbackMimeType: item.mimeType,
        );
        final bytes = await file.readAsBytes();
        if (mounted) {
          setState(() {
            _thumbnailBytes[assetId] = bytes;
            _loadingThumbnails.remove(assetId);
          });
        }
        return bytes;
      }
    } catch (e) {
      debugPrint('MEDIA_SCREEN: Thumbnail load error: $e');
    } finally {
      _loadingThumbnails.remove(assetId);
    }
    return null;
  }

  Future<void> _openMediaItem(ConversationMediaItem item) async {
    if (item.isImage) {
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
          initialBytes: _thumbnailBytes[item.assetId],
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
            : 'Could not open file.');
      }
    } catch (e) {
      if (mounted) {
        _showSnackBar(
          e is ChatServiceException ? e.message : 'Failed to download file.',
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
        _showSnackBar('Could not open link.');
      }
    } catch (e) {
      if (mounted) _showSnackBar('Could not open link.');
    }
  }

  void _copyToClipboard(String text, String message) {
    Clipboard.setData(ClipboardData(text: text));
    _showSnackBar(message);
  }

  void _showSnackBar(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(text),
        behavior: SnackBarBehavior.floating,
        backgroundColor: _primaryColor,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  // --- Filtering based on search query ---
  List<ConversationMediaItem> get _filteredMedia {
    if (_searchQuery.isEmpty) return _mediaItems;
    final q = _searchQuery.toLowerCase();
    return _mediaItems.where((item) {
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

    return Scaffold(
      backgroundColor: _backgroundColor,
      appBar: AppBar(
        backgroundColor: _surfaceColor,
        elevation: 0.5,
        scrolledUnderElevation: 1,
        iconTheme: const IconThemeData(color: Color(0xFF1F2937)),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: _isSearching
            ? TextField(
                controller: _searchController,
                autofocus: true,
                style: const TextStyle(
                  color: Color(0xFF1F2937),
                  fontSize: 16,
                  fontWeight: FontWeight.w500,
                ),
                decoration: const InputDecoration(
                  hintText: 'Search media, docs, links...',
                  hintStyle: TextStyle(color: Color(0xFF9CA3AF), fontSize: 15),
                  border: InputBorder.none,
                ),
                onChanged: (val) => setState(() => _searchQuery = val.trim()),
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.chat.name.isNotEmpty
                        ? widget.chat.name
                        : 'Group Media',
                    style: const TextStyle(
                      color: Color(0xFF111827),
                      fontSize: 16.5,
                      fontWeight: FontWeight.w700,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '$totalItems items shared',
                    style: const TextStyle(
                      color: Color(0xFF6B7280),
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
        actions: [
          IconButton(
            icon: Icon(_isSearching ? Icons.close : Icons.search_rounded),
            onPressed: () {
              setState(() {
                if (_isSearching) {
                  _isSearching = false;
                  _searchController.clear();
                  _searchQuery = '';
                } else {
                  _isSearching = true;
                }
              });
            },
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: _primaryColor,
          indicatorWeight: 3,
          labelColor: _primaryColor,
          unselectedLabelColor: const Color(0xFF6B7280),
          labelStyle: const TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.5,
          ),
          unselectedLabelStyle: const TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.5,
          ),
          tabs: [
            Tab(text: 'MEDIA (${_filteredMedia.length})'),
            Tab(text: 'DOCS (${_filteredDocs.length})'),
            Tab(text: 'LINKS (${_filteredLinks.length})'),
          ],
        ),
      ),
      body: _isLoading
          ? const Center(
              child: CircularProgressIndicator(color: _primaryColor),
            )
          : TabBarView(
              controller: _tabController,
              children: [
                _buildMediaTab(),
                _buildDocsTab(),
                _buildLinksTab(),
              ],
            ),
    );
  }

  // ==========================================
  // MEDIA TAB (Photos & Videos)
  // ==========================================
  Widget _buildMediaTab() {
    final items = _filteredMedia;
    if (items.isEmpty) {
      return _buildEmptyState(
        icon: Icons.photo_library_outlined,
        title: _searchQuery.isNotEmpty
            ? 'No matching media'
            : 'No media shared yet',
        subtitle: _searchQuery.isNotEmpty
            ? 'Try searching with a different term'
            : 'Photos and videos sent in this chat will appear here.',
      );
    }

    final grouped = _groupItemsByDate<ConversationMediaItem>(
      items,
      (item) => item.createdAt,
    );

    return RefreshIndicator(
      color: _primaryColor,
      onRefresh: _reloadFromCache,
      child: ListView.builder(
        padding: const EdgeInsets.only(bottom: 24),
        itemCount: grouped.keys.length,
        itemBuilder: (context, index) {
          final groupTitle = grouped.keys.elementAt(index);
          final groupItems = grouped[groupTitle]!;

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                child: Text(
                  groupTitle,
                  style: const TextStyle(
                    color: Color(0xFF4B5563),
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.3,
                  ),
                ),
              ),
              GridView.builder(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  crossAxisSpacing: 2.5,
                  mainAxisSpacing: 2.5,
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
    final cachedBytes = _thumbnailBytes[assetId];

    return Material(
      color: const Color(0xFFE5E7EB),
      child: InkWell(
        onTap: () => _openMediaItem(item),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (cachedBytes != null)
              Image.memory(
                cachedBytes,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => _buildMediaFallback(item),
              )
            else
              FutureBuilder<Uint8List?>(
                future: _loadOrDownloadThumbnail(item),
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return const Center(
                      child: SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Color(0xFF9CA3AF),
                        ),
                      ),
                    );
                  }
                  if (snapshot.hasData && snapshot.data != null) {
                    return Image.memory(
                      snapshot.data!,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) =>
                          _buildMediaFallback(item),
                    );
                  }
                  return _buildMediaFallback(item);
                },
              ),

            // Video indicator overlay
            if (item.isVideo)
              Positioned(
                bottom: 6,
                left: 6,
                right: 6,
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 2.5,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.65),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.play_arrow_rounded,
                            color: Colors.white,
                            size: 13,
                          ),
                          const SizedBox(width: 3),
                          Text(
                            item.duration != null
                                ? item.attachment.readableDuration
                                : 'Video',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildMediaFallback(ConversationMediaItem item) {
    return Container(
      color: const Color(0xFFE5E7EB),
      child: Center(
        child: Icon(
          item.isVideo ? Icons.videocam_rounded : Icons.image_rounded,
          color: const Color(0xFF9CA3AF),
          size: 32,
        ),
      ),
    );
  }

  // ==========================================
  // DOCS TAB (PDFs, Office docs, Files, Audio)
  // ==========================================
  Widget _buildDocsTab() {
    final items = _filteredDocs;
    if (items.isEmpty) {
      return _buildEmptyState(
        icon: Icons.insert_drive_file_outlined,
        title: _searchQuery.isNotEmpty
            ? 'No matching documents'
            : 'No documents shared yet',
        subtitle: _searchQuery.isNotEmpty
            ? 'Try searching with a different term'
            : 'PDFs, spreadsheets, and files sent in this chat will appear here.',
      );
    }

    final grouped = _groupItemsByDate<ConversationDocItem>(
      items,
      (item) => item.createdAt,
    );

    return RefreshIndicator(
      color: _primaryColor,
      onRefresh: _reloadFromCache,
      child: ListView.builder(
        padding: const EdgeInsets.symmetric(vertical: 8),
        itemCount: grouped.keys.length,
        itemBuilder: (context, index) {
          final groupTitle = grouped.keys.elementAt(index);
          final groupItems = grouped[groupTitle]!;

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                child: Text(
                  groupTitle,
                  style: const TextStyle(
                    color: Color(0xFF4B5563),
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.3,
                  ),
                ),
              ),
              ...groupItems.map(_buildDocListItem),
            ],
          );
        },
      ),
    );
  }

  Widget _buildDocListItem(ConversationDocItem item) {
    final isDownloading = _downloadingDocIds.contains(item.assetId);
    final (icon, iconColor, bgColor) = _getDocStyle(item.category);

    final extLabel = item.extension.isNotEmpty
        ? item.extension.toUpperCase()
        : 'FILE';

    final dateLabel = _formatItemDate(item.createdAt);

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: BoxDecoration(
        color: _surfaceColor,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFE5E7EB)),
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () => _downloadAndOpenFile(
            assetId: item.assetId,
            seqId: item.message.seqId,
            fileName: item.fileName,
            mimeType: item.mimeType,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            child: Row(
              children: [
                // Type icon badge
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: bgColor,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Center(
                    child: Icon(icon, color: iconColor, size: 24),
                  ),
                ),
                const SizedBox(width: 12),

                // Title and details
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.fileName,
                        style: const TextStyle(
                          color: Color(0xFF111827),
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          height: 1.25,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 4.5,
                              vertical: 1.5,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFE5E7EB),
                              borderRadius: BorderRadius.circular(3),
                            ),
                            child: Text(
                              extLabel,
                              style: const TextStyle(
                                color: Color(0xFF4B5563),
                                fontSize: 9.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            '${item.readableSize} • $dateLabel',
                            style: const TextStyle(
                              color: Color(0xFF6B7280),
                              fontSize: 11.5,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Sent by ${item.isMe ? 'You' : item.senderName}',
                        style: const TextStyle(
                          color: Color(0xFF9CA3AF),
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(width: 8),

                // Download/Open button or spinner
                if (isDownloading)
                  const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.2,
                      color: _primaryColor,
                    ),
                  )
                else
                  IconButton(
                    icon: const Icon(
                      Icons.open_in_new_rounded,
                      color: Color(0xFF6B7280),
                      size: 20,
                    ),
                    tooltip: 'Open',
                    onPressed: () => _downloadAndOpenFile(
                      assetId: item.assetId,
                      seqId: item.message.seqId,
                      fileName: item.fileName,
                      mimeType: item.mimeType,
                    ),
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
          const Color(0xFFDC2626),
          const Color(0xFFFEE2E2),
        );
      case DocCategory.word:
        return (
          Icons.description_rounded,
          const Color(0xFF2563EB),
          const Color(0xFFDBEAFE),
        );
      case DocCategory.excel:
        return (
          Icons.table_chart_rounded,
          const Color(0xFF059669),
          const Color(0xFFD1FAE5),
        );
      case DocCategory.powerpoint:
        return (
          Icons.slideshow_rounded,
          const Color(0xFFD97706),
          const Color(0xFFFEF3C7),
        );
      case DocCategory.audio:
        return (
          Icons.audiotrack_rounded,
          const Color(0xFF7C3AED),
          const Color(0xFFEDE9FE),
        );
      case DocCategory.archive:
        return (
          Icons.folder_zip_rounded,
          const Color(0xFFB45309),
          const Color(0xFFFEF3C7),
        );
      case DocCategory.code:
        return (
          Icons.code_rounded,
          const Color(0xFF0D9488),
          const Color(0xFFCCFBF1),
        );
      case DocCategory.other:
        return (
          Icons.insert_drive_file_rounded,
          const Color(0xFF4B5563),
          const Color(0xFFF3F4F6),
        );
    }
  }

  // ==========================================
  // LINKS TAB (URLs extracted from messages)
  // ==========================================
  Widget _buildLinksTab() {
    final items = _filteredLinks;
    if (items.isEmpty) {
      return _buildEmptyState(
        icon: Icons.link_rounded,
        title: _searchQuery.isNotEmpty
            ? 'No matching links'
            : 'No links shared yet',
        subtitle: _searchQuery.isNotEmpty
            ? 'Try searching with a different term'
            : 'Web links and URLs sent in this chat will appear here.',
      );
    }

    final grouped = _groupItemsByDate<ConversationLinkItem>(
      items,
      (item) => item.createdAt,
    );

    return RefreshIndicator(
      color: _primaryColor,
      onRefresh: _reloadFromCache,
      child: ListView.builder(
        padding: const EdgeInsets.symmetric(vertical: 8),
        itemCount: grouped.keys.length,
        itemBuilder: (context, index) {
          final groupTitle = grouped.keys.elementAt(index);
          final groupItems = grouped[groupTitle]!;

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                child: Text(
                  groupTitle,
                  style: const TextStyle(
                    color: Color(0xFF4B5563),
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.3,
                  ),
                ),
              ),
              ...groupItems.map(_buildLinkListItem),
            ],
          );
        },
      ),
    );
  }

  Widget _buildLinkListItem(ConversationLinkItem item) {
    final dateLabel = _formatItemDate(item.createdAt);

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: BoxDecoration(
        color: _surfaceColor,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFE5E7EB)),
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () => _openLink(item.launchUrl),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Globe / link icon container
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: const Color(0xFFF3F4F6),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Center(
                    child: Icon(
                      Icons.public_rounded,
                      color: Color(0xFF4B5563),
                      size: 24,
                    ),
                  ),
                ),
                const SizedBox(width: 12),

                // Link info & snippet
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.domain,
                        style: const TextStyle(
                          color: Color(0xFF111827),
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        item.url,
                        style: const TextStyle(
                          color: _primaryColor,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                          decoration: TextDecoration.underline,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (item.contextText.isNotEmpty &&
                          item.contextText != item.url) ...[
                        const SizedBox(height: 4),
                        Text(
                          item.contextText,
                          style: const TextStyle(
                            color: Color(0xFF4B5563),
                            fontSize: 12,
                            height: 1.3,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                      const SizedBox(height: 5),
                      Text(
                        'Sent by ${item.message.isMe ? 'You' : item.senderName} • $dateLabel',
                        style: const TextStyle(
                          color: Color(0xFF9CA3AF),
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),

                // Copy button
                IconButton(
                  icon: const Icon(
                    Icons.copy_rounded,
                    color: Color(0xFF6B7280),
                    size: 19,
                  ),
                  tooltip: 'Copy link',
                  onPressed: () => _copyToClipboard(
                    item.url,
                    'Link copied to clipboard',
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // --- Empty state UI ---
  Widget _buildEmptyState({
    required IconData icon,
    required String title,
    required String subtitle,
  }) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                color: const Color(0xFFE5E7EB),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: const Color(0xFF9CA3AF), size: 36),
            ),
            const SizedBox(height: 16),
            Text(
              title,
              style: const TextStyle(
                color: Color(0xFF1F2937),
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 6),
            Text(
              subtitle,
              style: const TextStyle(
                color: Color(0xFF6B7280),
                fontSize: 13,
                height: 1.4,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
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
      return 'Yesterday';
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
        widget.item.isMe ? 'You' : widget.item.senderName;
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
            tooltip: 'Open in external viewer',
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
                      errorBuilder: (_, _, _) => const Center(
                        child: Text(
                          'Could not render image',
                          style: TextStyle(color: Colors.white70),
                        ),
                      ),
                    ),
                  )
                : const Center(
                    child: Text(
                      'Image preview not available',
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
