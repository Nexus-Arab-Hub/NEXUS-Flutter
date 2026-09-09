import 'package:flutter/material.dart';

import '../models/chat_models.dart';
import '../services/chat_service.dart';
import '../widgets/chat_list_item.dart';
import 'profile_screen.dart';
import 'chat_detail_screen.dart';
import 'new_conversation.dart';

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key});

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final ChatService _service = LocalChatService();
  late Future<ChatData> _chatDataFuture;

  int _selectedFilter = 0;
  final List<String> _filters = ['All', 'Unread', 'Group'];

  final TextEditingController _searchController = TextEditingController();
  String _searchText = '';

  @override
  void initState() {
    super.initState();
    _chatDataFuture = _service.fetchChats();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _retryLoad() {
    setState(() {
      _chatDataFuture = _service.fetchChats();
    });
  }

  void _openChatDetails(ChatConversation chat) {
    // ignore: avoid_print
    print('Tapped chat: ${chat.name}'); // temporary debug
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => ChatDetailScreen(chat: chat),
      ),
    );
  }

  void _openNewConversation() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => const NewConversationScreen(),
      ),
    );
  }

  List<ChatConversation> _applyFilters(List<ChatConversation> all) {
    var result = all;

    if (_searchText.isNotEmpty) {
      result = result
          .where((c) =>
              c.name.toLowerCase().contains(_searchText.toLowerCase()) ||
              c.lastMessage.toLowerCase().contains(_searchText.toLowerCase()))
          .toList();
    }

    if (_selectedFilter == 1) {
      result = result.where((c) => c.hasUnread).toList();
    } else if (_selectedFilter == 2) {
      result = result.where((c) => c.type == ChatType.group).toList();
    }

    return result;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFFAF9FC),
      appBar: AppBar(
        backgroundColor: const Color(0xFFFAF9FC),
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: Padding(
          padding: const EdgeInsets.only(left: 16.0, top: 12, bottom: 12),
          child: Image.asset('assets/images/logo.jpeg', fit: BoxFit.contain),
        ),
        title: const Text(
          'Chat',
          style: TextStyle(
            color: Color(0xFF1A1C1E),
            fontWeight: FontWeight.w600,
            fontSize: 18,
          ),
        ),
        centerTitle: true,
        actions: [
          IconButton(
            icon: const Icon(
              Icons.notifications_none_rounded,
              color: Color(0xFF1A1C1E),
            ),
            onPressed: () {},
          ),
          Padding(
            padding: const EdgeInsets.only(right: 16.0, left: 4.0),
            child: ClipOval(
              child: InkWell(
                onTap: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => const ProfileScreen(),
                    ),
                  );
                },
                child: const CircleAvatar(
                  radius: 18,
                  backgroundImage: AssetImage('assets/images/avatar.jpg'),
                ),
              ),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          const SizedBox(height: 8),

          // Search bar
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                color: const Color(0xFFD8E4EB),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.search_rounded,
                    size: 20,
                    color: Color(0xFF556066),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _searchController,
                      onChanged: (value) =>
                          setState(() => _searchText = value),
                      decoration: const InputDecoration(
                        hintText: 'Search conversations...',
                        hintStyle: TextStyle(
                          color: Color(0xFF838786),
                          fontSize: 13,
                        ),
                        border: InputBorder.none,
                        isDense: true,
                        contentPadding: EdgeInsets.symmetric(vertical: 12),
                      ),
                    ),
                  ),
                  const Icon(
                    Icons.tune_rounded,
                    size: 18,
                    color: Color(0xFF556066),
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 12),

          // Filter chips: All / Unread / Group
          SizedBox(
            height: 34,
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 20),
              itemCount: _filters.length,
              itemBuilder: (context, index) {
                final isSelected = _selectedFilter == index;
                return GestureDetector(
                  onTap: () => setState(() => _selectedFilter = index),
                  child: Container(
                    margin: const EdgeInsets.only(right: 80),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 6,
                    ),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: isSelected
                          ? const Color(0xFF7D0418)
                          : const Color(0xFFD8E4EB),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      _filters[index],
                      style: TextStyle(
                        color: isSelected
                            ? Colors.white
                            : const Color.fromARGB(255, 81, 83, 82),
                        fontWeight:
                            isSelected ? FontWeight.bold : FontWeight.w500,
                        fontSize: 14,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 8),

          Expanded(
            child: FutureBuilder<ChatData>(
              future: _chatDataFuture,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(
                    child: CircularProgressIndicator(
                      color: Color(0xFF7D0418),
                    ),
                  );
                }

                if (snapshot.hasError) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 32),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.wifi_off_rounded,
                            size: 40,
                            color: Color(0xFF8C706F),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            snapshot.error is ChatServiceException
                                ? (snapshot.error as ChatServiceException)
                                    .message
                                : 'Something went wrong.',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 13,
                              color: Color(0xFF556066),
                            ),
                          ),
                          const SizedBox(height: 16),
                          ElevatedButton(
                            onPressed: _retryLoad,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF7D0418),
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(20),
                              ),
                            ),
                            child: const Text('Retry'),
                          ),
                        ],
                      ),
                    ),
                  );
                }

                final all = snapshot.data?.conversations ?? [];

                final filtered = _applyFilters(all)
                  ..sort((a, b) => b.timestamp.compareTo(a.timestamp));

                if (filtered.isEmpty) {
                  return const Center(
                    child: Text(
                      'No conversations found.',
                      style: TextStyle(color: Color(0xFF838786)),
                    ),
                  );
                }

                return ListView(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 8,
                  ),
                  children: filtered
                      .map(
                        (c) => ChatListItem(
                          chat: c,
                          onTap: () => _openChatDetails(c),
                        ),
                      )
                      .toList(),
                );
              },
            ),
          ),
        ],
      ),
      floatingActionButton: Tooltip(
        message: 'New Conversation',
        preferBelow: false,
        child: FloatingActionButton(
          onPressed: _openNewConversation,
          backgroundColor: const Color(0xFF7D0418),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          child: const Icon(
            Icons.add_comment_rounded,
            color: Colors.white,
          ),
        ),
      ),
    );
  }
}