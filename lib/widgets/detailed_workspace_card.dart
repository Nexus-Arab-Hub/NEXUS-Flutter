import 'package:flutter/material.dart';

import '../models/workspace_model.dart';

class DetailedWorkspaceCard extends StatelessWidget {
  final WorkspaceModel workspace;

  const DetailedWorkspaceCard({super.key, required this.workspace});

  IconData _badgeIcon() {
    final text = workspace.badge.text.toLowerCase();

    if (text.contains('exam')) {
      return Icons.school;
    }

    if (text.contains('quiz')) {
      return Icons.quiz;
    }

    if (text.contains('assignment')) {
      return Icons.assignment;
    }

    if (text.contains('task')) {
      return Icons.task_outlined;
    }

    return Icons.access_time;
  }

  @override
  Widget build(BuildContext context) {
    // Badge color now comes purely from the task's status, computed on the
    // frontend — never from the backend/JSON. See getTaskStatusColor().
    final statusColor = getTaskStatusColor(workspace.status);

    return Container(
      margin: const EdgeInsets.only(bottom: 20),
      decoration: BoxDecoration(
        color: const Color(0xFFE2EBF0),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Stack(
            children: [
              ClipRRect(
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(20)),
                child: Image.asset(
                  workspace.imageUrl,
                  height: 130,
                  width: double.infinity,
                  fit: BoxFit.cover,
                ),
              ),
              Positioned(
                top: 12,
                right: 12,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: statusColor.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        _badgeIcon(),
                        size: 14,
                        color: statusColor,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        workspace.badge.text,
                        style: TextStyle(
                          color: statusColor,
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.all(16.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  workspace.title,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF1A1C1E),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  workspace.instructor.name,
                  style: const TextStyle(
                    fontSize: 13,
                    color: Color(0xFF556066),
                  ),
                ),

                // (Footer)
                if (workspace.footer.text.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  _buildFooterWidget(),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFooterWidget() {
    if (workspace.footer.type == 'peers') {
      return Row(
        children: [
          SizedBox(
            width: 50,
            height: 24,
            child: Stack(
              children: const [
                CircleAvatar(
                  radius: 12,
                  backgroundImage:
                      NetworkImage('https://i.pravatar.cc/100?img=11'),
                ),
                Positioned(
                  left: 14,
                  child: CircleAvatar(
                    radius: 12,
                    backgroundImage:
                        NetworkImage('https://i.pravatar.cc/100?img=12'),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 4),
          Text(
            workspace.footer.text,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: Color(0xFF343D46),
            ),
          ),
        ],
      );
    }

    // Reading or Quiz Pill Box
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: const Color(0xFFFFDAD6),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(
              workspace.footer.type == 'reading'
                  ? Icons.menu_book_rounded
                  : Icons.quiz_outlined,
              color: const Color(0xFF7D0418),
              size: 18,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (workspace.footer.type == 'reading')
                  const Text(
                    'Next Reading',
                    style: TextStyle(fontSize: 10, color: Color(0xFF556066)),
                  ),
                Text(
                  workspace.footer.text,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF1A1C1E),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
