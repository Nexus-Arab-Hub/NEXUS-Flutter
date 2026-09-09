import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;

import '../models/chat_models.dart';

class ChatServiceException implements Exception {
  final String message;

  ChatServiceException(this.message);

  @override
  String toString() => message;
}

abstract class ChatService {
  Future<ChatData> fetchChats();

  /// Mock conversation messages for the redesigned Conversation Screen.
  /// This method is intentionally shaped around backend concepts:
  /// local_id, conversation_id, sender_id, seq_id, status, asset_id.
  Future<List<ChatMessage>> fetchConversationMessages(
    ChatConversation conversation,
  );
}

class LocalChatService implements ChatService {
  @override
  Future<ChatData> fetchChats() async {
    try {
      await Future.delayed(const Duration(milliseconds: 500));

      final jsonString = await rootBundle.loadString('assets/data/chats.json');
      final Map<String, dynamic> json =
          jsonDecode(jsonString) as Map<String, dynamic>;

      return ChatData.fromJson(json);
    } catch (e) {
      throw ChatServiceException('Failed to load chats.\n$e');
    }
  }

  @override
  Future<List<ChatMessage>> fetchConversationMessages(
    ChatConversation conversation,
  ) async {
    try {
      await Future.delayed(const Duration(milliseconds: 250));
      return MockConversationMessages.messagesFor(conversation);
    } catch (e) {
      throw ChatServiceException('Failed to load conversation messages.\n$e');
    }
  }
}

class MockConversationMessages {
  static const String currentUserId = 'UID-0421';
  static const String currentUsername = '@alex_t';
  static const String currentDisplayName = 'You';

  static DateTime _todayAt(int hour, int minute) {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day, hour, minute);
  }

  static List<ChatMessage> messagesFor(ChatConversation conversation) {
    final conversationId = conversation.id.isNotEmpty
        ? conversation.id
        : '9b1deb4d-3b7d-4bad-9bdd-2b0d7b3dcb6d';

    final defaultAvatar = conversation.avatarUrl.isNotEmpty
        ? conversation.avatarUrl
        : 'assets/images/avatar.jpg';

    final professorMessage = ChatMessage(
      localId: '9e57f2f0-7c21-4d6c-a77b-000000001081',
      conversationId: conversationId,
      senderId: 'UID-9402',
      senderName: 'Dr. Eleanor Vance',
      senderUsername: '@evance',
      senderAvatar: defaultAvatar,
      isMe: false,
      kind: ChatMessageKind.text,
      text:
          'The theorem sets for Dynamic Programming have been finalized for the Thursday benchmark. Check documentation index before implementation.',
      attachment: const ChatAttachment(
        assetId: 'asset_dp_proof_v21',
        fileName: 'dynamic_programming_proof_v21.pdf',
        mimeType: 'application/pdf',
        sizeBytes: 1260000,
        uploadState: ChatUploadState.uploaded,
      ),
      status: ChatMessageStatus.delivered,
      seqId: 1081,
      createdAt: _todayAt(10, 41),
    );

    final readOutgoing = ChatMessage(
      localId: '4d7cfa84-5b38-45f7-b5e0-000000001082',
      conversationId: conversationId,
      senderId: currentUserId,
      senderName: currentDisplayName,
      senderUsername: currentUsername,
      senderAvatar: 'assets/images/avatar.jpg',
      isMe: true,
      kind: ChatMessageKind.text,
      text:
          'Acknowledged. Reviewing the asymptotic complexity notes right now with the lab team.',
      status: ChatMessageStatus.read,
      seqId: 1082,
      createdAt: _todayAt(10, 43),
    );

    final shortIncoming = ChatMessage(
      localId: 'c2bbdbb8-5174-49a3-a50d-000000001083',
      conversationId: conversationId,
      senderId: 'UID-7710',
      senderName: 'Nour Hassan',
      senderUsername: '@nour_h',
      senderAvatar: defaultAvatar,
      isMe: false,
      kind: ChatMessageKind.text,
      text: 'Matrix fixtures are ready.',
      status: ChatMessageStatus.delivered,
      seqId: 1083,
      createdAt: _todayAt(10, 44),
    );

    final deliveredReplyWithAsset = ChatMessage(
      localId: 'ae2ea1d7-2e17-4ee8-a1d0-000000001084',
      conversationId: conversationId,
      senderId: currentUserId,
      senderName: currentDisplayName,
      senderUsername: currentUsername,
      senderAvatar: 'assets/images/avatar.jpg',
      isMe: true,
      kind: ChatMessageKind.text,
      text:
          'I will synchronize our edge-case unit test matrix before noon.',
      attachment: const ChatAttachment(
        assetId: 'asset_test_matrix_matrix',
        fileName: 'edge_case_unit_test_matrix.xlsx',
        mimeType:
            'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
        sizeBytes: 342000,
        uploadState: ChatUploadState.uploaded,
      ),
      replyTo: ChatReplyPreview.fromMessage(professorMessage),
      status: ChatMessageStatus.delivered,
      seqId: 1084,
      createdAt: _todayAt(10, 46),
    );

    final sentOutgoing = ChatMessage(
      localId: '6ba02e7a-d8b4-4f9d-9867-000000001085',
      conversationId: conversationId,
      senderId: currentUserId,
      senderName: currentDisplayName,
      senderUsername: currentUsername,
      senderAvatar: 'assets/images/avatar.jpg',
      isMe: true,
      kind: ChatMessageKind.text,
      text: 'Also verified memory limits on the cluster node 3.',
      status: ChatMessageStatus.sent,
      seqId: 1085,
      createdAt: _todayAt(10, 48),
    );

    final incomingVoice = ChatMessage(
      localId: '3951328c-cdf0-4916-8a6f-000000001086',
      conversationId: conversationId,
      senderId: 'UID-6678',
      senderName: 'Manal Farouk',
      senderUsername: '@manal_f',
      senderAvatar: defaultAvatar,
      isMe: false,
      kind: ChatMessageKind.voice,
      attachment: const ChatAttachment(
        assetId: 'asset_voice_prof_feedback_1086',
        fileName: 'professor_feedback.m4a',
        mimeType: 'audio/mp4',
        sizeBytes: 93000,
        uploadState: ChatUploadState.uploaded,
        duration: Duration(seconds: 18),
      ),
      status: ChatMessageStatus.delivered,
      seqId: 1086,
      createdAt: _todayAt(10, 48),
    );

    final outgoingVoiceRead = ChatMessage(
      localId: '81421846-3c6f-4777-88c2-000000001087',
      conversationId: conversationId,
      senderId: currentUserId,
      senderName: currentDisplayName,
      senderUsername: currentUsername,
      senderAvatar: 'assets/images/avatar.jpg',
      isMe: true,
      kind: ChatMessageKind.voice,
      attachment: const ChatAttachment(
        assetId: 'asset_voice_reply_1087',
        fileName: 'voice_reply.m4a',
        mimeType: 'audio/mp4',
        sizeBytes: 71000,
        uploadState: ChatUploadState.uploaded,
        duration: Duration(seconds: 11),
      ),
      replyTo: ChatReplyPreview.fromMessage(incomingVoice),
      status: ChatMessageStatus.read,
      seqId: 1087,
      createdAt: _todayAt(10, 49),
    );

    final deletedOutgoing = ChatMessage(
      localId: 'a4a25f86-625b-40c7-8199-000000001088',
      conversationId: conversationId,
      senderId: currentUserId,
      senderName: currentDisplayName,
      senderUsername: currentUsername,
      senderAvatar: 'assets/images/avatar.jpg',
      isMe: true,
      kind: ChatMessageKind.deleted,
      text: null,
      status: ChatMessageStatus.read,
      seqId: 1088,
      createdAt: _todayAt(10, 49),
      isDeleted: true,
    );

    final incomingReply = ChatMessage(
      localId: 'aa853814-2ac1-49ad-b43a-000000001089',
      conversationId: conversationId,
      senderId: 'UID-9402',
      senderName: 'Dr. Eleanor Vance',
      senderUsername: '@evance',
      senderAvatar: defaultAvatar,
      isMe: false,
      kind: ChatMessageKind.text,
      text:
          'Good. Keep the memory note attached to the final sync report.',
      replyTo: ChatReplyPreview.fromMessage(sentOutgoing),
      status: ChatMessageStatus.delivered,
      seqId: 1089,
      createdAt: _todayAt(10, 50),
    );

    final now = DateTime.now();

    final pendingOutgoing = ChatMessage(
      localId: '7dbfc15b-c5be-4016-b169-000000008841',
      clientLabel: 'local#loc_8841',
      conversationId: conversationId,
      senderId: currentUserId,
      senderName: currentDisplayName,
      senderUsername: currentUsername,
      senderAvatar: 'assets/images/avatar.jpg',
      isMe: true,
      kind: ChatMessageKind.text,
      text: 'Submitting final rubric to the repository sync hook...',
      status: ChatMessageStatus.pending,
      seqId: null,
      createdAt: now.subtract(const Duration(minutes: 1)),
    );

    final failedOutgoing = ChatMessage(
      localId: '8dff86d8-bdd4-42d4-b91d-000000008842',
      clientLabel: 'local#loc_8842',
      conversationId: conversationId,
      senderId: currentUserId,
      senderName: currentDisplayName,
      senderUsername: currentUsername,
      senderAvatar: 'assets/images/avatar.jpg',
      isMe: true,
      kind: ChatMessageKind.text,
      text:
          'Critical alert: WebSocket connection drop interrupted buffer dispatch.',
      status: ChatMessageStatus.failed,
      seqId: null,
      createdAt: now.subtract(const Duration(seconds: 50)),
    );

    final uploadingAttachment = ChatMessage(
      localId: '245436e4-556a-4961-914e-000000008843',
      clientLabel: 'local#loc_8843',
      conversationId: conversationId,
      senderId: currentUserId,
      senderName: currentDisplayName,
      senderUsername: currentUsername,
      senderAvatar: 'assets/images/avatar.jpg',
      isMe: true,
      kind: ChatMessageKind.attachment,
      attachment: const ChatAttachment(
        assetId: 'pending_upload_lecture_notes',
        fileName: 'lecture_notes.pdf',
        mimeType: 'application/pdf',
        sizeBytes: 1200000,
        uploadProgress: 0.62,
        uploadState: ChatUploadState.uploading,
      ),
      status: ChatMessageStatus.pending,
      seqId: null,
      createdAt: now.subtract(const Duration(seconds: 35)),
    );

    final failedUploadAttachment = ChatMessage(
      localId: 'c108d889-b31f-46df-a97a-000000008844',
      clientLabel: 'local#loc_8844',
      conversationId: conversationId,
      senderId: currentUserId,
      senderName: currentDisplayName,
      senderUsername: currentUsername,
      senderAvatar: 'assets/images/avatar.jpg',
      isMe: true,
      kind: ChatMessageKind.attachment,
      attachment: const ChatAttachment(
        assetId: 'pending_upload_edge_case_matrix',
        fileName: 'edge_case_matrix.zip',
        mimeType: 'application/zip',
        sizeBytes: 4600000,
        uploadProgress: 0,
        uploadState: ChatUploadState.failed,
      ),
      status: ChatMessageStatus.failed,
      seqId: null,
      createdAt: now.subtract(const Duration(seconds: 24)),
    );

    final uploadingArabicAttachment = ChatMessage(
      localId: '85c7e250-c41e-4d35-a96e-000000008845',
      clientLabel: 'local#loc_att_1',
      conversationId: conversationId,
      senderId: currentUserId,
      senderName: currentDisplayName,
      senderUsername: currentUsername,
      senderAvatar: 'assets/images/avatar.jpg',
      isMe: true,
      kind: ChatMessageKind.attachment,
      attachment: const ChatAttachment(
        assetId: 'pending_upload_arabic_report',
        fileName: 'تقرير تجربة.jpeg',
        mimeType: 'image/jpeg',
        sizeBytes: 57700,
        uploadProgress: 0.48,
        uploadState: ChatUploadState.uploading,
      ),
      status: ChatMessageStatus.pending,
      seqId: null,
      createdAt: now.subtract(const Duration(seconds: 10)),
    );

    return [
      professorMessage,
      readOutgoing,
      shortIncoming,
      deliveredReplyWithAsset,
      sentOutgoing,
      incomingVoice,
      outgoingVoiceRead,
      deletedOutgoing,
      incomingReply,
      pendingOutgoing,
      failedOutgoing,
      uploadingAttachment,
      failedUploadAttachment,
      uploadingArabicAttachment,
    ];
  }
}