/// SQLite 建表语句与迁移版本列表。
/// 变更数据结构时必须新增迁移，禁止直接改已发布的版本。

const int schemaVersion = 8;

final List<String> migrationVersions = [
  schemaV1,
  schemaV2,
  schemaV3,
  schemaV4,
  schemaV5,
  schemaV6,
  schemaV7,
  schemaV8
];

const String schemaV1 = '''
CREATE TABLE IF NOT EXISTS word (
  id TEXT PRIMARY KEY,
  headword TEXT NOT NULL,
  normalized TEXT NOT NULL,
  kind TEXT NOT NULL DEFAULT 'word',
  source TEXT NOT NULL DEFAULT 'manual',
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL,
  deleted INTEGER NOT NULL DEFAULT 0
);
CREATE INDEX IF NOT EXISTS idx_word_normalized ON word(normalized);
CREATE INDEX IF NOT EXISTS idx_word_headword ON word(headword);

CREATE TABLE IF NOT EXISTS sense (
  id TEXT PRIMARY KEY,
  word_id TEXT NOT NULL,
  pos TEXT NOT NULL DEFAULT '',
  gloss TEXT NOT NULL DEFAULT '',
  gloss_en TEXT,
  rank INTEGER NOT NULL DEFAULT 0,
  source TEXT NOT NULL DEFAULT 'manual',
  FOREIGN KEY(word_id) REFERENCES word(id) ON DELETE CASCADE
);

CREATE TABLE IF NOT EXISTS pronunciation (
  id TEXT PRIMARY KEY,
  word_id TEXT NOT NULL,
  accent TEXT NOT NULL,
  ipa TEXT,
  audio_url TEXT,
  source TEXT NOT NULL DEFAULT 'dictionary',
  FOREIGN KEY(word_id) REFERENCES word(id) ON DELETE CASCADE
);

CREATE TABLE IF NOT EXISTS note (
  id TEXT PRIMARY KEY,
  word_id TEXT NOT NULL,
  markdown TEXT NOT NULL DEFAULT '',
  updated_at INTEGER NOT NULL,
  FOREIGN KEY(word_id) REFERENCES word(id) ON DELETE CASCADE
);

CREATE TABLE IF NOT EXISTS example (
  id TEXT PRIMARY KEY,
  word_id TEXT NOT NULL,
  en TEXT NOT NULL,
  zh TEXT,
  source TEXT NOT NULL DEFAULT 'manual',
  remark TEXT,
  added_at INTEGER NOT NULL,
  favorite INTEGER NOT NULL DEFAULT 0,
  sort INTEGER NOT NULL DEFAULT 0,
  is_primary INTEGER NOT NULL DEFAULT 0,
  inflected_form TEXT,
  FOREIGN KEY(word_id) REFERENCES word(id) ON DELETE CASCADE
);

CREATE TABLE IF NOT EXISTS word_relation (
  id TEXT PRIMARY KEY,
  from_word_id TEXT NOT NULL,
  to_word_id TEXT NOT NULL,
  type TEXT NOT NULL,
  source TEXT NOT NULL DEFAULT 'manual',
  note TEXT,
  direction TEXT,
  UNIQUE(from_word_id, to_word_id, type)
);

CREATE TABLE IF NOT EXISTS word_family (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  markdown TEXT NOT NULL DEFAULT '',
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL,
  deleted INTEGER NOT NULL DEFAULT 0
);

CREATE TABLE IF NOT EXISTS word_family_member (
  id TEXT PRIMARY KEY,
  family_id TEXT NOT NULL,
  word_id TEXT NOT NULL,
  created_at INTEGER NOT NULL,
  UNIQUE(word_id)
);

CREATE TABLE IF NOT EXISTS usage_note (
  id TEXT PRIMARY KEY,
  scope TEXT NOT NULL,
  word_id TEXT,
  family_id TEXT,
  markdown TEXT NOT NULL DEFAULT '',
  source TEXT NOT NULL DEFAULT 'manual',
  updated_at INTEGER NOT NULL
);
CREATE UNIQUE INDEX IF NOT EXISTS idx_usage_word ON usage_note(word_id) WHERE scope = 'word';
CREATE UNIQUE INDEX IF NOT EXISTS idx_usage_family ON usage_note(family_id) WHERE scope = 'family';

CREATE TABLE IF NOT EXISTS wordbook (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  description TEXT,
  source TEXT NOT NULL DEFAULT 'builtin'
);

CREATE TABLE IF NOT EXISTS unit (
  id TEXT PRIMARY KEY,
  wordbook_id TEXT NOT NULL,
  name TEXT NOT NULL,
  sort INTEGER NOT NULL DEFAULT 0
);

CREATE TABLE IF NOT EXISTS wordbook_entry (
  id TEXT PRIMARY KEY,
  wordbook_id TEXT NOT NULL,
  unit_id TEXT,
  word_id TEXT NOT NULL,
  sort INTEGER NOT NULL DEFAULT 0,
  original_order INTEGER
);
CREATE INDEX IF NOT EXISTS idx_wbentry_word ON wordbook_entry(word_id);

CREATE TABLE IF NOT EXISTS tag (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL UNIQUE,
  color INTEGER
);

CREATE TABLE IF NOT EXISTS word_tag (
  word_id TEXT NOT NULL,
  tag_id TEXT NOT NULL,
  PRIMARY KEY(word_id, tag_id)
);

CREATE TABLE IF NOT EXISTS study_card (
  id TEXT PRIMARY KEY,
  word_id TEXT NOT NULL UNIQUE,
  state TEXT NOT NULL DEFAULT 'new',
  srs_data TEXT,
  due_at INTEGER,
  last_reviewed_at INTEGER,
  lapses INTEGER NOT NULL DEFAULT 0
);

CREATE TABLE IF NOT EXISTS daily_task (
  id TEXT PRIMARY KEY,
  date TEXT NOT NULL,
  word_id TEXT NOT NULL,
  kind TEXT NOT NULL,
  state TEXT NOT NULL DEFAULT 'pending',
  sort INTEGER NOT NULL DEFAULT 0,
  UNIQUE(date, word_id, kind)
);

CREATE TABLE IF NOT EXISTS review_event (
  id TEXT PRIMARY KEY,
  word_id TEXT NOT NULL,
  reviewed_at INTEGER NOT NULL,
  mode TEXT NOT NULL,
  rating TEXT NOT NULL,
  is_first_learning INTEGER NOT NULL DEFAULT 0,
  prev_state TEXT,
  next_state TEXT,
  next_due_at INTEGER
);
CREATE INDEX IF NOT EXISTS idx_review_word_time ON review_event(word_id, reviewed_at);

CREATE TABLE IF NOT EXISTS quiz_session (
  id TEXT PRIMARY KEY,
  started_at INTEGER NOT NULL,
  finished_at INTEGER,
  scope TEXT NOT NULL DEFAULT '',
  total INTEGER NOT NULL DEFAULT 0,
  correct INTEGER NOT NULL DEFAULT 0
);

CREATE TABLE IF NOT EXISTS quiz_attempt (
  id TEXT PRIMARY KEY,
  session_id TEXT NOT NULL,
  word_id TEXT NOT NULL,
  options_json TEXT NOT NULL,
  selected_id TEXT,
  correct_id TEXT NOT NULL,
  is_correct INTEGER NOT NULL DEFAULT 0,
  answered_at INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS user_settings (
  key TEXT PRIMARY KEY,
  value TEXT
);

CREATE TABLE IF NOT EXISTS sync_operation (
  id TEXT PRIMARY KEY,
  entity TEXT NOT NULL,
  entity_id TEXT NOT NULL,
  op TEXT NOT NULL,
  base_version INTEGER NOT NULL DEFAULT 0,
  timestamp INTEGER NOT NULL,
  device_id TEXT NOT NULL,
  payload TEXT
);

CREATE TABLE IF NOT EXISTS applied_op (
  id TEXT PRIMARY KEY,
  applied_at INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS sync_conflict (
  id TEXT PRIMARY KEY,
  entity TEXT NOT NULL,
  entity_id TEXT NOT NULL,
  local_json TEXT,
  remote_json TEXT,
  created_at INTEGER NOT NULL,
  resolved INTEGER NOT NULL DEFAULT 0
);
''';

// Additive migration: existing vocabulary and Markdown remain untouched.
const String schemaV2 = '''
CREATE TABLE IF NOT EXISTS article (
  id TEXT PRIMARY KEY,
  title TEXT NOT NULL,
  body TEXT NOT NULL DEFAULT '',
  draft INTEGER NOT NULL DEFAULT 1,
  revision INTEGER NOT NULL DEFAULT 1,
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL,
  deleted INTEGER NOT NULL DEFAULT 0
);
CREATE INDEX IF NOT EXISTS idx_article_updated ON article(deleted, updated_at DESC);
''';

// Relationships are additive; original word/note content is not transformed.
const String schemaV3 = """
CREATE TABLE article_word (
 id TEXT PRIMARY KEY, article_id TEXT NOT NULL, word_id TEXT NOT NULL,
 UNIQUE(article_id,word_id),
 FOREIGN KEY(article_id) REFERENCES article(id) ON DELETE CASCADE,
 FOREIGN KEY(word_id) REFERENCES word(id) ON DELETE CASCADE
);
CREATE TABLE article_anchor (
 id TEXT PRIMARY KEY, article_id TEXT NOT NULL, word_id TEXT NOT NULL,
 start_pos INTEGER NOT NULL, end_pos INTEGER NOT NULL, text TEXT NOT NULL,
 revision INTEGER NOT NULL, status TEXT NOT NULL DEFAULT 'active',
 FOREIGN KEY(article_id,word_id) REFERENCES article_word(article_id,word_id) ON DELETE CASCADE
);
CREATE INDEX idx_article_anchor ON article_anchor(article_id,status,start_pos);
CREATE TABLE article_wordbook (
 article_id TEXT NOT NULL, wordbook_id TEXT NOT NULL, PRIMARY KEY(article_id,wordbook_id),
 FOREIGN KEY(article_id) REFERENCES article(id) ON DELETE CASCADE,
 FOREIGN KEY(wordbook_id) REFERENCES wordbook(id) ON DELETE CASCADE
);
CREATE TABLE article_scene (
 article_id TEXT NOT NULL, tag_id TEXT NOT NULL, PRIMARY KEY(article_id,tag_id),
 FOREIGN KEY(article_id) REFERENCES article(id) ON DELETE CASCADE,
 FOREIGN KEY(tag_id) REFERENCES tag(id) ON DELETE CASCADE
);
CREATE TABLE usage_item (
 id TEXT PRIMARY KEY, scope TEXT NOT NULL, owner_id TEXT NOT NULL,
 start_pos INTEGER NOT NULL, end_pos INTEGER NOT NULL, text TEXT NOT NULL,
 status TEXT NOT NULL DEFAULT 'active'
);
CREATE INDEX idx_usage_owner ON usage_item(scope,owner_id,status);
CREATE TABLE usage_article_source (
 id TEXT PRIMARY KEY, usage_id TEXT NOT NULL, article_id TEXT NOT NULL, word_id TEXT NOT NULL, anchor_id TEXT,
 source_start INTEGER, source_end INTEGER, source_text TEXT, source_revision INTEGER, source_status TEXT,
 UNIQUE(usage_id,article_id,word_id),
 FOREIGN KEY(usage_id) REFERENCES usage_item(id) ON DELETE CASCADE,
 FOREIGN KEY(article_id,word_id) REFERENCES article_word(article_id,word_id) ON DELETE CASCADE,
 FOREIGN KEY(anchor_id) REFERENCES article_anchor(id) ON DELETE SET NULL
);
""";

const String schemaV4 = """
CREATE TABLE article_format (
 id TEXT PRIMARY KEY, article_id TEXT NOT NULL,
 start_pos INTEGER NOT NULL, end_pos INTEGER NOT NULL, text TEXT NOT NULL,
 kind TEXT NOT NULL, value TEXT NOT NULL DEFAULT '1', status TEXT NOT NULL DEFAULT 'active',
 FOREIGN KEY(article_id) REFERENCES article(id) ON DELETE CASCADE
);
CREATE INDEX idx_article_format ON article_format(article_id,status,start_pos);
""";

const String schemaV5 = """
CREATE INDEX idx_sense_word_source ON sense(word_id,source,rank);
CREATE VIEW effective_sense AS SELECT s.* FROM sense s
WHERE s.source=(SELECT p.source FROM sense p WHERE p.word_id=s.word_id
ORDER BY CASE WHEN p.source='manual' AND (trim(p.gloss)<>'' OR coalesce(trim(p.gloss_en),'')<>'') THEN 1000 WHEN p.source LIKE 'book6:%' THEN 600 WHEN p.source LIKE 'book:%' THEN 400 WHEN p.source='dictionary' THEN 200 ELSE 100 END DESC,p.rank,p.source,p.id LIMIT 1)
AND s.id=(SELECT d.id FROM sense d WHERE d.word_id=s.word_id AND d.source=s.source AND d.pos=s.pos AND d.gloss=s.gloss AND coalesce(d.gloss_en,'')=coalesce(s.gloss_en,'') ORDER BY d.rank,d.id LIMIT 1);
""";

// Source preferences are additive. Existing definitions and notes remain intact.
const String schemaV6 = """
CREATE TABLE meaning_preference(word_id TEXT PRIMARY KEY, source TEXT NOT NULL, FOREIGN KEY(word_id) REFERENCES word(id) ON DELETE CASCADE);
CREATE TABLE meaning_source_priority(source TEXT PRIMARY KEY, priority INTEGER NOT NULL);
INSERT INTO meaning_source_priority VALUES ('manual',1000),('book6',600),('book',400),('dictionary',200),('ai',100);
DROP VIEW effective_sense;
CREATE VIEW effective_sense AS SELECT s.* FROM sense s
WHERE s.source=(SELECT p.source FROM sense p WHERE p.word_id=s.word_id
ORDER BY CASE WHEN EXISTS(SELECT 1 FROM meaning_preference m WHERE m.word_id=p.word_id AND m.source=p.source) THEN 1 ELSE 0 END DESC,
CASE WHEN trim(p.gloss)='' AND coalesce(trim(p.gloss_en),'')='' THEN -1 ELSE coalesce((SELECT priority FROM meaning_source_priority WHERE source=CASE WHEN p.source LIKE 'book6:%' THEN 'book6' WHEN p.source LIKE 'book:%' THEN 'book' ELSE p.source END),CASE WHEN p.source='manual' THEN 1000 WHEN p.source LIKE 'book6:%' THEN 600 WHEN p.source LIKE 'book:%' THEN 400 WHEN p.source='dictionary' THEN 200 ELSE 100 END) END DESC,p.rank,p.source,p.id LIMIT 1)
AND s.id=(SELECT d.id FROM sense d WHERE d.word_id=s.word_id AND d.source=s.source AND d.pos=s.pos AND d.gloss=s.gloss AND coalesce(d.gloss_en,'')=coalesce(s.gloss_en,'') ORDER BY d.rank,d.id LIMIT 1);
""";

// Folder organization and explicit word-to-usage links preserve existing data.
const String schemaV7 = """
CREATE TABLE catalog_folder (
 id TEXT PRIMARY KEY, kind TEXT NOT NULL CHECK(kind IN ('book','scene')),
 name TEXT NOT NULL COLLATE NOCASE, created_at INTEGER NOT NULL,
 UNIQUE(kind,name)
);
CREATE TABLE catalog_folder_book (
 wordbook_id TEXT PRIMARY KEY, folder_id TEXT NOT NULL,
 FOREIGN KEY(wordbook_id) REFERENCES wordbook(id) ON DELETE CASCADE,
 FOREIGN KEY(folder_id) REFERENCES catalog_folder(id) ON DELETE CASCADE
);
CREATE TABLE catalog_folder_scene (
 tag_id TEXT PRIMARY KEY, folder_id TEXT NOT NULL,
 FOREIGN KEY(tag_id) REFERENCES tag(id) ON DELETE CASCADE,
 FOREIGN KEY(folder_id) REFERENCES catalog_folder(id) ON DELETE CASCADE
);
CREATE TABLE usage_word_link (
 usage_id TEXT NOT NULL, word_id TEXT NOT NULL, owner_word_id TEXT NOT NULL,
 created_at INTEGER NOT NULL, PRIMARY KEY(usage_id,word_id),
 FOREIGN KEY(usage_id) REFERENCES usage_item(id) ON DELETE CASCADE,
 FOREIGN KEY(word_id) REFERENCES word(id) ON DELETE CASCADE,
 FOREIGN KEY(owner_word_id) REFERENCES word(id) ON DELETE CASCADE
);
CREATE INDEX idx_usage_word_target ON usage_word_link(word_id);
""";

const String schemaV8 = """
CREATE TABLE article_comment (
 id TEXT PRIMARY KEY, article_id TEXT NOT NULL, start_pos INTEGER NOT NULL,
 end_pos INTEGER NOT NULL, text TEXT NOT NULL, content TEXT NOT NULL,
 status TEXT NOT NULL DEFAULT 'active', created_at INTEGER NOT NULL,
 FOREIGN KEY(article_id) REFERENCES article(id) ON DELETE CASCADE
);
CREATE INDEX idx_article_comment ON article_comment(article_id,status,start_pos);
""";
