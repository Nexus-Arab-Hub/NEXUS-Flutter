class Tables {
  Tables._();

  static const String users = '''
CREATE TABLE users (
  id TEXT PRIMARY KEY,
  username TEXT,
  display_name TEXT,
  phone TEXT,
  email TEXT,
  profile_image_id TEXT,
  bio TEXT,
  bio_status TEXT,
  account_badge TEXT,
  friends_count INTEGER,
  followers_count INTEGER,
  following_count INTEGER,
  posts_count INTEGER,
  birth_date TEXT,
  created_at TEXT,
  updated_at TEXT,
  fetched_at TEXT NOT NULL
)
''';

  static const String conversations = '''
CREATE TABLE conversations (
  id TEXT PRIMARY KEY,
  type TEXT NOT NULL,
  title TEXT,
  description TEXT,
  created_at TEXT NOT NULL
)
''';

  static const String conversationMembers = '''
CREATE TABLE conversation_members (
  conversation_id TEXT NOT NULL,
  user_id TEXT NOT NULL,
  role TEXT NOT NULL,
  joined_at TEXT NOT NULL,
  last_read_seq_id INTEGER NOT NULL DEFAULT 0,
  last_synced_seq_id INTEGER NOT NULL DEFAULT 0,
  PRIMARY KEY (conversation_id, user_id),
  FOREIGN KEY (conversation_id) REFERENCES conversations(id) ON DELETE CASCADE
)
''';

  static const String messages = '''
CREATE TABLE messages (
  local_id TEXT PRIMARY KEY,
  conversation_id TEXT NOT NULL,
  sender_id TEXT NOT NULL,
  seq_id INTEGER,
  text TEXT,
  asset_id TEXT,
  reply_to_seq_id INTEGER,
  duration_ms INTEGER,
  voice_waveform BLOB,
  is_forwarded INTEGER NOT NULL DEFAULT 0,
  is_edited INTEGER NOT NULL DEFAULT 0,
  status TEXT NOT NULL,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL,
  FOREIGN KEY (conversation_id) REFERENCES conversations(id) ON DELETE CASCADE
)
''';

  static const String assetCache = '''
CREATE TABLE asset_cache (
  asset_id TEXT PRIMARY KEY,
  pixel_width INTEGER,
  pixel_height INTEGER,
  file_name TEXT,
  mime_type TEXT,
  size_bytes INTEGER,
  local_path TEXT UNIQUE,
  download_state TEXT NOT NULL,
  fetched_at TEXT
)
''';

  static const String indexSearchTime =
      'CREATE INDEX IF NOT EXISTS idx_messages_search_time ON messages(created_at, local_id)';
  static const String indexSearchChatTime =
      'CREATE INDEX IF NOT EXISTS idx_messages_search_chat_time ON messages(conversation_id, created_at, local_id)';

  static const String indexMessagesConvSeq = '''
CREATE INDEX idx_messages_conv_seq ON messages(conversation_id, seq_id)
''';

  /// Reconnect outbox (getAllPendingMessages): PENDING rows of one sender
  /// across all conversations, oldest first. Without it every flush scans
  /// the whole messages table.
  static const String indexMessagesPending = '''
CREATE INDEX IF NOT EXISTS idx_messages_pending
ON messages(status, sender_id, created_at)
''';

  static const String workspaceAssetCache = '''
CREATE TABLE workspace_asset_cache (
  workspace_id TEXT NOT NULL,
  asset_id TEXT NOT NULL,
  cached_at TEXT NOT NULL,
  expires_at TEXT NOT NULL,
  PRIMARY KEY (workspace_id, asset_id),
  FOREIGN KEY (asset_id) REFERENCES asset_cache(asset_id) ON DELETE CASCADE
)
''';

  static const String indexWorkspaceAssetsExpiry = '''
CREATE INDEX idx_workspace_assets_expiry ON workspace_asset_cache(expires_at)
''';

  /// Per-member delivery/read receipts.
  ///
  /// The backend represents delivery/read state as PER-MEMBER cursors:
  /// MESSAGE_DELIVERED.sender_id is the member who persisted the message,
  /// MESSAGE_READ.sender_id is the member who advanced their read cursor.
  /// A single status column cannot represent that for group conversations,
  /// so each frame rows (conversation_id, seq_id, user_id) is recorded here.
  /// Rows are only stored for messages the CURRENT user sent — that is the
  /// only place the UI derives a display status from receipts.
  ///
  /// The backend sends no receipt times, only positions. *_inferred = 1: the
  /// time is not when it happened but when this phone found out (a sync
  /// after being offline, or a read with no delivery receipt before it).
  static const String messageReceipts = '''
CREATE TABLE message_receipts (
  conversation_id TEXT NOT NULL,
  seq_id INTEGER NOT NULL,
  user_id TEXT NOT NULL,
  delivered_at TEXT,
  read_at TEXT,
  delivered_inferred INTEGER NOT NULL DEFAULT 0,
  read_inferred INTEGER NOT NULL DEFAULT 0,
  PRIMARY KEY (conversation_id, seq_id, user_id),
  FOREIGN KEY (conversation_id) REFERENCES conversations(id) ON DELETE CASCADE
)
''';

  static const String privacySettings = '''
CREATE TABLE privacy_settings (
  user_id TEXT PRIMARY KEY,
  avatar_visibility INTEGER NOT NULL DEFAULT 0,
  email_visibility INTEGER NOT NULL DEFAULT 0,
  last_seen_visibility INTEGER NOT NULL DEFAULT 0,
  read_receipts_enabled INTEGER NOT NULL DEFAULT 1,
  find_by_username INTEGER NOT NULL DEFAULT 1,
  cached_at TEXT NOT NULL
)
''';

  /// "Delete for me": messages the signed-in user removed from THEIR OWN
  /// history only.
  ///
  /// This is deliberately NOT the DELETED status on `messages` (that status
  /// is the server-authoritative "deleted for everyone" tombstone, which
  /// clears content and is applied from MESSAGE_DELETED / deleted_seq_ids).
  /// A local hide is a separate fact: the canonical message row is kept
  /// untouched, so sync de-duplication, receipts, reply quotes and attachment
  /// references keep working, and a re-delivered copy of the message can
  /// never resurface — every visible-history query excludes these keys.
  ///
  /// Keyed by the server identity (conversation_id, seq_id). The database
  /// file itself is per account (`nexus_chat_$userId.db`), so hidden messages
  /// are inherently isolated between accounts.
  static const String locallyDeletedMessages = '''
CREATE TABLE locally_deleted_messages (
  conversation_id TEXT NOT NULL,
  seq_id INTEGER NOT NULL,
  deleted_at TEXT NOT NULL,
  PRIMARY KEY (conversation_id, seq_id),
  FOREIGN KEY (conversation_id) REFERENCES conversations(id) ON DELETE CASCADE
)
''';

  /// Emoji reactions (backend MESSAGE_REACTION / BATCH_PUSH `reactions`).
  /// One row per (message, member, emoji): a member may add several
  /// different emojis to one message. Keyed by the server identity of the
  /// message, so only sent messages (with a seq_id) can carry reactions.
  static const String messageReactions = '''
CREATE TABLE message_reactions (
  conversation_id TEXT NOT NULL,
  seq_id INTEGER NOT NULL,
  user_id TEXT NOT NULL,
  emoji TEXT NOT NULL,
  created_at TEXT NOT NULL,
  PRIMARY KEY (conversation_id, seq_id, user_id, emoji),
  FOREIGN KEY (conversation_id) REFERENCES conversations(id) ON DELETE CASCADE
)
''';

  /// Last good answers of a few read-only API requests (workspaces, their
  /// tasks, announcements, roles, the user's own submissions), so Home and
  /// the Workspaces tab still show something offline. Per account, like
  /// the rest of this database; only read when the network fails.
  static const String apiCache = '''
CREATE TABLE api_cache (
  cache_key TEXT PRIMARY KEY,
  body TEXT NOT NULL,
  stored_at INTEGER NOT NULL
)
''';

  static const List<String> createStatements = [
    users,
    conversations,
    conversationMembers,
    messages,
    assetCache,
    indexMessagesConvSeq,
    indexSearchTime,
    indexSearchChatTime,
    workspaceAssetCache,
    indexWorkspaceAssetsExpiry,
    messageReceipts,
    privacySettings,
    locallyDeletedMessages,
    indexMessagesPending,
    messageReactions,
    apiCache,
  ];
}
