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
}