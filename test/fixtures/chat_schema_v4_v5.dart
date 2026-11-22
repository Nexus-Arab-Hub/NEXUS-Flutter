import 'package:sqflite/sqflite.dart';

// Frozen SQL from f97d5b4 and its parent. The current create schema
// already includes later migrations and cannot seed older databases.
Future<void> createChatSchemaV4(Database db) async {
  for (final statement in _v4) {
    await db.execute(statement);
  }
}

Future<void> createChatSchemaV5(Database db) async {
  await createChatSchemaV4(db);
  await db.execute('''
CREATE TABLE locally_deleted_messages (
  conversation_id TEXT NOT NULL,
  seq_id INTEGER NOT NULL,
  deleted_at TEXT NOT NULL,
  PRIMARY KEY (conversation_id, seq_id),
  FOREIGN KEY (conversation_id) REFERENCES conversations(id) ON DELETE CASCADE
)
''');
}

const _v4 = [
  '''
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
''',
  '''
CREATE TABLE conversations (
  id TEXT PRIMARY KEY,
  type TEXT NOT NULL,
  title TEXT,
  description TEXT,
  created_at TEXT NOT NULL
)
''',
  '''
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
''',
  '''
CREATE TABLE messages (
  local_id TEXT PRIMARY KEY,
  conversation_id TEXT NOT NULL,
  sender_id TEXT NOT NULL,
  seq_id INTEGER,
  text TEXT,
  asset_id TEXT,
  reply_to_seq_id INTEGER,
  duration_ms INTEGER,
  status TEXT NOT NULL,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL,
  FOREIGN KEY (conversation_id) REFERENCES conversations(id) ON DELETE CASCADE
)
''',
  '''
CREATE TABLE asset_cache (
  asset_id TEXT PRIMARY KEY,
  file_name TEXT,
  mime_type TEXT,
  size_bytes INTEGER,
  local_path TEXT UNIQUE,
  download_state TEXT NOT NULL,
  fetched_at TEXT
)
''',
  '''
CREATE INDEX idx_messages_conv_seq ON messages(conversation_id, seq_id)
''',
  '''
CREATE TABLE workspace_asset_cache (
  workspace_id TEXT NOT NULL,
  asset_id TEXT NOT NULL,
  cached_at TEXT NOT NULL,
  expires_at TEXT NOT NULL,
  PRIMARY KEY (workspace_id, asset_id),
  FOREIGN KEY (asset_id) REFERENCES asset_cache(asset_id) ON DELETE CASCADE
)
''',
  '''
CREATE INDEX idx_workspace_assets_expiry ON workspace_asset_cache(expires_at)
''',
  '''
CREATE TABLE message_receipts (
  conversation_id TEXT NOT NULL,
  seq_id INTEGER NOT NULL,
  user_id TEXT NOT NULL,
  delivered_at TEXT,
  read_at TEXT,
  PRIMARY KEY (conversation_id, seq_id, user_id),
  FOREIGN KEY (conversation_id) REFERENCES conversations(id) ON DELETE CASCADE
)
''',
  '''
CREATE TABLE privacy_settings (
  user_id TEXT PRIMARY KEY,
  avatar_visibility INTEGER NOT NULL DEFAULT 0,
  email_visibility INTEGER NOT NULL DEFAULT 0,
  last_seen_visibility INTEGER NOT NULL DEFAULT 0,
  read_receipts_enabled INTEGER NOT NULL DEFAULT 1,
  find_by_username INTEGER NOT NULL DEFAULT 1,
  cached_at TEXT NOT NULL
)
''',
];
