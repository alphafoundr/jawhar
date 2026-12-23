-- The local database at version 8 (app 1.9.0), as shipped. Frozen: migration
-- tests start from it. Statements end with a line holding only a semicolon.
CREATE TABLE profiles (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  avatarIndex INTEGER DEFAULT 0,
  createdAt TEXT NOT NULL,
  ageGroup INTEGER DEFAULT 2,
  encodingSpeed INTEGER DEFAULT 1,
  retentionStrength INTEGER DEFAULT 1,
  learningPreference INTEGER DEFAULT 0,
  dailyTimeMinutes INTEGER DEFAULT 30,
  preferredTimeOfDay INTEGER DEFAULT 0,
  goal INTEGER DEFAULT 0,
  goalDetails TEXT DEFAULT '',
  defaultReciterId INTEGER DEFAULT 7,
  defaultReciterSource INTEGER DEFAULT 0,
  startingPage INTEGER DEFAULT 582,
  startDate TEXT NOT NULL,
  isActive INTEGER DEFAULT 0,
  age INTEGER DEFAULT 25,
  activeDays TEXT DEFAULT '0,1,2,3,4,5,6',
  pacePreference INTEGER DEFAULT 1,
  hifzExperience INTEGER DEFAULT 0,
  birthday TEXT
)
;
CREATE TABLE page_progress (
  pageNumber INTEGER NOT NULL,
  profileId TEXT NOT NULL,
  status INTEGER DEFAULT 0,
  lastReviewedAt TEXT,
  reviewCount INTEGER DEFAULT 0,
  memorizedAt TEXT,
  lastVerseLearned INTEGER,
  totalVersesOnPage INTEGER,
  PRIMARY KEY (pageNumber, profileId),
  FOREIGN KEY (profileId) REFERENCES profiles(id) ON DELETE CASCADE
)
;
CREATE TABLE session_history (
  id TEXT PRIMARY KEY,
  profileId TEXT NOT NULL,
  date TEXT NOT NULL,
  durationMinutes INTEGER DEFAULT 0,
  sabaqCompleted INTEGER DEFAULT 0,
  sabqiCompleted INTEGER DEFAULT 0,
  manzilCompleted INTEGER DEFAULT 0,
  sabaqAssessment INTEGER,
  sabqiAssessment INTEGER,
  manzilAssessment INTEGER,
  sabaqPage INTEGER,
  sabqiPages TEXT DEFAULT '',
  manzilPages TEXT DEFAULT '',
  repCount INTEGER DEFAULT 0,
  FOREIGN KEY (profileId) REFERENCES profiles(id) ON DELETE CASCADE
)
;
CREATE TABLE daily_plans (
  id TEXT PRIMARY KEY,
  profileId TEXT NOT NULL,
  date TEXT NOT NULL,
  sabaqPage INTEGER NOT NULL,
  sabaqLineStart INTEGER DEFAULT 1,
  sabaqLineEnd INTEGER DEFAULT 15,
  sabaqTargetMinutes INTEGER DEFAULT 25,
  sabaqRepetitionTarget INTEGER DEFAULT 10,
  sabqiPages TEXT DEFAULT '',
  sabqiTargetMinutes INTEGER DEFAULT 15,
  manzilJuz INTEGER DEFAULT 30,
  manzilPages TEXT DEFAULT '',
  manzilRotationDay INTEGER DEFAULT 1,
  manzilTargetMinutes INTEGER DEFAULT 15,
  sabaqDoneOffline INTEGER DEFAULT 0,
  sabqiDoneOffline INTEGER DEFAULT 0,
  manzilDoneOffline INTEGER DEFAULT 0,
  isCompleted INTEGER DEFAULT 0,
  isAiGenerated INTEGER DEFAULT 0,
  aiReasoning TEXT,
  sabaqStartVerse INTEGER,
  FOREIGN KEY (profileId) REFERENCES profiles(id) ON DELETE CASCADE
)
;
CREATE TABLE streak_data (
  profileId TEXT PRIMARY KEY,
  totalActiveDays INTEGER DEFAULT 0,
  lastActiveDate TEXT,
  FOREIGN KEY (profileId) REFERENCES profiles(id) ON DELETE CASCADE
)
;
CREATE TABLE manzil_rotation (
  profileId TEXT NOT NULL,
  juzNumber INTEGER NOT NULL,
  isInRotation INTEGER DEFAULT 1,
  currentDay INTEGER DEFAULT 0,
  PRIMARY KEY (profileId, juzNumber),
  FOREIGN KEY (profileId) REFERENCES profiles(id) ON DELETE CASCADE
)
;
CREATE TABLE IF NOT EXISTS sync_outbox (
  seq INTEGER PRIMARY KEY AUTOINCREMENT,
  uid TEXT,
  kind TEXT NOT NULL,
  entity_id TEXT NOT NULL,
  payload TEXT NOT NULL,
  created_at TEXT NOT NULL,
  attempts INTEGER DEFAULT 0,
  status TEXT DEFAULT 'pending',
  last_error TEXT
)
;
CREATE UNIQUE INDEX IF NOT EXISTS idx_sync_outbox_uid_entity
  ON sync_outbox (uid, entity_id)
;
CREATE INDEX IF NOT EXISTS idx_sync_outbox_uid_status
  ON sync_outbox (uid, status, seq)
;
CREATE TABLE IF NOT EXISTS flashcards (
  id TEXT PRIMARY KEY,
  type INTEGER NOT NULL,
  profile_id TEXT NOT NULL,
  verse_key TEXT NOT NULL,
  question_data TEXT DEFAULT '{}',
  answer_data TEXT DEFAULT '{}',
  interval REAL DEFAULT 1.0,
  ease_factor REAL DEFAULT 2.5,
  due_date TEXT NOT NULL,
  last_reviewed_at TEXT,
  review_count INTEGER DEFAULT 0,
  FOREIGN KEY (profile_id) REFERENCES profiles(id) ON DELETE CASCADE
)
;
CREATE TABLE IF NOT EXISTS flashcard_reviews (
  id TEXT PRIMARY KEY,
  card_id TEXT NOT NULL,
  rating INTEGER NOT NULL,
  reviewed_at TEXT NOT NULL,
  FOREIGN KEY (card_id) REFERENCES flashcards(id) ON DELETE CASCADE
)
;
CREATE TABLE IF NOT EXISTS mutashabihat_groups (
  group_id TEXT PRIMARY KEY,
  source_verse_key TEXT NOT NULL,
  source_text TEXT DEFAULT '',
  similar_verses TEXT DEFAULT '[]',
  unique_words TEXT DEFAULT '{}',
  category INTEGER DEFAULT 0,
  difficulty TEXT DEFAULT 'medium',
  needs_context INTEGER DEFAULT 0,
  user_status INTEGER DEFAULT 0
)
;
CREATE TABLE IF NOT EXISTS session_recipes (
  id TEXT PRIMARY KEY,
  planId TEXT NOT NULL,
  phase TEXT NOT NULL,
  stepsJson TEXT DEFAULT '[]',
  estimatedMinutes INTEGER DEFAULT 0,
  tipsJson TEXT DEFAULT '[]',
  FOREIGN KEY (planId) REFERENCES daily_plans(id) ON DELETE CASCADE
)
;
