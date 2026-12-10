// Схема базы Saya (Cloudflare D1 / SQLite). Создаётся сама при первом запросе к серверу.
// Время везде — миллисекунды (Date.now()).
export const SCHEMA = [
  `CREATE TABLE IF NOT EXISTS users (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    tg_id INTEGER UNIQUE,
    name TEXT NOT NULL DEFAULT '',
    bio TEXT NOT NULL DEFAULT '',
    photo TEXT,
    username TEXT UNIQUE COLLATE NOCASE,
    coins INTEGER NOT NULL DEFAULT 0,
    verified INTEGER NOT NULL DEFAULT 0,
    created INTEGER NOT NULL,
    last_seen INTEGER NOT NULL DEFAULT 0,
    p_last_seen TEXT NOT NULL DEFAULT 'all',
    p_messages TEXT NOT NULL DEFAULT 'all',
    p_photo TEXT NOT NULL DEFAULT 'all',
    invite_code TEXT UNIQUE,
    invited_by INTEGER,
    deleted INTEGER NOT NULL DEFAULT 0
  )`,
  `CREATE TABLE IF NOT EXISTS sessions (
    token_hash TEXT PRIMARY KEY,
    user_id INTEGER NOT NULL,
    device TEXT NOT NULL DEFAULT '',
    created INTEGER NOT NULL,
    last_used INTEGER NOT NULL
  )`,
  `CREATE TABLE IF NOT EXISTS login_codes (
    code TEXT PRIMARY KEY,
    created INTEGER NOT NULL,
    user_id INTEGER,
    token TEXT,
    device TEXT NOT NULL DEFAULT ''
  )`,
  `CREATE TABLE IF NOT EXISTS usernames (
    username TEXT PRIMARY KEY COLLATE NOCASE,
    user_id INTEGER NOT NULL,
    active INTEGER NOT NULL DEFAULT 1,
    pos INTEGER NOT NULL DEFAULT 0
  )`,
  `CREATE TABLE IF NOT EXISTS collectibles (
    username TEXT PRIMARY KEY COLLATE NOCASE,
    owner_id INTEGER,
    price INTEGER,
    for_sale INTEGER NOT NULL DEFAULT 1,
    created INTEGER NOT NULL,
    acquired INTEGER
  )`,
  `CREATE TABLE IF NOT EXISTS coin_log (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id INTEGER NOT NULL,
    amount INTEGER NOT NULL,
    reason TEXT NOT NULL,
    at INTEGER NOT NULL
  )`,
  `CREATE TABLE IF NOT EXISTS contacts (
    owner_id INTEGER NOT NULL,
    user_id INTEGER NOT NULL,
    created INTEGER NOT NULL,
    PRIMARY KEY (owner_id, user_id)
  )`,
  `CREATE TABLE IF NOT EXISTS blocks (
    owner_id INTEGER NOT NULL,
    user_id INTEGER NOT NULL,
    PRIMARY KEY (owner_id, user_id)
  )`,
  `CREATE TABLE IF NOT EXISTS chats (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    kind TEXT NOT NULL,
    title TEXT NOT NULL DEFAULT '',
    about TEXT NOT NULL DEFAULT '',
    photo TEXT,
    username TEXT UNIQUE COLLATE NOCASE,
    owner_id INTEGER,
    invite_code TEXT UNIQUE,
    pkey TEXT UNIQUE,
    verified INTEGER NOT NULL DEFAULT 0,
    created INTEGER NOT NULL,
    last_at INTEGER NOT NULL DEFAULT 0
  )`,
  `CREATE TABLE IF NOT EXISTS members (
    chat_id INTEGER NOT NULL,
    user_id INTEGER NOT NULL,
    role TEXT NOT NULL DEFAULT 'member',
    joined INTEGER NOT NULL,
    pinned INTEGER NOT NULL DEFAULT 0,
    muted INTEGER NOT NULL DEFAULT 0,
    archived INTEGER NOT NULL DEFAULT 0,
    hidden INTEGER NOT NULL DEFAULT 0,
    marked INTEGER NOT NULL DEFAULT 0,
    read_up_to INTEGER NOT NULL DEFAULT 0,
    cleared_before INTEGER NOT NULL DEFAULT 0,
    left INTEGER NOT NULL DEFAULT 0,
    PRIMARY KEY (chat_id, user_id)
  )`,
  `CREATE INDEX IF NOT EXISTS members_user ON members(user_id)`,
  `CREATE TABLE IF NOT EXISTS messages (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    chat_id INTEGER NOT NULL,
    sender_id INTEGER NOT NULL,
    kind TEXT NOT NULL DEFAULT 'text',
    text TEXT NOT NULL DEFAULT '',
    media_id TEXT,
    reply_to INTEGER,
    fwd_name TEXT,
    story_id INTEGER,
    at INTEGER NOT NULL,
    updated INTEGER NOT NULL,
    edited INTEGER NOT NULL DEFAULT 0,
    deleted INTEGER NOT NULL DEFAULT 0,
    pinned INTEGER NOT NULL DEFAULT 0
  )`,
  `CREATE INDEX IF NOT EXISTS messages_chat ON messages(chat_id, id)`,
  `CREATE INDEX IF NOT EXISTS messages_upd ON messages(chat_id, updated)`,
  `CREATE TABLE IF NOT EXISTS hidden_msgs (
    msg_id INTEGER NOT NULL,
    user_id INTEGER NOT NULL,
    PRIMARY KEY (msg_id, user_id)
  )`,
  `CREATE TABLE IF NOT EXISTS reactions (
    msg_id INTEGER NOT NULL,
    user_id INTEGER NOT NULL,
    emoji TEXT NOT NULL,
    PRIMARY KEY (msg_id, user_id)
  )`,
  `CREATE TABLE IF NOT EXISTS msg_views (
    msg_id INTEGER NOT NULL,
    user_id INTEGER NOT NULL,
    PRIMARY KEY (msg_id, user_id)
  )`,
  `CREATE TABLE IF NOT EXISTS typing (
    chat_id INTEGER NOT NULL,
    user_id INTEGER NOT NULL,
    at INTEGER NOT NULL,
    PRIMARY KEY (chat_id, user_id)
  )`,
  `CREATE TABLE IF NOT EXISTS media (
    id TEXT PRIMARY KEY,
    owner_id INTEGER NOT NULL,
    mime TEXT NOT NULL,
    w INTEGER NOT NULL DEFAULT 0,
    h INTEGER NOT NULL DEFAULT 0,
    size INTEGER NOT NULL DEFAULT 0,
    data BLOB,
    created INTEGER NOT NULL
  )`,
  `CREATE TABLE IF NOT EXISTS stories (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id INTEGER NOT NULL,
    media_id TEXT,
    text TEXT NOT NULL DEFAULT '',
    bg INTEGER NOT NULL DEFAULT 0,
    privacy TEXT NOT NULL DEFAULT 'all',
    at INTEGER NOT NULL,
    expires INTEGER NOT NULL
  )`,
  `CREATE TABLE IF NOT EXISTS story_views (
    story_id INTEGER NOT NULL,
    user_id INTEGER NOT NULL,
    at INTEGER NOT NULL,
    reaction TEXT,
    PRIMARY KEY (story_id, user_id)
  )`,
  `CREATE TABLE IF NOT EXISTS reports (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    reporter_id INTEGER NOT NULL,
    target TEXT NOT NULL,
    reason TEXT NOT NULL,
    at INTEGER NOT NULL
  )`,
];
