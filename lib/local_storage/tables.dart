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
  status TEXT NOT NULL,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL,
  FOREIGN KEY (conversation_id) REFERENCES conversations(id) ON DELETE CASCADE
)
''';

  static const String assetCache = '''
CREATE TABLE asset_cache (
  asset_id TEXT PRIMARY KEY,
  file_name TEXT,
  mime_type TEXT,
  size_bytes INTEGER,
  local_path TEXT UNIQUE,
  download_state TEXT NOT NULL,
  fetched_at TEXT
)
''';

  static const String indexMessagesConvSeq = '''
CREATE INDEX idx_messages_conv_seq ON messages(conversation_id, seq_id)
''';

  static const String messageReceipts = '''
CREATE TABLE message_receipts (
  conversation_id TEXT NOT NULL,
  seq_id INTEGER NOT NULL,
  user_id TEXT NOT NULL,
  delivered_at TEXT,
  read_at TEXT,
  PRIMARY KEY (conversation_id, seq_id, user_id),
  FOREIGN KEY (conversation_id) REFERENCES conversations(id) ON DELETE CASCADE
)
''';

  static const String attachmentUploadOutbox = '''
CREATE TABLE attachment_upload_outbox (
  local_id TEXT PRIMARY KEY,
  conversation_id TEXT NOT NULL,
  file_path TEXT NOT NULL,
  file_name TEXT NOT NULL,
  mime_type TEXT NOT NULL,
  size_bytes INTEGER NOT NULL,
  asset_id TEXT,
  state TEXT NOT NULL,
  retry_count INTEGER NOT NULL DEFAULT 0,
  last_error TEXT,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL,
  FOREIGN KEY (conversation_id) REFERENCES conversations(id) ON DELETE CASCADE
)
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

  static const List<String> createStatements = [
    users,
    conversations,
    conversationMembers,
    messages,
    assetCache,
    indexMessagesConvSeq,
    messageReceipts,
    attachmentUploadOutbox,
    workspaceAssetCache,
    indexWorkspaceAssetsExpiry,
  ];
}
