import 'package:flutter/material.dart';
import '../models/chat_models.dart';
import 'package:record/record.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';

class ChatDetailScreen extends StatefulWidget {
  final ChatConversation chat;

  const ChatDetailScreen({super.key, required this.chat});

  @override
  State<ChatDetailScreen> createState() => _ChatDetailScreenState();
}

class _ChatDetailScreenState extends State<ChatDetailScreen> {
  final TextEditingController _messageController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  final AudioRecorder _audioRecorder = AudioRecorder();
  final AudioPlayer _audioPlayer = AudioPlayer();
  bool _isRecording = false;
  String? _playingPath;

  final List<_Message> _messages = [];

  @override
  void initState() {
    super.initState();
    final chat = widget.chat;

    String messageText = chat.lastMessage;
    String? senderName;

    if (chat.type == ChatType.group) {
      // Group previews come formatted as "Sender: message" (e.g.
      // 'Manal: "there is a quiz in the lab?"'). Pull the sender's name out
      // of that string instead of using chat.name, which is the GROUP's
      // name ("Artificial Intelligence") and was being shown by mistake.
      final separatorIndex = chat.lastMessage.indexOf(': ');
      if (separatorIndex != -1) {
        senderName = chat.lastMessage.substring(0, separatorIndex).trim();
        messageText = chat.lastMessage.substring(separatorIndex + 2).trim();
        // Drop wrapping quotes left over from the preview text, if any.
        if (messageText.length >= 2 &&
            messageText.startsWith('"') &&
            messageText.endsWith('"')) {
          messageText = messageText.substring(1, messageText.length - 1);
        }
      }
    }

    // Seed with the last known message so the screen isn't empty.
    _messages.add(
      _Message(
        text: messageText,
        isMe: false,
        senderName: senderName,
        senderAvatar: chat.avatarUrl,
        timestamp: chat.timestamp,
      ),
    );
  }

  @override
  void dispose() {
    _messageController.dispose();
    _scrollController.dispose();
    _audioRecorder.dispose();
    _audioPlayer.dispose();
    super.dispose();
  }

  String _formatTime(DateTime dt) {
    final hour = dt.hour.toString().padLeft(2, '0');
    final minute = dt.minute.toString().padLeft(2, '0');
    return '$hour:$minute';
  }

  void _scrollToBottom() {
    Future.delayed(const Duration(milliseconds: 100), () {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _sendMessage() {
    final text = _messageController.text.trim();
    if (text.isEmpty) return;

    setState(() {
      _messages.add(_Message(text: text, isMe: true));
      _messageController.clear();
    });

    _scrollToBottom();
  }

  Future<void> _startRecording() async {
    final status = await Permission.microphone.request();
    if (!status.isGranted) return;

    final dir = await getTemporaryDirectory();
    final path =
        '${dir.path}/voice_${DateTime.now().millisecondsSinceEpoch}.m4a';

    await _audioRecorder.start(const RecordConfig(), path: path);
    setState(() => _isRecording = true);
  }

  Future<void> _stopRecording() async {
    if (!_isRecording) return;

    final path = await _audioRecorder.stop();
    setState(() => _isRecording = false);

    if (path == null) return;

    setState(() {
      _messages.add(_Message(audioPath: path, isMe: true));
    });

    _scrollToBottom();
  }

  Future<void> _togglePlay(String path) async {
    if (_playingPath == path) {
      await _audioPlayer.stop();
      setState(() => _playingPath = null);
    } else {
      await _audioPlayer.play(DeviceFileSource(path));
      setState(() => _playingPath = path);
      _audioPlayer.onPlayerComplete.listen((_) {
        if (mounted) setState(() => _playingPath = null);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final chat = widget.chat;

    return Scaffold(
      backgroundColor: const Color(0xFFFAF9FC),
      appBar: AppBar(
        backgroundColor: const Color(0xFFD6EAF8), // baby blue header
        elevation: 0,
        scrolledUnderElevation: 0,
        iconTheme: const IconThemeData(color: Color(0xFF1A1C1E)),
        titleSpacing: 0,
        title: Row(
          children: [
            _buildAvatar(chat.avatarUrl, radius: 18),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    chat.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Color(0xFF1A1C1E),
                      fontWeight: FontWeight.w600,
                      fontSize: 16,
                    ),
                  ),
                  if (chat.type == ChatType.direct)
                    Text(
                      chat.isOnline ? 'Online' : 'Offline',
                      style: TextStyle(
                        color: chat.isOnline
                            ? Colors.green.shade800
                            : const Color(0xFF556066),
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                      ),
                    )
                  else
                    const Text(
                      'Group chat',
                      style: TextStyle(
                        color: Color(0xFF556066),
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.call_outlined, color: Color(0xFF1A1C1E)),
            onPressed: () {},
          ),
          IconButton(
            icon: const Icon(Icons.more_vert_rounded,
                color: Color(0xFF1A1C1E)),
            onPressed: () {},
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: ListView.builder(
              controller: _scrollController,
              padding:
                  const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              itemCount: _messages.length,
              itemBuilder: (context, index) {
                final message = _messages[index];
                return _buildMessageBubble(message,
                    isGroup: chat.type == ChatType.group);
              },
            ),
          ),
          _buildMessageInput(),
        ],
      ),
    );
  }

  Widget _buildAvatar(String path, {required double radius}) {
    return ClipOval(
      child: Image.asset(
        path,
        width: radius * 2,
        height: radius * 2,
        fit: BoxFit.cover,
        cacheWidth: (radius * 4).round(),
        errorBuilder: (context, error, stackTrace) {
          return Container(
            width: radius * 2,
            height: radius * 2,
            color: const Color(0xFFD8E4EB),
            child: Icon(Icons.person,
                color: const Color(0xFF7D0418), size: radius),
          );
        },
      ),
    );
  }

  Widget _buildMessageBubble(_Message message, {required bool isGroup}) {
    final isMe = message.isMe;

    // Bubble background: the other person (sender) gets light gray,
    // messages I sent (isMe) get maroon.
    const senderBubbleColor = Color(0xFFE7E6E9); // light gray for sender
    const meBubbleColor = Color(0xFF7D0418); // maroon for me

    // Text/time colors are chosen per-bubble so content stays readable:
    // dark text on the light gray bubble, light text on the dark maroon one.
    const senderTextColor = Color(0xFF1A1C1E);
    const meTextColor = Colors.white;
    final senderTimeColor = const Color(0xFF556066).withValues(alpha: 0.8);
    final meTimeColor = Colors.white.withValues(alpha: 0.75);

    final bubbleColor = isMe ? meBubbleColor : senderBubbleColor;
    final textColor = isMe ? meTextColor : senderTextColor;
    final timeColor = isMe ? meTimeColor : senderTimeColor;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        mainAxisAlignment:
            isMe ? MainAxisAlignment.end : MainAxisAlignment.start,
        children: [
          if (!isMe) ...[
            _buildAvatar(message.senderAvatar ?? widget.chat.avatarUrl,
                radius: 14),
            const SizedBox(width: 8),
          ],
          Flexible(
            child: Container(
              constraints: BoxConstraints(
                maxWidth: MediaQuery.of(context).size.width * 0.75,
              ),
              padding:
                  const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                color: bubbleColor,
                borderRadius: BorderRadius.only(
                  topLeft: const Radius.circular(18),
                  topRight: const Radius.circular(18),
                  bottomLeft: Radius.circular(isMe ? 18 : 4),
                  bottomRight: Radius.circular(isMe ? 4 : 18),
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.06),
                    blurRadius: 6,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              // IntrinsicWidth makes this bubble shrink-wrap to the width of
              // its widest child (the longest text line / sender name),
              // instead of the bottom-right Align widget forcing it to
              // always expand to the outer maxWidth constraint. This is
              // what gives short messages a small bubble and long messages
              // a bubble that grows (and wraps) up to maxWidth.
              child: IntrinsicWidth(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (isGroup && !isMe && message.senderName != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Text(
                          message.senderName!,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF7D0418),
                          ),
                        ),
                      ),
                    if (message.isVoiceNote)
                      _buildVoiceBubble(message, isMe)
                    else
                      Text(
                        message.text ?? '',
                        style: TextStyle(
                          color: textColor,
                          fontSize: 15,
                          height: 1.35,
                        ),
                      ),
                    const SizedBox(height: 4),
                    Align(
                      alignment: Alignment.bottomRight,
                      child: Text(
                        _formatTime(message.timestamp),
                        style: TextStyle(
                          fontSize: 10.5,
                          color: timeColor,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildVoiceBubble(_Message message, bool isMe) {
    final isPlaying = _playingPath == message.audioPath;

    // Keep the play icon and waveform/mic legible on either bubble color.
    final iconColor = isMe ? Colors.white : const Color(0xFF7D0418);
    final trackColor =
        isMe ? Colors.white.withValues(alpha: 0.6) : const Color(0xFF838786);

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        InkWell(
          onTap: () => _togglePlay(message.audioPath!),
          child: Icon(
            isPlaying ? Icons.pause_circle_filled : Icons.play_circle_fill,
            color: iconColor,
            size: 32,
          ),
        ),
        const SizedBox(width: 8),
        Container(
          width: 90,
          height: 2,
          color: trackColor,
        ),
        const SizedBox(width: 8),
        Icon(Icons.mic_rounded, size: 16, color: trackColor),
      ],
    );
  }

  Widget _buildMessageInput() {
    final hasText = _messageController.text.trim().isNotEmpty;

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
      decoration: const BoxDecoration(
        color: Color(0xFFFAF9FC),
        border: Border(top: BorderSide(color: Color(0xFFE9E8EB), width: 1)),
      ),
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            IconButton(
              icon: const Icon(Icons.add_circle_outline_rounded,
                  color: Color(0xFF7D0418)),
              onPressed: () {},
            ),
            Expanded(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                decoration: BoxDecoration(
                  color: const Color(0xFFF4F3F6),
                  borderRadius: BorderRadius.circular(24),
                ),
                child: TextField(
                  controller: _messageController,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    hintText: 'Type a message...',
                    hintStyle:
                        TextStyle(color: Color(0xFF838786), fontSize: 13),
                    border: InputBorder.none,
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(vertical: 12),
                  ),
                  onSubmitted: (_) => _sendMessage(),
                ),
              ),
            ),
            const SizedBox(width: 8),
            GestureDetector(
              onLongPressStart: (_) => _startRecording(),
              onLongPressEnd: (_) => _stopRecording(),
              child: InkWell(
                onTap: hasText ? _sendMessage : null,
                borderRadius: BorderRadius.circular(24),
                child: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: _isRecording
                        ? Colors.red
                        : const Color(0xFF7D0418),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    hasText ? Icons.send_rounded : Icons.mic_rounded,
                    color: Colors.white,
                    size: 20,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Message {
  final String? text;
  final String? audioPath;
  final bool isMe;
  final String? senderName;
  final String? senderAvatar;
  final DateTime timestamp;

  _Message({
    this.text,
    this.audioPath,
    required this.isMe,
    this.senderName,
    this.senderAvatar,
    DateTime? timestamp,
  }) : timestamp = timestamp ?? DateTime.now();

  bool get isVoiceNote => audioPath != null;
}