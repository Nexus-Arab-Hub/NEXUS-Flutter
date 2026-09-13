class ConversationRow {
  final String id;
  final String type;
  final String? title;
  final String? description;
  final String createdAt;

  const ConversationRow({
    required this.id,
    required this.type,
    this.title,
    this.description,
    required this.createdAt,
  });

  Map<String, Object?> toMap() => {
        'id': id,
        'type': type,
        'title': title,
        'description': description,
        'created_at': createdAt,
      };

  factory ConversationRow.fromMap(Map<String, Object?> map) => ConversationRow(
        id: map['id'] as String,
        type: map['type'] as String,
        title: map['title'] as String?,
        description: map['description'] as String?,
        createdAt: map['created_at'] as String,
      );
}
