// Saya — сервер мессенджера (Cloudflare Worker + D1). Один файл для вставки в редактор Cloudflare.
// Привязки: D1 → переменная DB (база saya). Секреты: TG_BOT_TOKEN, SETUP_KEY. Переменная: OWNER_TG_ID=6254951831.
// Схема базы Saya (Cloudflare D1 / SQLite). Создаётся сама при первом запросе к серверу.
// Время везде — миллисекунды (Date.now()).
const SCHEMA = [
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

// Сервер мессенджера Saya — Cloudflare Worker + D1.
// Вход через Telegram-бота, профили, имена пользователей (в т.ч. коллекционные),
// личные чаты, группы, каналы, «Избранное», сообщения, реакции, истории, приглашения.

const MIN_UNAME = 5, MAX_UNAME = 32;
const ONLINE_MS = 60_000;
const STORY_TTL = 24 * 3600_000;
const REACTIONS = ['❤️', '👍', '🔥', '😂', '😮', '😢', '🎉', '🙏', '👏', '🤝', '💯', '😍'];
const RESERVED = new Set(['saya', 'admin', 'support', 'settings', 'telegram', 'official', 'help', 'security', 'system', 'root', 'null', 'undefined']);

let schemaReady = false;

// ───────── утилиты ─────────
const now = () => Date.now();
const json = (data, status = 200, extra = {}) => new Response(JSON.stringify(data), {
  status, headers: { 'content-type': 'application/json; charset=utf-8', 'access-control-allow-origin': '*', ...extra },
});
class HttpError extends Error { constructor(status, msg) { super(msg); this.status = status; } }
const fail = (status, msg) => { throw new HttpError(status, msg); };

function rnd(n = 16) {
  const a = new Uint8Array(n); crypto.getRandomValues(a);
  return [...a].map(b => b.toString(16).padStart(2, '0')).join('');
}
function code(n = 8) {
  const abc = 'abcdefghijkmnpqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  const a = new Uint8Array(n); crypto.getRandomValues(a);
  return [...a].map(b => abc[b % abc.length]).join('');
}
async function sha(s) {
  const d = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(s));
  return [...new Uint8Array(d)].map(b => b.toString(16).padStart(2, '0')).join('');
}
const clean = (s, max = 4096) => String(s ?? '').replace(/\u0000/g, '').trim().slice(0, max);
const int = v => { const n = Number(v); return Number.isFinite(n) ? Math.trunc(n) : 0; };
const validUname = u => /^[a-zA-Z][a-zA-Z0-9_]*$/.test(u) && !/__/.test(u) && !u.endsWith('_');

// ───────── база ─────────
async function ensureSchema(db) {
  if (schemaReady) return;
  await db.batch(SCHEMA.map(s => db.prepare(s)));
  schemaReady = true;
}
const one = (db, sql, ...a) => db.prepare(sql).bind(...a).first();
const all = async (db, sql, ...a) => (await db.prepare(sql).bind(...a).all()).results || [];
const run = (db, sql, ...a) => db.prepare(sql).bind(...a).run();
async function insert(db, sql, ...a) {
  const r = await db.prepare(sql).bind(...a).run();
  return r.meta?.last_row_id ?? r.lastRowId;
}

// ───────── представления ─────────
function mediaUrl(id) { return id ? `/m/${id}` : null; }

function isOwner(env, u) { return u && String(u.tg_id) === String(env.OWNER_TG_ID || '6254951831'); }

async function canSeeLastSeen(db, viewer, u) {
  if (u.p_last_seen === 'all' || viewer.id === u.id) return true;
  if (u.p_last_seen === 'nobody') return false;
  return !!(await one(db, 'SELECT 1 FROM contacts WHERE owner_id=? AND user_id=?', u.id, viewer.id));
}

async function userCard(db, viewer, u, full = false) {
  if (!u) return null;
  if (u.deleted) return { id: u.id, name: 'Удалённый аккаунт', deleted: true, photo: null, username: null };
  const seen = await canSeeLastSeen(db, viewer, u);
  const online = now() - u.last_seen < ONLINE_MS;
  const c = {
    id: u.id, name: u.name || 'Пользователь', username: u.username || null,
    photo: u.photo ? mediaUrl(u.photo) : null,
    online: seen ? online : false,
    last_seen: seen ? u.last_seen : null,
    seen_recently: !seen && now() - u.last_seen < 3 * 24 * 3600_000,
    verified: !!u.verified,
  };
  if (full) {
    c.bio = u.bio || '';
    const extra = await all(db, 'SELECT username FROM usernames WHERE user_id=? AND active=1 ORDER BY pos, username', u.id);
    c.usernames = [u.username, ...extra.map(x => x.username)].filter(Boolean);
    c.is_contact = !!(await one(db, 'SELECT 1 FROM contacts WHERE owner_id=? AND user_id=?', viewer.id, u.id));
    c.blocked = !!(await one(db, 'SELECT 1 FROM blocks WHERE owner_id=? AND user_id=?', viewer.id, u.id));
    c.is_me = viewer.id === u.id;
    const g = await one(db, `SELECT COUNT(*) n FROM members a JOIN members b ON a.chat_id=b.chat_id JOIN chats c ON c.id=a.chat_id
      WHERE a.user_id=? AND b.user_id=? AND c.kind='group' AND a.left=0 AND b.left=0`, viewer.id, u.id);
    c.common_groups = g?.n || 0;
    const st = await one(db, 'SELECT COUNT(*) n FROM stories WHERE user_id=? AND expires>?', u.id, now());
    c.has_stories = (st?.n || 0) > 0;
  }
  return c;
}

async function meCard(db, env, u) {
  const c = await userCard(db, u, u, true);
  return {
    ...c, coins: u.coins, owner: isOwner(env, u), tg_id: u.tg_id,
    privacy: { last_seen: u.p_last_seen, messages: u.p_messages, photo: u.p_photo },
    invite_code: u.invite_code,
  };
}

async function messageView(db, me, m, chat, cache = {}) {
  if (m.deleted) return { id: m.id, chat_id: m.chat_id, deleted: true, at: m.at, updated: m.updated };
  const uc = cache.users || (cache.users = new Map());
  let sender = uc.get(m.sender_id);
  if (!sender) {
    const u = await one(db, 'SELECT * FROM users WHERE id=?', m.sender_id);
    sender = u ? { id: u.id, name: u.deleted ? 'Удалённый аккаунт' : (u.name || 'Пользователь'), username: u.username, photo: u.photo ? mediaUrl(u.photo) : null } : { id: m.sender_id, name: '—' };
    uc.set(m.sender_id, sender);
  }
  const v = {
    id: m.id, chat_id: m.chat_id, kind: m.kind, text: m.text, at: m.at, updated: m.updated,
    edited: !!m.edited, pinned: !!m.pinned, out: m.sender_id === me.id, sender,
  };
  if (chat?.kind === 'channel') {
    v.sender = { id: -chat.id, name: chat.title, photo: chat.photo ? mediaUrl(chat.photo) : null, username: chat.username };
    v.views = (await one(db, 'SELECT COUNT(*) n FROM msg_views WHERE msg_id=?', m.id))?.n || 0;
  }
  if (m.media_id) {
    const md = await one(db, 'SELECT id,w,h,mime FROM media WHERE id=?', m.media_id);
    if (md) v.media = { url: mediaUrl(md.id), w: md.w, h: md.h, mime: md.mime };
  }
  if (m.reply_to) {
    const r = await one(db, 'SELECT id,text,sender_id,media_id,deleted FROM messages WHERE id=?', m.reply_to);
    if (r) {
      const ru = await one(db, 'SELECT name FROM users WHERE id=?', r.sender_id);
      v.reply = { id: r.id, text: r.deleted ? 'Удалённое сообщение' : (r.text || (r.media_id ? 'Фотография' : '')), name: chat?.kind === 'channel' ? chat.title : (ru?.name || ''), photo: !!r.media_id };
    }
  }
  if (m.fwd_name) v.fwd = m.fwd_name;
  if (m.story_id) {
    const s = await one(db, 'SELECT id,media_id,text,bg,user_id,expires FROM stories WHERE id=?', m.story_id);
    v.story = s ? { id: s.id, media: mediaUrl(s.media_id), text: s.text, bg: s.bg, expired: s.expires < now() } : { id: m.story_id, expired: true };
  }
  const rs = await all(db, 'SELECT emoji, COUNT(*) n, SUM(user_id=?) mine FROM reactions WHERE msg_id=? GROUP BY emoji ORDER BY n DESC', me.id, m.id);
  if (rs.length) v.reactions = rs.map(r => ({ emoji: r.emoji, count: r.n, mine: !!r.mine }));
  return v;
}

function previewText(m) {
  if (!m) return '';
  if (m.deleted) return 'Сообщение удалено';
  if (m.kind === 'service') return m.text;
  if (m.story_id && !m.text) return 'История';
  if (m.media_id) return m.text ? '🖼 ' + m.text : '🖼 Фотография';
  return m.text;
}

// ───────── сессия ─────────
async function authUser(req, env) {
  const h = req.headers.get('authorization') || '';
  const t = h.startsWith('Bearer ') ? h.slice(7) : '';
  if (!t) return null;
  const s = await one(env.DB, 'SELECT * FROM sessions WHERE token_hash=?', await sha(t));
  if (!s) return null;
  const u = await one(env.DB, 'SELECT * FROM users WHERE id=? AND deleted=0', s.user_id);
  if (!u) return null;
  const t0 = now();
  if (t0 - u.last_seen > 30_000) {
    await run(env.DB, 'UPDATE users SET last_seen=? WHERE id=?', t0, u.id);
    await run(env.DB, 'UPDATE sessions SET last_used=? WHERE token_hash=?', t0, s.token_hash);
    u.last_seen = t0;
  }
  u._session = s.token_hash;
  return u;
}

async function newSession(db, userId, device = '') {
  const token = rnd(24);
  await run(db, 'INSERT INTO sessions (token_hash,user_id,device,created,last_used) VALUES (?,?,?,?,?)', await sha(token), userId, device.slice(0, 80), now(), now());
  return token;
}

async function userByTg(db, tg, name) {
  let u = await one(db, 'SELECT * FROM users WHERE tg_id=?', tg);
  if (u && u.deleted) {
    await run(db, "UPDATE users SET deleted=0, name=?, bio='', photo=NULL WHERE id=?", name || 'Пользователь', u.id);
    u = await one(db, 'SELECT * FROM users WHERE id=?', u.id);
  }
  if (!u) {
    const id = await insert(db, 'INSERT INTO users (tg_id,name,created,last_seen,invite_code) VALUES (?,?,?,?,?)', tg, clean(name, 64) || 'Пользователь', now(), now(), code(7));
    u = await one(db, 'SELECT * FROM users WHERE id=?', id);
    await savedChat(db, u.id);
  }
  return u;
}

// ───────── чаты ─────────
async function savedChat(db, uid) {
  const key = 'saved:' + uid;
  let c = await one(db, 'SELECT * FROM chats WHERE pkey=?', key);
  if (!c) {
    const id = await insert(db, "INSERT INTO chats (kind,title,owner_id,pkey,created,last_at) VALUES ('saved','Избранное',?,?,?,?)", uid, key, now(), 0);
    await run(db, "INSERT INTO members (chat_id,user_id,role,joined) VALUES (?,?,'owner',?)", id, uid, now());
    c = await one(db, 'SELECT * FROM chats WHERE id=?', id);
  }
  return c;
}

async function privateChat(db, a, b) {
  if (a === b) return savedChat(db, a);
  const key = 'p:' + Math.min(a, b) + ':' + Math.max(a, b);
  let c = await one(db, 'SELECT * FROM chats WHERE pkey=?', key);
  if (!c) {
    const id = await insert(db, "INSERT INTO chats (kind,pkey,created,last_at) VALUES ('private',?,?,0)", key, now());
    await run(db, "INSERT INTO members (chat_id,user_id,role,joined) VALUES (?,?,'member',?)", id, a, now());
    await run(db, "INSERT INTO members (chat_id,user_id,role,joined) VALUES (?,?,'member',?)", id, b, now());
    c = await one(db, 'SELECT * FROM chats WHERE id=?', id);
  } else {
    await run(db, 'UPDATE members SET hidden=0 WHERE chat_id=? AND user_id=?', c.id, a);
  }
  return c;
}

async function membership(db, chatId, uid) {
  return one(db, 'SELECT * FROM members WHERE chat_id=? AND user_id=? AND left=0', chatId, uid);
}

async function chatAccess(db, me, chatId, { write = false, admin = false } = {}) {
  const chat = await one(db, 'SELECT * FROM chats WHERE id=?', chatId);
  if (!chat) fail(404, 'Чат не найден');
  const m = await membership(db, chatId, me.id);
  if (!m) {
    // публичные группы и каналы можно читать без вступления
    if (!write && !admin && chat.username && (chat.kind === 'channel' || chat.kind === 'group')) return { chat, m: null };
    fail(403, 'Вы не участник этого чата');
  }
  const isAdmin = m.role === 'owner' || m.role === 'admin';
  if (admin && !isAdmin) fail(403, 'Нужны права администратора');
  if (write && chat.kind === 'channel' && !isAdmin) fail(403, 'Писать в канал могут только администраторы');
  return { chat, m };
}

async function peerOf(db, chat, meId) {
  if (chat.kind !== 'private') return null;
  const r = await one(db, 'SELECT user_id FROM members WHERE chat_id=? AND user_id<>?', chat.id, meId);
  return r ? one(db, 'SELECT * FROM users WHERE id=?', r.user_id) : null;
}

async function visibleLast(db, chatId, me, m) {
  return one(db, `SELECT * FROM messages WHERE chat_id=? AND id>? AND NOT EXISTS (SELECT 1 FROM hidden_msgs h WHERE h.msg_id=messages.id AND h.user_id=?)
    ORDER BY id DESC LIMIT 1`, chatId, m?.cleared_before || 0, me.id);
}

async function chatItem(db, me, chat, m) {
  const item = {
    id: chat.id, kind: chat.kind, title: chat.title, about: chat.about,
    photo: chat.photo ? mediaUrl(chat.photo) : null, username: chat.username || null,
    verified: !!chat.verified,
    pinned: !!m?.pinned, muted: !!m?.muted, archived: !!m?.archived, marked: !!m?.marked,
    role: m?.role || null, member: !!m,
  };
  if (chat.kind === 'private') {
    const p = await peerOf(db, chat, me.id);
    item.peer = await userCard(db, me, p);
    item.title = item.peer?.name || 'Пользователь';
    item.photo = item.peer?.photo || null;
    const st = p ? await one(db, 'SELECT COUNT(*) n FROM stories WHERE user_id=? AND expires>?', p.id, now()) : null;
    item.peer_stories = (st?.n || 0) > 0;
  }
  if (chat.kind === 'group' || chat.kind === 'channel') {
    item.members_count = (await one(db, 'SELECT COUNT(*) n FROM members WHERE chat_id=? AND left=0', chat.id))?.n || 0;
  }
  const last = await visibleLast(db, chat.id, me, m);
  if (last) {
    let who = null;
    if (chat.kind === 'group' && last.kind !== 'service') {
      who = last.sender_id === me.id ? 'Вы' : ((await one(db, 'SELECT name FROM users WHERE id=?', last.sender_id))?.name || '').split(' ')[0];
    }
    item.last = { id: last.id, text: previewText(last), at: last.at, out: last.sender_id === me.id, who, photo: !!last.media_id && !last.deleted };
    if (last.sender_id === me.id && chat.kind !== 'saved') {
      const r = await one(db, 'SELECT MAX(read_up_to) r FROM members WHERE chat_id=? AND user_id<>?', chat.id, me.id);
      item.last.read = (r?.r || 0) >= last.id;
    }
  }
  if (m) {
    const u = await one(db, `SELECT COUNT(*) n FROM messages WHERE chat_id=? AND id>? AND id>? AND sender_id<>? AND deleted=0`, chat.id, m.read_up_to, m.cleared_before, me.id);
    item.unread = u?.n || 0;
  } else item.unread = 0;
  item.at = last?.at || chat.created;
  return item;
}

async function serviceMsg(db, chatId, uid, text) {
  const t = now();
  const id = await insert(db, "INSERT INTO messages (chat_id,sender_id,kind,text,at,updated) VALUES (?,?, 'service', ?, ?, ?)", chatId, uid, text, t, t);
  await run(db, 'UPDATE chats SET last_at=? WHERE id=?', t, chatId);
  return id;
}

// ───────── имена пользователей ─────────
async function unameTaken(db, u, exceptUser = 0, exceptChat = 0) {
  const a = await one(db, 'SELECT id FROM users WHERE username=? AND id<>?', u, exceptUser);
  if (a) return 'Это имя уже занято';
  const b = await one(db, 'SELECT user_id FROM usernames WHERE username=? AND user_id<>?', u, exceptUser);
  if (b) return 'Это имя уже занято';
  const c = await one(db, 'SELECT id FROM chats WHERE username=? AND id<>?', u, exceptChat);
  if (c) return 'Это имя уже занято';
  const col = await one(db, 'SELECT owner_id FROM collectibles WHERE username=?', u);
  if (col && col.owner_id !== exceptUser) return 'collectible';
  return null;
}

async function checkUname(db, env, me, raw, { chatId = 0 } = {}) {
  const u = clean(raw, 64).replace(/^@/, '');
  if (!u) return { ok: true, empty: true };
  const priv = isOwner(env, me);
  if (!validUname(u)) return { ok: false, error: 'Только a–z, 0–9 и _, начинается с буквы' };
  if (u.length > MAX_UNAME) return { ok: false, error: `Не длиннее ${MAX_UNAME} символов` };
  const col = await one(db, 'SELECT owner_id FROM collectibles WHERE username=?', u);
  if (col && col.owner_id !== me.id && !chatId) return { ok: false, collectible: true, error: 'Это коллекционное имя — его можно купить' };
  if (u.length < MIN_UNAME && !priv && !(col && col.owner_id === me.id)) return { ok: false, error: `Минимум ${MIN_UNAME} символов` };
  if (RESERVED.has(u.toLowerCase()) && !priv) return { ok: false, error: 'Это имя зарезервировано' };
  if (!chatId && me.username && me.username.toLowerCase() === u.toLowerCase()) return { ok: true, mine: true, text: 'Это ваше текущее имя' };
  const t = await unameTaken(db, u, chatId ? 0 : me.id, chatId);
  if (t === 'collectible') return { ok: false, collectible: true, error: 'Это коллекционное имя — его можно купить' };
  if (t) return { ok: false, error: t };
  return { ok: true, text: `@${u} свободно` };
}

// ───────── Telegram ─────────
async function tg(env, method, body) {
  if (!env.TG_BOT_TOKEN) return null;
  const r = await fetch(`https://api.telegram.org/bot${env.TG_BOT_TOKEN}/${method}`, {
    method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify(body),
  });
  return r.json().catch(() => null);
}
let botNameCache = null;
async function botUsername(env) {
  if (env.BOT_USERNAME) return env.BOT_USERNAME;
  if (botNameCache) return botNameCache;
  const r = await tg(env, 'getMe', {});
  botNameCache = r?.result?.username || null;
  return botNameCache;
}

async function tgWebhook(req, env) {
  if (env.TG_WEBHOOK_SECRET && req.headers.get('x-telegram-bot-api-secret-token') !== env.TG_WEBHOOK_SECRET) return new Response('forbidden', { status: 403 });
  const up = await req.json().catch(() => ({}));
  const msg = up.message;
  const cb = up.callback_query;
  const db = env.DB;
  if (cb?.data?.startsWith('ok:')) {
    const c = cb.data.slice(3);
    const res = await confirmLogin(db, cb.from, c);
    await tg(env, 'answerCallbackQuery', { callback_query_id: cb.id, text: res ? 'Вход подтверждён' : 'Код устарел' });
    if (res && cb.message) await tg(env, 'editMessageText', { chat_id: cb.message.chat.id, message_id: cb.message.message_id, text: '✅ Вход в Saya подтверждён. Вернитесь в приложение.' });
    return json({ ok: true });
  }
  if (!msg?.text) return json({ ok: true });
  const from = msg.from;
  const m = msg.text.match(/^\/start(?:\s+login_([A-Za-z0-9]+))?/);
  if (m && m[1]) {
    await tg(env, 'sendMessage', {
      chat_id: msg.chat.id,
      text: `Вход в Saya\n\nПодтвердите, что это вы входите в мессенджер Saya на своём iPhone. Если вы не начинали вход — просто игнорируйте это сообщение.`,
      reply_markup: { inline_keyboard: [[{ text: '✅ Войти в Saya', callback_data: 'ok:' + m[1] }]] },
    });
  } else if (m) {
    await tg(env, 'sendMessage', { chat_id: msg.chat.id, text: 'Привет! Это бот мессенджера Saya — через него подтверждается вход в приложение. Откройте Saya на iPhone и нажмите «Войти через Telegram».' });
  }
  return json({ ok: true });
}

async function confirmLogin(db, from, c) {
  const lc = await one(db, 'SELECT * FROM login_codes WHERE code=?', c);
  if (!lc || now() - lc.created > 10 * 60_000 || lc.token) return false;
  const name = [from.first_name, from.last_name].filter(Boolean).join(' ');
  const u = await userByTg(db, from.id, name);
  const token = await newSession(db, u.id, lc.device);
  await run(db, 'UPDATE login_codes SET user_id=?, token=? WHERE code=?', u.id, token, c);
  return true;
}

// ───────── страница приглашения ─────────
function landing(title, sub, deep, photo) {
  const esc = s => String(s || '').replace(/[&<>"]/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]));
  return new Response(`<!doctype html><html lang="ru"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>${esc(title)} — Saya</title><meta property="og:title" content="${esc(title)}"><meta property="og:description" content="${esc(sub)}">
<style>body{margin:0;min-height:100vh;display:grid;place-items:center;font:17px -apple-system,system-ui;background:linear-gradient(135deg,#01062a,#0a1fd0 55%,#9fd3ff);color:#fff}
.c{width:min(92vw,380px);padding:32px 24px;border-radius:32px;background:rgba(255,255,255,.12);backdrop-filter:blur(24px);text-align:center;border:1px solid rgba(255,255,255,.25)}
.a{width:96px;height:96px;border-radius:50%;margin:0 auto 16px;background:#3d7bff center/cover;display:grid;place-items:center;font-size:40px;font-weight:700}
h1{font-size:24px;margin:0 0 6px}p{opacity:.8;margin:0 0 24px}a{display:block;padding:15px;border-radius:999px;background:#fff;color:#0a1fd0;text-decoration:none;font-weight:600}</style></head>
<body><div class="c"><div class="a" style="${photo ? `background-image:url(${esc(photo)})` : ''}">${photo ? '' : esc((title || '?')[0])}</div>
<h1>${esc(title)}</h1><p>${esc(sub)}</p><a href="${esc(deep)}">Открыть в Saya</a></div></body></html>`, { headers: { 'content-type': 'text/html; charset=utf-8' } });
}

// ───────── маршруты ─────────
async function handle(req, env, ctx) {
  const url = new URL(req.url);
  const p = url.pathname.replace(/\/+$/, '') || '/';
  const M = req.method;
  const db = env.DB;
  const q = k => url.searchParams.get(k);
  const body = async () => (M === 'GET' ? {} : await req.json().catch(() => ({})));

  if (M === 'OPTIONS') return new Response(null, { headers: { 'access-control-allow-origin': '*', 'access-control-allow-headers': '*', 'access-control-allow-methods': '*' } });
  await ensureSchema(db);

  // ── без входа ──
  if (p === '/' || p === '/health') return json({ ok: true, app: 'Saya', time: now() });
  if (p === '/tg/webhook' && M === 'POST') return tgWebhook(req, env);
  if (p === '/setup' && M === 'GET') {
    if (!env.SETUP_KEY || q('key') !== env.SETUP_KEY) fail(403, 'Нужен ключ');
    const hook = `${url.origin}/tg/webhook`;
    const r = await tg(env, 'setWebhook', { url: hook, secret_token: env.TG_WEBHOOK_SECRET || undefined, allowed_updates: ['message', 'callback_query'] });
    return json({ webhook: hook, telegram: r, bot: await botUsername(env) });
  }
  let mm;
  if ((mm = p.match(/^\/m\/([a-f0-9]{16,64})$/))) {
    const md = await one(db, 'SELECT mime,data FROM media WHERE id=?', mm[1]);
    if (!md) return new Response('not found', { status: 404 });
    if (env.MEDIA && !md.data) {
      const o = await env.MEDIA.get(mm[1]);
      if (!o) return new Response('not found', { status: 404 });
      return new Response(o.body, { headers: { 'content-type': md.mime, 'cache-control': 'public, max-age=31536000, immutable' } });
    }
    const bytes = md.data instanceof Uint8Array ? md.data : new Uint8Array(md.data);
    return new Response(bytes, { headers: { 'content-type': md.mime, 'cache-control': 'public, max-age=31536000, immutable' } });
  }
  if ((mm = p.match(/^\/@?([A-Za-z][A-Za-z0-9_]{0,31})$/)) && !['auth', 'me', 'chats', 'stories', 'search', 'contacts', 'health', 'coins', 'collectibles', 'username', 'invite', 'channels', 'admin', 'media', 'messages', 'users', 'resolve', 'setup'].includes(mm[1])) {
    const u = await one(db, 'SELECT * FROM users WHERE username=? AND deleted=0', mm[1]);
    if (u) return landing(u.name, '@' + u.username + (u.bio ? ' · ' + u.bio : ''), `saya://u/${u.username}`, u.photo ? `${url.origin}/m/${u.photo}` : null);
    const c = await one(db, 'SELECT * FROM chats WHERE username=?', mm[1]);
    if (c) return landing(c.title, c.about || (c.kind === 'channel' ? 'Канал в Saya' : 'Группа в Saya'), `saya://u/${c.username}`, c.photo ? `${url.origin}/m/${c.photo}` : null);
    return landing('Saya', 'Мессенджер Saya', 'saya://', null);
  }
  if ((mm = p.match(/^\/(?:join|i)\/([A-Za-z0-9]+)$/)) && M === 'GET' && !(req.headers.get('accept') || '').includes('json')) {
    const c = await one(db, 'SELECT * FROM chats WHERE invite_code=?', mm[1]);
    if (c) return landing(c.title, c.kind === 'channel' ? 'Приглашение в канал' : 'Приглашение в группу', `saya://join/${mm[1]}`, null);
    const u = await one(db, 'SELECT * FROM users WHERE invite_code=?', mm[1]);
    return landing(u ? u.name + ' зовёт вас в Saya' : 'Saya', 'Быстрый и красивый мессенджер для iPhone', `saya://invite/${mm[1]}`, null);
  }

  if (p === '/auth/start' && M === 'POST') {
    const b = await body();
    const c = code(12);
    await run(db, 'INSERT INTO login_codes (code,created,device) VALUES (?,?,?)', c, now(), clean(b.device, 80));
    const bot = await botUsername(env);
    return json({ code: c, bot, link: bot ? `https://t.me/${bot}?start=login_${c}` : null, tg: bot ? `tg://resolve?domain=${bot}&start=login_${c}` : null });
  }
  if (p === '/auth/poll' && M === 'GET') {
    const lc = await one(db, 'SELECT * FROM login_codes WHERE code=?', q('code') || '');
    if (!lc) fail(404, 'Код не найден');
    if (!lc.token) return json({ status: now() - lc.created > 10 * 60_000 ? 'expired' : 'pending' });
    await run(db, 'DELETE FROM login_codes WHERE code=?', lc.code);
    const u = await one(db, 'SELECT * FROM users WHERE id=?', lc.user_id);
    return json({ status: 'ok', token: lc.token, user: await meCard(db, env, u) });
  }
  if (p === '/auth/dev' && M === 'POST') {
    if (env.DEV_LOGIN !== '1') fail(403, 'Вход для разработки выключен');
    const b = await body();
    const tgId = int(b.tg_id) || int(q('tg_id'));
    if (!tgId) fail(400, 'Нет tg_id');
    const u = await userByTg(db, tgId, b.name || 'Тест');
    const token = await newSession(db, u.id, 'dev');
    return json({ token, user: await meCard(db, env, await one(db, 'SELECT * FROM users WHERE id=?', u.id)) });
  }

  // ── дальше только со входом ──
  const me = await authUser(req, env);
  if (!me) fail(401, 'Нужно войти');

  // ── сессии ──
  if (p === '/auth/logout' && M === 'POST') { await run(db, 'DELETE FROM sessions WHERE token_hash=?', me._session); return json({ ok: true }); }
  if (p === '/auth/sessions' && M === 'GET') {
    const ss = await all(db, 'SELECT token_hash,device,created,last_used FROM sessions WHERE user_id=? ORDER BY last_used DESC', me.id);
    return json({ sessions: ss.map(s => ({ id: s.token_hash.slice(0, 16), device: s.device || 'iPhone', created: s.created, last_used: s.last_used, current: s.token_hash === me._session })) });
  }
  if (p === '/auth/sessions/others' && M === 'DELETE') { await run(db, 'DELETE FROM sessions WHERE user_id=? AND token_hash<>?', me.id, me._session); return json({ ok: true }); }
  if ((mm = p.match(/^\/auth\/sessions\/([a-f0-9]{16})$/)) && M === 'DELETE') {
    await run(db, "DELETE FROM sessions WHERE user_id=? AND substr(token_hash,1,16)=? AND token_hash<>?", me.id, mm[1], me._session); return json({ ok: true });
  }

  // ── я ──
  if (p === '/me' && M === 'GET') return json(await meCard(db, env, me));
  if (p === '/me' && M === 'PATCH') {
    const b = await body();
    if (b.name !== undefined) { const n = clean(b.name, 64); if (!n) fail(400, 'Имя не может быть пустым'); await run(db, 'UPDATE users SET name=? WHERE id=?', n, me.id); }
    if (b.bio !== undefined) await run(db, 'UPDATE users SET bio=? WHERE id=?', clean(b.bio, 140), me.id);
    if (b.photo !== undefined) await run(db, 'UPDATE users SET photo=? WHERE id=?', b.photo ? clean(b.photo, 64) : null, me.id);
    const pv = b.privacy || {};
    const okv = v => ['all', 'contacts', 'nobody'].includes(v);
    if (okv(pv.last_seen)) await run(db, 'UPDATE users SET p_last_seen=? WHERE id=?', pv.last_seen, me.id);
    if (['all', 'contacts'].includes(pv.messages)) await run(db, 'UPDATE users SET p_messages=? WHERE id=?', pv.messages, me.id);
    if (okv(pv.photo)) await run(db, 'UPDATE users SET p_photo=? WHERE id=?', pv.photo, me.id);
    return json(await meCard(db, env, await one(db, 'SELECT * FROM users WHERE id=?', me.id)));
  }
  if (p === '/me' && M === 'DELETE') {
    await run(db, "UPDATE users SET deleted=1, username=NULL, name='', bio='', photo=NULL WHERE id=?", me.id);
    await run(db, 'DELETE FROM usernames WHERE user_id=?', me.id);
    await run(db, 'DELETE FROM sessions WHERE user_id=?', me.id);
    await run(db, 'DELETE FROM stories WHERE user_id=?', me.id);
    return json({ ok: true });
  }

  // ── медиа ──
  if (p === '/media' && M === 'POST') {
    const mime = (req.headers.get('content-type') || 'image/jpeg').split(';')[0];
    if (!/^image\/(jpeg|png|heic|webp|gif)$/.test(mime)) fail(400, 'Поддерживаются только изображения');
    const buf = new Uint8Array(await req.arrayBuffer());
    if (buf.byteLength > 1_800_000 && !env.MEDIA) fail(413, 'Фото слишком большое');
    if (buf.byteLength > 20_000_000) fail(413, 'Файл слишком большой');
    const id = rnd(16);
    if (env.MEDIA) {
      await env.MEDIA.put(id, buf, { httpMetadata: { contentType: mime } });
      await run(db, 'INSERT INTO media (id,owner_id,mime,w,h,size,created) VALUES (?,?,?,?,?,?,?)', id, me.id, mime, int(q('w')), int(q('h')), buf.byteLength, now());
    } else {
      await run(db, 'INSERT INTO media (id,owner_id,mime,w,h,size,data,created) VALUES (?,?,?,?,?,?,?,?)', id, me.id, mime, int(q('w')), int(q('h')), buf.byteLength, buf, now());
    }
    return json({ id, url: mediaUrl(id) });
  }

  // ── имена пользователей ──
  if (p === '/username' && M === 'GET') {
    const ex = await all(db, `SELECT u.username, u.active, (c.username IS NOT NULL) collectible FROM usernames u LEFT JOIN collectibles c ON c.username=u.username
      WHERE u.user_id=? ORDER BY u.pos, u.username`, me.id);
    return json({ username: me.username, extra: ex.map(e => ({ username: e.username, active: !!e.active, collectible: !!e.collectible })), min: isOwner(env, me) ? 1 : MIN_UNAME, max: MAX_UNAME, privileged: isOwner(env, me) });
  }
  if (p === '/username/check' && M === 'GET') return json(await checkUname(db, env, me, q('u')));
  if (p === '/username' && M === 'POST') {
    const b = await body();
    const u = clean(b.username, 64).replace(/^@/, '');
    if (!u) { await run(db, 'UPDATE users SET username=NULL WHERE id=?', me.id); return json(await meCard(db, env, await one(db, 'SELECT * FROM users WHERE id=?', me.id))); }
    const c = await checkUname(db, env, me, u);
    if (!c.ok) fail(409, c.error);
    await run(db, 'UPDATE users SET username=? WHERE id=?', u, me.id);
    return json(await meCard(db, env, await one(db, 'SELECT * FROM users WHERE id=?', me.id)));
  }
  if ((mm = p.match(/^\/username\/extra\/([A-Za-z0-9_]+)$/)) && M === 'POST') {
    const b = await body();
    const r = await one(db, 'SELECT * FROM usernames WHERE username=? AND user_id=?', mm[1], me.id);
    if (!r) fail(404, 'Имя не найдено');
    if (b.active !== undefined) await run(db, 'UPDATE usernames SET active=? WHERE username=?', b.active ? 1 : 0, mm[1]);
    if (b.pos !== undefined) await run(db, 'UPDATE usernames SET pos=? WHERE username=?', int(b.pos), mm[1]);
    return json({ ok: true });
  }

  // ── монеты и коллекционные имена ──
  if (p === '/coins' && M === 'GET') {
    const h = await all(db, 'SELECT amount,reason,at FROM coin_log WHERE user_id=? ORDER BY id DESC LIMIT 50', me.id);
    return json({ balance: me.coins, history: h });
  }
  if (p === '/collectibles' && M === 'GET') {
    const rows = await all(db, `SELECT c.*, u.name owner_name, u.photo owner_photo FROM collectibles c LEFT JOIN users u ON u.id=c.owner_id
      ORDER BY c.for_sale DESC, c.price ASC LIMIT 200`);
    return json({
      balance: me.coins, owner: isOwner(env, me),
      items: rows.map(r => ({ username: r.username, price: r.for_sale ? r.price : null, for_sale: !!r.for_sale, mine: r.owner_id === me.id, owner: r.owner_id ? { id: r.owner_id, name: r.owner_name, photo: r.owner_photo ? mediaUrl(r.owner_photo) : null } : null, created: r.created })),
    });
  }
  if ((mm = p.match(/^\/collectibles\/([A-Za-z0-9_]+)$/)) && M === 'GET') {
    const r = await one(db, 'SELECT * FROM collectibles WHERE username=?', mm[1]);
    if (!r) fail(404, 'Это не коллекционное имя');
    const o = r.owner_id ? await one(db, 'SELECT * FROM users WHERE id=?', r.owner_id) : null;
    return json({ username: r.username, price: r.for_sale ? r.price : null, for_sale: !!r.for_sale, mine: r.owner_id === me.id, owner: o ? await userCard(db, me, o) : null, acquired: r.acquired, created: r.created, balance: me.coins });
  }
  if ((mm = p.match(/^\/collectibles\/([A-Za-z0-9_]+)\/buy$/)) && M === 'POST') {
    const r = await one(db, 'SELECT * FROM collectibles WHERE username=?', mm[1]);
    if (!r || !r.for_sale || !r.price) fail(409, 'Имя не продаётся');
    if (r.owner_id === me.id) fail(409, 'Это уже ваше имя');
    if (me.coins < r.price) fail(402, `Не хватает монет: нужно ${r.price}, у вас ${me.coins}`);
    const t = now();
    const stmts = [
      db.prepare('UPDATE users SET coins=coins-? WHERE id=?').bind(r.price, me.id),
      db.prepare('INSERT INTO coin_log (user_id,amount,reason,at) VALUES (?,?,?,?)').bind(me.id, -r.price, 'Покупка @' + r.username, t),
      db.prepare('UPDATE collectibles SET owner_id=?, for_sale=0, acquired=? WHERE username=?').bind(me.id, t, r.username),
      db.prepare('DELETE FROM usernames WHERE username=?').bind(r.username),
      db.prepare('INSERT INTO usernames (username,user_id,active,pos) VALUES (?,?,1,99)').bind(r.username, me.id),
    ];
    if (r.owner_id) {
      stmts.push(db.prepare('UPDATE users SET coins=coins+? WHERE id=?').bind(r.price, r.owner_id));
      stmts.push(db.prepare('INSERT INTO coin_log (user_id,amount,reason,at) VALUES (?,?,?,?)').bind(r.owner_id, r.price, 'Продажа @' + r.username, t));
      stmts.push(db.prepare('UPDATE users SET username=NULL WHERE id=? AND username=?').bind(r.owner_id, r.username));
    }
    await db.batch(stmts);
    return json({ ok: true, balance: me.coins - r.price });
  }
  if ((mm = p.match(/^\/collectibles\/([A-Za-z0-9_]+)\/sell$/)) && M === 'POST') {
    const b = await body();
    const r = await one(db, 'SELECT * FROM collectibles WHERE username=? AND owner_id=?', mm[1], me.id);
    if (!r) fail(403, 'Это не ваше имя');
    const price = int(b.price);
    await run(db, 'UPDATE collectibles SET for_sale=?, price=? WHERE username=?', price > 0 ? 1 : 0, price > 0 ? price : r.price, r.username);
    return json({ ok: true });
  }
  if (p === '/admin/collectibles' && M === 'POST') {
    if (!isOwner(env, me)) fail(403, 'Только для владельца');
    const b = await body();
    const u = clean(b.username, 32).replace(/^@/, '');
    if (!validUname(u)) fail(400, 'Неверное имя');
    const taken = await unameTaken(db, u, -1, -1);
    if (taken === 'Это имя уже занято') fail(409, 'Имя уже занято пользователем или каналом');
    await run(db, 'INSERT OR REPLACE INTO collectibles (username,owner_id,price,for_sale,created) VALUES (?,NULL,?,1,?)', u, Math.max(1, int(b.price) || 100), now());
    return json({ ok: true });
  }
  if (p === '/admin/coins' && M === 'POST') {
    if (!isOwner(env, me)) fail(403, 'Только для владельца');
    const b = await body();
    const uid = int(b.user_id) || me.id, amount = int(b.amount);
    await run(db, 'UPDATE users SET coins=coins+? WHERE id=?', amount, uid);
    await run(db, 'INSERT INTO coin_log (user_id,amount,reason,at) VALUES (?,?,?,?)', uid, amount, clean(b.reason, 80) || 'Начисление от Saya', now());
    return json({ ok: true });
  }
  if (p === '/admin/verify' && M === 'POST') {
    if (!isOwner(env, me)) fail(403, 'Только для владельца');
    const b = await body();
    if (b.user_id) await run(db, 'UPDATE users SET verified=? WHERE id=?', b.verified ? 1 : 0, int(b.user_id));
    if (b.chat_id) await run(db, 'UPDATE chats SET verified=? WHERE id=?', b.verified ? 1 : 0, int(b.chat_id));
    return json({ ok: true });
  }
  if (p === '/admin/stats' && M === 'GET') {
    if (!isOwner(env, me)) fail(403, 'Только для владельца');
    const c = async s => (await one(db, s))?.n || 0;
    return json({
      users: await c('SELECT COUNT(*) n FROM users WHERE deleted=0'),
      online: (await one(db, 'SELECT COUNT(*) n FROM users WHERE last_seen>?', now() - ONLINE_MS))?.n || 0,
      chats: await c("SELECT COUNT(*) n FROM chats WHERE kind='private'"),
      groups: await c("SELECT COUNT(*) n FROM chats WHERE kind='group'"),
      channels: await c("SELECT COUNT(*) n FROM chats WHERE kind='channel'"),
      messages: await c('SELECT COUNT(*) n FROM messages'),
      stories: (await one(db, 'SELECT COUNT(*) n FROM stories WHERE expires>?', now()))?.n || 0,
    });
  }

  // ── пользователи и поиск ──
  if ((mm = p.match(/^\/users\/(\d+)$/)) && M === 'GET') {
    const u = await one(db, 'SELECT * FROM users WHERE id=?', int(mm[1]));
    if (!u) fail(404, 'Пользователь не найден');
    const c = await userCard(db, me, u, true);
    const pc = await one(db, 'SELECT id FROM chats WHERE pkey=?', 'p:' + Math.min(me.id, u.id) + ':' + Math.max(me.id, u.id));
    c.chat_id = pc?.id || null;
    if (pc) {
      const mem = await membership(db, pc.id, me.id);
      c.muted = !!mem?.muted;
      c.media_count = (await one(db, 'SELECT COUNT(*) n FROM messages WHERE chat_id=? AND media_id IS NOT NULL AND deleted=0', pc.id))?.n || 0;
    }
    return json(c);
  }
  if ((mm = p.match(/^\/users\/(\d+)\/(block|report)$/)) && M === 'POST') {
    const uid = int(mm[1]);
    if (mm[2] === 'block') {
      const b = await body();
      if (b.blocked === false) await run(db, 'DELETE FROM blocks WHERE owner_id=? AND user_id=?', me.id, uid);
      else await run(db, 'INSERT OR IGNORE INTO blocks (owner_id,user_id) VALUES (?,?)', me.id, uid);
    } else {
      const b = await body();
      await run(db, 'INSERT INTO reports (reporter_id,target,reason,at) VALUES (?,?,?,?)', me.id, 'user:' + uid, clean(b.reason, 200) || 'other', now());
    }
    return json({ ok: true });
  }
  if ((mm = p.match(/^\/resolve\/@?([A-Za-z0-9_]+)$/)) && M === 'GET') {
    const name = mm[1];
    let u = await one(db, 'SELECT * FROM users WHERE username=? AND deleted=0', name);
    if (!u) { const x = await one(db, 'SELECT user_id FROM usernames WHERE username=? AND active=1', name); if (x) u = await one(db, 'SELECT * FROM users WHERE id=?', x.user_id); }
    if (u) return json({ type: 'user', user: await userCard(db, me, u, true) });
    const c = await one(db, 'SELECT * FROM chats WHERE username=?', name);
    if (c) return json({ type: 'chat', chat: await chatItem(db, me, c, await membership(db, c.id, me.id)) });
    const col = await one(db, 'SELECT username FROM collectibles WHERE username=?', name);
    if (col) return json({ type: 'collectible', username: col.username });
    fail(404, 'Никого с таким именем нет');
  }
  if (p === '/search' && M === 'GET') {
    const s = clean(q('q'), 64).replace(/^@/, '');
    if (!s) return json({ users: [], chats: [], messages: [] });
    const esc = x => x.replace(/[%_]/g, m => '\\' + m);
    const low = s.toLowerCase();
    const vars = [...new Set([s, low, low.charAt(0).toUpperCase() + low.slice(1), s.toUpperCase()])].map(esc);
    const like = esc(s) + '%';
    const nameOr = col => '(' + vars.map(() => `${col} LIKE ? ESCAPE '\\' OR ${col} LIKE ? ESCAPE '\\'`).join(' OR ') + ')';
    const nameArgs = vars.flatMap(v => [v + '%', '% ' + v + '%']);
    const users = await all(db, `SELECT * FROM users WHERE deleted=0 AND id<>? AND (username LIKE ? ESCAPE '\\' OR ${nameOr('name')}
      OR id IN (SELECT user_id FROM usernames WHERE active=1 AND username LIKE ? ESCAPE '\\')) ORDER BY (username LIKE ? ESCAPE '\\') DESC, last_seen DESC LIMIT 20`,
    me.id, like, ...nameArgs, like, like);
    const chats = await all(db, `SELECT * FROM chats WHERE kind IN ('group','channel') AND (username IS NOT NULL OR id IN (SELECT chat_id FROM members WHERE user_id=? AND left=0))
      AND (${nameOr('title')} OR username LIKE ? ESCAPE '\\') LIMIT 20`, me.id, ...nameArgs, like);
    const msgs = await all(db, `SELECT m.* FROM messages m JOIN members mb ON mb.chat_id=m.chat_id AND mb.user_id=? AND mb.left=0
      WHERE m.deleted=0 AND m.kind='text' AND m.text LIKE ? ESCAPE '\\' AND m.id>mb.cleared_before ORDER BY m.id DESC LIMIT 30`, me.id, '%' + s.replace(/[%_]/g, m => '\\' + m) + '%');
    const cache = {};
    const outMsgs = [];
    for (const m of msgs) {
      const c = await one(db, 'SELECT * FROM chats WHERE id=?', m.chat_id);
      const it = await chatItem(db, me, c, await membership(db, c.id, me.id));
      outMsgs.push({ chat: { id: it.id, title: it.title, photo: it.photo, kind: it.kind }, message: await messageView(db, me, m, c, cache) });
    }
    const outChats = [];
    for (const c of chats) outChats.push(await chatItem(db, me, c, await membership(db, c.id, me.id)));
    const outUsers = [];
    for (const u of users) outUsers.push(await userCard(db, me, u));
    return json({ users: outUsers, chats: outChats, messages: outMsgs });
  }

  // ── контакты и приглашения ──
  if (p === '/contacts' && M === 'GET') {
    const rows = await all(db, `SELECT u.* FROM contacts c JOIN users u ON u.id=c.user_id WHERE c.owner_id=? AND u.deleted=0 ORDER BY u.name COLLATE NOCASE`, me.id);
    const out = [];
    for (const u of rows) out.push(await userCard(db, me, u));
    return json({ contacts: out });
  }
  if (p === '/contacts' && M === 'POST') {
    const b = await body();
    const uid = int(b.user_id);
    if (!uid || uid === me.id) fail(400, 'Неверный пользователь');
    await run(db, 'INSERT OR IGNORE INTO contacts (owner_id,user_id,created) VALUES (?,?,?)', me.id, uid, now());
    return json({ ok: true });
  }
  if ((mm = p.match(/^\/contacts\/(\d+)$/)) && M === 'DELETE') { await run(db, 'DELETE FROM contacts WHERE owner_id=? AND user_id=?', me.id, int(mm[1])); return json({ ok: true }); }
  if (p === '/invite' && M === 'GET') {
    let ic = me.invite_code;
    if (!ic) { ic = code(7); await run(db, 'UPDATE users SET invite_code=? WHERE id=?', ic, me.id); }
    const n = (await one(db, 'SELECT COUNT(*) n FROM users WHERE invited_by=?', me.id))?.n || 0;
    const link = `${url.origin}/i/${ic}`;
    return json({ code: ic, link, invited: n, text: `Привет! Я пользуюсь Saya — быстрым и красивым мессенджером. Присоединяйся: ${link}` + (me.username ? `\nМой профиль: @${me.username}` : '') });
  }
  if ((mm = p.match(/^\/invite\/([A-Za-z0-9]+)\/accept$/)) && M === 'POST') {
    const u = await one(db, 'SELECT id FROM users WHERE invite_code=?', mm[1]);
    if (!u || u.id === me.id) return json({ ok: false });
    if (!me.invited_by && now() - me.created < 7 * 24 * 3600_000) await run(db, 'UPDATE users SET invited_by=? WHERE id=?', u.id, me.id);
    await run(db, 'INSERT OR IGNORE INTO contacts (owner_id,user_id,created) VALUES (?,?,?)', me.id, u.id, now());
    await run(db, 'INSERT OR IGNORE INTO contacts (owner_id,user_id,created) VALUES (?,?,?)', u.id, me.id, now());
    const c = await privateChat(db, me.id, u.id);
    return json({ ok: true, chat_id: c.id, user_id: u.id });
  }

  // ── список чатов ──
  if (p === '/chats' && M === 'GET') {
    const rows = await all(db, `SELECT c.*, m.pinned mpinned FROM members m JOIN chats c ON c.id=m.chat_id WHERE m.user_id=? AND m.left=0 AND m.hidden=0`, me.id);
    const items = [];
    for (const c of rows) {
      const m = await membership(db, c.id, me.id);
      const it = await chatItem(db, me, c, m);
      if (c.kind === 'private' && !it.last) continue;
      if (c.kind === 'saved' && !it.last && !m.pinned) continue;
      items.push(it);
    }
    items.sort((a, b) => (b.pinned - a.pinned) || (b.at - a.at));
    return json({ chats: items, time: now() });
  }
  if (p === '/chats/private' && M === 'POST') {
    const b = await body();
    const u = await one(db, 'SELECT * FROM users WHERE id=? AND deleted=0', int(b.user_id));
    if (!u) fail(404, 'Пользователь не найден');
    const c = await privateChat(db, me.id, u.id);
    return json(await chatItem(db, me, c, await membership(db, c.id, me.id)));
  }
  if (p === '/chats/saved' && M === 'POST') {
    const c = await savedChat(db, me.id);
    await run(db, 'UPDATE members SET hidden=0 WHERE chat_id=? AND user_id=?', c.id, me.id);
    return json(await chatItem(db, me, c, await membership(db, c.id, me.id)));
  }
  if (p === '/chats' && M === 'POST') {
    const b = await body();
    const kind = b.kind === 'channel' ? 'channel' : 'group';
    const title = clean(b.title, 64);
    if (!title) fail(400, 'Укажите название');
    let uname = clean(b.username, 32).replace(/^@/, '') || null;
    if (uname) { const c = await checkUname(db, env, me, uname, { chatId: -1 }); if (!c.ok) fail(409, c.error); }
    const t = now();
    const id = await insert(db, 'INSERT INTO chats (kind,title,about,photo,username,owner_id,invite_code,created,last_at) VALUES (?,?,?,?,?,?,?,?,?)',
      kind, title, clean(b.about, 255), b.photo ? clean(b.photo, 64) : null, uname, me.id, code(10), t, t);
    await run(db, "INSERT INTO members (chat_id,user_id,role,joined) VALUES (?,?,'owner',?)", id, me.id, t);
    const ids = [...new Set((b.members || []).map(int))].filter(x => x && x !== me.id).slice(0, 200);
    for (const uid of ids) await run(db, "INSERT OR IGNORE INTO members (chat_id,user_id,role,joined) VALUES (?,?,'member',?)", id, uid, t);
    await serviceMsg(db, id, me.id, kind === 'channel' ? `Канал «${title}» создан` : `${me.name} создал(а) группу «${title}»`);
    const c = await one(db, 'SELECT * FROM chats WHERE id=?', id);
    return json(await chatItem(db, me, c, await membership(db, id, me.id)));
  }
  if (p === '/channels/discover' && M === 'GET') {
    const rows = await all(db, `SELECT c.*, (SELECT COUNT(*) FROM members m WHERE m.chat_id=c.id AND m.left=0) n FROM chats c
      WHERE c.kind IN ('channel','group') AND c.username IS NOT NULL ORDER BY n DESC, c.last_at DESC LIMIT 50`);
    const out = [];
    for (const c of rows) out.push(await chatItem(db, me, c, await membership(db, c.id, me.id)));
    return json({ chats: out });
  }

  // ── приглашения в группы ──
  if ((mm = p.match(/^\/join\/([A-Za-z0-9]+)$/))) {
    const c = await one(db, 'SELECT * FROM chats WHERE invite_code=?', mm[1]);
    if (!c) fail(404, 'Ссылка недействительна');
    if (M === 'POST') {
      await joinChat(db, me, c);
    }
    return json(await chatItem(db, me, c, await membership(db, c.id, me.id)));
  }

  // ── один чат ──
  if ((mm = p.match(/^\/chats\/(\d+)(\/.*)?$/))) {
    const chatId = int(mm[1]);
    const sub = mm[2] || '';

    if (sub === '' && M === 'GET') {
      const { chat, m } = await chatAccess(db, me, chatId);
      const it = await chatItem(db, me, chat, m);
      const isAdmin = m && (m.role === 'owner' || m.role === 'admin');
      if (isAdmin && chat.kind !== 'private' && chat.kind !== 'saved') it.invite_link = `${url.origin}/join/${chat.invite_code}`;
      const pm = await one(db, 'SELECT * FROM messages WHERE chat_id=? AND pinned=1 AND deleted=0 ORDER BY id DESC LIMIT 1', chatId);
      if (pm) it.pinned_message = { id: pm.id, text: previewText(pm) };
      it.media_count = (await one(db, 'SELECT COUNT(*) n FROM messages WHERE chat_id=? AND media_id IS NOT NULL AND deleted=0 AND id>?', chatId, m?.cleared_before || 0))?.n || 0;
      it.links_count = (await one(db, "SELECT COUNT(*) n FROM messages WHERE chat_id=? AND deleted=0 AND (text LIKE '%http%' OR text LIKE '%saya.%') AND id>?", chatId, m?.cleared_before || 0))?.n || 0;
      if (chat.kind === 'private' && it.peer) it.peer = await userCard(db, me, await one(db, 'SELECT * FROM users WHERE id=?', it.peer.id), true);
      return json(it);
    }
    if (sub === '' && M === 'PATCH') {
      const { chat } = await chatAccess(db, me, chatId, { admin: true });
      const b = await body();
      if (b.title !== undefined) { const t = clean(b.title, 64); if (!t) fail(400, 'Название не может быть пустым'); await run(db, 'UPDATE chats SET title=? WHERE id=?', t, chatId); if (t !== chat.title) await serviceMsg(db, chatId, me.id, `Название изменено на «${t}»`); }
      if (b.about !== undefined) await run(db, 'UPDATE chats SET about=? WHERE id=?', clean(b.about, 255), chatId);
      if (b.photo !== undefined) { await run(db, 'UPDATE chats SET photo=? WHERE id=?', b.photo ? clean(b.photo, 64) : null, chatId); await serviceMsg(db, chatId, me.id, b.photo ? 'Фото обновлено' : 'Фото удалено'); }
      if (b.username !== undefined) {
        const u = clean(b.username, 32).replace(/^@/, '');
        if (u) { const c = await checkUname(db, env, me, u, { chatId }); if (!c.ok) fail(409, c.error); }
        await run(db, 'UPDATE chats SET username=? WHERE id=?', u || null, chatId);
      }
      return json(await chatItem(db, me, await one(db, 'SELECT * FROM chats WHERE id=?', chatId), await membership(db, chatId, me.id)));
    }
    if (sub === '' && M === 'DELETE') {
      const { chat, m } = await chatAccess(db, me, chatId);
      const b = await body();
      if ((chat.kind === 'group' || chat.kind === 'channel') && m.role === 'owner' && b.for_all) {
        await run(db, 'UPDATE members SET left=1 WHERE chat_id=?', chatId);
        await run(db, 'UPDATE chats SET username=NULL, invite_code=NULL WHERE id=?', chatId);
        return json({ ok: true });
      }
      const last = (await one(db, 'SELECT MAX(id) x FROM messages WHERE chat_id=?', chatId))?.x || 0;
      if (chat.kind === 'private' && b.for_all) {
        await run(db, 'UPDATE messages SET deleted=1, updated=? WHERE chat_id=?', now(), chatId);
      }
      if (chat.kind === 'group' || chat.kind === 'channel') {
        await run(db, 'UPDATE members SET left=1 WHERE chat_id=? AND user_id=?', chatId, me.id);
        if (chat.kind === 'group') await serviceMsg(db, chatId, me.id, `${me.name} покинул(а) группу`);
      } else {
        await run(db, 'UPDATE members SET hidden=1, cleared_before=?, pinned=0 WHERE chat_id=? AND user_id=?', last, chatId, me.id);
      }
      return json({ ok: true });
    }
    if (sub === '/clear' && M === 'POST') {
      await chatAccess(db, me, chatId);
      const last = (await one(db, 'SELECT MAX(id) x FROM messages WHERE chat_id=?', chatId))?.x || 0;
      await run(db, 'UPDATE members SET cleared_before=? WHERE chat_id=? AND user_id=?', last, chatId, me.id);
      return json({ ok: true });
    }
    if (sub === '/settings' && M === 'POST') {
      const { m } = await chatAccess(db, me, chatId);
      if (!m) fail(403, 'Вы не участник');
      const b = await body();
      for (const k of ['pinned', 'muted', 'archived', 'marked']) if (b[k] !== undefined) await run(db, `UPDATE members SET ${k}=? WHERE chat_id=? AND user_id=?`, b[k] ? 1 : 0, chatId, me.id);
      if (b.archived) await run(db, 'UPDATE members SET pinned=0 WHERE chat_id=? AND user_id=?', chatId, me.id);
      return json({ ok: true });
    }
    if (sub === '/read' && M === 'POST') {
      const { m } = await chatAccess(db, me, chatId);
      if (m) {
        const b = await body();
        const up = int(b.up_to) || (await one(db, 'SELECT MAX(id) x FROM messages WHERE chat_id=?', chatId))?.x || 0;
        await run(db, 'UPDATE members SET read_up_to=MAX(read_up_to,?), marked=0 WHERE chat_id=? AND user_id=?', up, chatId, me.id);
      }
      return json({ ok: true });
    }
    if (sub === '/typing' && M === 'POST') {
      await chatAccess(db, me, chatId, { write: true });
      await run(db, 'INSERT OR REPLACE INTO typing (chat_id,user_id,at) VALUES (?,?,?)', chatId, me.id, now());
      return json({ ok: true });
    }
    if (sub === '/join' && M === 'POST') {
      const c = await one(db, 'SELECT * FROM chats WHERE id=?', chatId);
      if (!c || !c.username) fail(403, 'Вступить можно только по ссылке-приглашению');
      await joinChat(db, me, c);
      return json(await chatItem(db, me, c, await membership(db, chatId, me.id)));
    }
    if (sub === '/leave' && M === 'POST') {
      const { chat, m } = await chatAccess(db, me, chatId);
      if (m?.role === 'owner') {
        const next = await one(db, "SELECT user_id FROM members WHERE chat_id=? AND user_id<>? AND left=0 ORDER BY (role='admin') DESC, joined LIMIT 1", chatId, me.id);
        if (next) await run(db, "UPDATE members SET role='owner' WHERE chat_id=? AND user_id=?", chatId, next.user_id);
      }
      await run(db, "UPDATE members SET left=1, role='member' WHERE chat_id=? AND user_id=?", chatId, me.id);
      if (chat.kind === 'group') await serviceMsg(db, chatId, me.id, `${me.name} покинул(а) группу`);
      return json({ ok: true });
    }
    if (sub === '/invite-link' && M === 'POST') {
      await chatAccess(db, me, chatId, { admin: true });
      const ic = code(10);
      await run(db, 'UPDATE chats SET invite_code=? WHERE id=?', ic, chatId);
      return json({ link: `${url.origin}/join/${ic}` });
    }
    if (sub === '/members' && M === 'GET') {
      const { chat, m } = await chatAccess(db, me, chatId);
      if (chat.kind === 'channel' && !(m && (m.role === 'owner' || m.role === 'admin'))) {
        const rows = await all(db, "SELECT u.*, mb.role FROM members mb JOIN users u ON u.id=mb.user_id WHERE mb.chat_id=? AND mb.left=0 AND mb.role IN ('owner','admin')", chatId);
        const out = []; for (const u of rows) out.push({ ...(await userCard(db, me, u)), role: u.role });
        return json({ members: out });
      }
      const rows = await all(db, `SELECT u.*, mb.role FROM members mb JOIN users u ON u.id=mb.user_id WHERE mb.chat_id=? AND mb.left=0
        ORDER BY CASE mb.role WHEN 'owner' THEN 0 WHEN 'admin' THEN 1 ELSE 2 END, u.last_seen DESC LIMIT 500`, chatId);
      const out = []; for (const u of rows) out.push({ ...(await userCard(db, me, u)), role: u.role });
      return json({ members: out });
    }
    if (sub === '/members' && M === 'POST') {
      const { chat } = await chatAccess(db, me, chatId, { admin: true });
      const b = await body();
      const names = [];
      for (const uid of (b.user_ids || []).map(int)) {
        const u = await one(db, 'SELECT * FROM users WHERE id=? AND deleted=0', uid);
        if (!u) continue;
        const ex = await one(db, 'SELECT * FROM members WHERE chat_id=? AND user_id=?', chatId, uid);
        if (ex && !ex.left) continue;
        if (ex) await run(db, "UPDATE members SET left=0, hidden=0, role='member', joined=? WHERE chat_id=? AND user_id=?", now(), chatId, uid);
        else await run(db, "INSERT INTO members (chat_id,user_id,role,joined) VALUES (?,?,'member',?)", chatId, uid, now());
        names.push(u.name);
      }
      if (names.length && chat.kind === 'group') await serviceMsg(db, chatId, me.id, `${me.name} добавил(а) ${names.join(', ')}`);
      return json({ ok: true, added: names.length });
    }
    if ((mm = sub.match(/^\/members\/(\d+)$/)) && M === 'DELETE') {
      const { chat } = await chatAccess(db, me, chatId, { admin: true });
      const uid = int(mm[1]);
      const t = await membership(db, chatId, uid);
      if (!t) fail(404, 'Не участник');
      if (t.role === 'owner') fail(403, 'Нельзя удалить владельца');
      await run(db, "UPDATE members SET left=1, role='member' WHERE chat_id=? AND user_id=?", chatId, uid);
      const u = await one(db, 'SELECT name FROM users WHERE id=?', uid);
      if (chat.kind === 'group') await serviceMsg(db, chatId, me.id, `${me.name} удалил(а) ${u?.name || 'участника'}`);
      return json({ ok: true });
    }
    if ((mm = sub.match(/^\/admins\/(\d+)$/)) && M === 'POST') {
      const { m } = await chatAccess(db, me, chatId, { admin: true });
      if (m.role !== 'owner') fail(403, 'Назначать администраторов может только владелец');
      const b = await body();
      await run(db, "UPDATE members SET role=? WHERE chat_id=? AND user_id=? AND role<>'owner'", b.admin ? 'admin' : 'member', chatId, int(mm[1]));
      return json({ ok: true });
    }
    if (sub === '/messages' && M === 'GET') {
      const { chat, m } = await chatAccess(db, me, chatId);
      const after = int(q('after')), before = int(q('before')), since = int(q('since'));
      const limit = Math.min(100, Math.max(1, int(q('limit')) || 50));
      const floor = m?.cleared_before || 0;
      const hid = 'NOT EXISTS (SELECT 1 FROM hidden_msgs h WHERE h.msg_id=messages.id AND h.user_id=?)';
      let rows;
      if (after) {
        rows = await all(db, `SELECT * FROM messages WHERE chat_id=? AND id>? AND id>? AND ${hid} ORDER BY id ASC LIMIT 200`, chatId, after, floor, me.id);
        if (since) {
          const ch = await all(db, `SELECT * FROM messages WHERE chat_id=? AND updated>? AND id<=? AND id>? AND ${hid} ORDER BY id ASC LIMIT 200`, chatId, since, after, floor, me.id);
          rows = [...ch, ...rows];
        }
      } else if (before) {
        rows = (await all(db, `SELECT * FROM messages WHERE chat_id=? AND id<? AND id>? AND deleted=0 AND ${hid} ORDER BY id DESC LIMIT ?`, chatId, before, floor, me.id, limit)).reverse();
      } else {
        rows = (await all(db, `SELECT * FROM messages WHERE chat_id=? AND id>? AND deleted=0 AND ${hid} ORDER BY id DESC LIMIT ?`, chatId, floor, me.id, limit)).reverse();
      }
      if (chat.kind === 'channel' && rows.length) {
        await db.batch(rows.filter(r => !r.deleted).map(r => db.prepare('INSERT OR IGNORE INTO msg_views (msg_id,user_id) VALUES (?,?)').bind(r.id, me.id)));
      }
      const cache = {};
      const out = [];
      for (const r of rows) out.push(await messageView(db, me, r, chat, cache));
      const ty = await all(db, 'SELECT u.name FROM typing t JOIN users u ON u.id=t.user_id WHERE t.chat_id=? AND t.user_id<>? AND t.at>?', chatId, me.id, now() - 6000);
      const rr = await one(db, 'SELECT MAX(read_up_to) r FROM members WHERE chat_id=? AND user_id<>?', chatId, me.id);
      const res = { messages: out, typing: ty.map(t => t.name.split(' ')[0]), peer_read: rr?.r || 0, time: now(), has_more: !after && rows.length >= limit };
      if (chat.kind === 'private') {
        const p2 = await peerOf(db, chat, me.id);
        res.peer = await userCard(db, me, p2);
      }
      return json(res);
    }
    if (sub === '/messages' && M === 'POST') {
      const { chat } = await chatAccess(db, me, chatId, { write: true });
      const b = await body();
      const text = clean(b.text, 4096);
      const media = b.media_id ? clean(b.media_id, 64) : null;
      if (!text && !media) fail(400, 'Пустое сообщение');
      if (chat.kind === 'private') {
        const peer = await peerOf(db, chat, me.id);
        if (peer && await one(db, 'SELECT 1 FROM blocks WHERE owner_id=? AND user_id=?', peer.id, me.id)) fail(403, 'Пользователь ограничил круг лиц, которые могут ему писать');
        if (peer && peer.p_messages === 'contacts' && !(await one(db, 'SELECT 1 FROM contacts WHERE owner_id=? AND user_id=?', peer.id, me.id))) {
          const had = await one(db, 'SELECT 1 FROM messages WHERE chat_id=? AND sender_id=? LIMIT 1', chat.id, peer.id);
          if (!had) fail(403, 'Этот пользователь принимает сообщения только от своих контактов');
        }
        await run(db, 'UPDATE members SET hidden=0 WHERE chat_id=?', chat.id);
      }
      const t = now();
      const id = await insert(db, 'INSERT INTO messages (chat_id,sender_id,kind,text,media_id,reply_to,fwd_name,at,updated) VALUES (?,?,?,?,?,?,?,?,?)',
        chatId, me.id, media ? 'photo' : 'text', text, media, int(b.reply_to) || null, b.fwd ? clean(b.fwd, 64) : null, t, t);
      await run(db, 'UPDATE chats SET last_at=? WHERE id=?', t, chatId);
      await run(db, 'UPDATE members SET read_up_to=?, hidden=0 WHERE chat_id=? AND user_id=?', id, chatId, me.id);
      await run(db, 'UPDATE members SET archived=0 WHERE chat_id=? AND muted=0 AND user_id<>?', chatId, me.id);
      await run(db, 'DELETE FROM typing WHERE chat_id=? AND user_id=?', chatId, me.id);
      return json(await messageView(db, me, await one(db, 'SELECT * FROM messages WHERE id=?', id), chat));
    }
    if (sub === '/media' && M === 'GET') {
      const { m } = await chatAccess(db, me, chatId);
      const rows = await all(db, 'SELECT m.id, m.at, md.id mid, md.w, md.h FROM messages m JOIN media md ON md.id=m.media_id WHERE m.chat_id=? AND m.deleted=0 AND m.id>? ORDER BY m.id DESC LIMIT 200', chatId, m?.cleared_before || 0);
      const links = await all(db, "SELECT id, text, at FROM messages WHERE chat_id=? AND deleted=0 AND (text LIKE '%http%') AND id>? ORDER BY id DESC LIMIT 100", chatId, m?.cleared_before || 0);
      return json({ media: rows.map(r => ({ msg_id: r.id, at: r.at, url: mediaUrl(r.mid), w: r.w, h: r.h })), links: links.map(l => ({ msg_id: l.id, at: l.at, text: l.text })) });
    }
    if (sub === '/search' && M === 'GET') {
      const { m } = await chatAccess(db, me, chatId);
      const s = clean(q('q'), 64);
      const rows = s ? await all(db, "SELECT id, text, at, sender_id FROM messages WHERE chat_id=? AND deleted=0 AND id>? AND text LIKE ? ESCAPE '\\' ORDER BY id DESC LIMIT 50", chatId, m?.cleared_before || 0, '%' + s.replace(/[%_]/g, x => '\\' + x) + '%') : [];
      return json({ results: rows });
    }
  }

  // ── одно сообщение ──
  if ((mm = p.match(/^\/messages\/(\d+)(\/[a-z]+)?$/))) {
    const msg = await one(db, 'SELECT * FROM messages WHERE id=?', int(mm[1]));
    if (!msg || msg.deleted) fail(404, 'Сообщение не найдено');
    const { chat, m } = await chatAccess(db, me, msg.chat_id);
    const isAdmin = m && (m.role === 'owner' || m.role === 'admin');
    const sub = mm[2] || '';
    const t = now();
    if (sub === '' && M === 'PATCH') {
      if (msg.sender_id !== me.id || msg.kind === 'service') fail(403, 'Можно изменить только своё сообщение');
      if (t - msg.at > 48 * 3600_000) fail(403, 'Сообщение можно изменить только в течение 48 часов');
      const b = await body();
      const text = clean(b.text, 4096);
      if (!text && !msg.media_id) fail(400, 'Пустое сообщение');
      await run(db, 'UPDATE messages SET text=?, edited=1, updated=? WHERE id=?', text, t, msg.id);
      return json(await messageView(db, me, await one(db, 'SELECT * FROM messages WHERE id=?', msg.id), chat));
    }
    if (sub === '' && M === 'DELETE') {
      const forAll = q('all') === '1';
      if (forAll || chat.kind === 'channel') {
        if (msg.sender_id !== me.id && !isAdmin && chat.kind !== 'private' && chat.kind !== 'saved') fail(403, 'Нет прав удалить это сообщение для всех');
        if (chat.kind === 'private' && msg.sender_id !== me.id) { /* как в Telegram: в личке можно удалить и чужое у обоих */ }
        await run(db, 'UPDATE messages SET deleted=1, text=\'\', media_id=NULL, updated=? WHERE id=?', t, msg.id);
      } else {
        await run(db, 'INSERT OR IGNORE INTO hidden_msgs (msg_id,user_id) VALUES (?,?)', msg.id, me.id);
      }
      return json({ ok: true });
    }
    if (sub === '/react' && M === 'POST') {
      const b = await body();
      const e = clean(b.emoji, 16);
      const cur = await one(db, 'SELECT emoji FROM reactions WHERE msg_id=? AND user_id=?', msg.id, me.id);
      if (!e || cur?.emoji === e) await run(db, 'DELETE FROM reactions WHERE msg_id=? AND user_id=?', msg.id, me.id);
      else {
        if (!REACTIONS.includes(e)) fail(400, 'Такой реакции нет');
        await run(db, 'INSERT OR REPLACE INTO reactions (msg_id,user_id,emoji) VALUES (?,?,?)', msg.id, me.id, e);
      }
      await run(db, 'UPDATE messages SET updated=? WHERE id=?', t, msg.id);
      return json(await messageView(db, me, await one(db, 'SELECT * FROM messages WHERE id=?', msg.id), chat));
    }
    if (sub === '/pin' && M === 'POST') {
      if ((chat.kind === 'group' || chat.kind === 'channel') && !isAdmin) fail(403, 'Закреплять могут администраторы');
      const b = await body();
      await run(db, 'UPDATE messages SET pinned=?, updated=? WHERE id=?', b.pinned === false ? 0 : 1, t, msg.id);
      return json({ ok: true });
    }
    if (sub === '/forward' && M === 'POST') {
      const b = await body();
      const out = [];
      for (const cid of (b.chat_ids || []).map(int).slice(0, 20)) {
        const { chat: to } = await chatAccess(db, me, cid, { write: true });
        const origin = chat.kind === 'channel' ? chat.title : ((await one(db, 'SELECT name FROM users WHERE id=?', msg.sender_id))?.name || '');
        const id = await insert(db, 'INSERT INTO messages (chat_id,sender_id,kind,text,media_id,fwd_name,at,updated) VALUES (?,?,?,?,?,?,?,?)',
          cid, me.id, msg.kind === 'service' ? 'text' : msg.kind, msg.text, msg.media_id, msg.fwd_name || origin, t, t);
        await run(db, 'UPDATE chats SET last_at=? WHERE id=?', t, cid);
        await run(db, 'UPDATE members SET read_up_to=?, hidden=0 WHERE chat_id=? AND user_id=?', id, cid, me.id);
        out.push(to.id);
      }
      return json({ ok: true, chats: out });
    }
    if (sub === '/readers' && M === 'GET') {
      if (msg.sender_id !== me.id) fail(403, 'Только для своих сообщений');
      const rows = await all(db, 'SELECT u.* FROM members mb JOIN users u ON u.id=mb.user_id WHERE mb.chat_id=? AND mb.user_id<>? AND mb.read_up_to>=? AND mb.left=0 LIMIT 100', msg.chat_id, me.id, msg.id);
      const out = []; for (const u of rows) out.push(await userCard(db, me, u));
      return json({ readers: out });
    }
  }

  // ── истории ──
  if (p === '/stories' && M === 'GET') {
    const t = now();
    const rows = await all(db, `SELECT s.*, u.name, u.photo uphoto, u.username,
        EXISTS(SELECT 1 FROM story_views v WHERE v.story_id=s.id AND v.user_id=?) viewed,
        (SELECT COUNT(*) FROM story_views v WHERE v.story_id=s.id) views
      FROM stories s JOIN users u ON u.id=s.user_id
      WHERE s.expires>? AND u.deleted=0 AND (s.user_id=? OR
        (s.privacy='all' AND (s.user_id IN (SELECT user_id FROM contacts WHERE owner_id=?) OR s.user_id IN (SELECT mb2.user_id FROM members mb1 JOIN members mb2 ON mb1.chat_id=mb2.chat_id JOIN chats c ON c.id=mb1.chat_id WHERE mb1.user_id=? AND c.kind='private' AND mb1.hidden=0)))
        OR (s.privacy='contacts' AND s.user_id IN (SELECT owner_id FROM contacts WHERE user_id=?) AND s.user_id IN (SELECT user_id FROM contacts WHERE owner_id=?)))
        AND s.user_id NOT IN (SELECT owner_id FROM blocks WHERE user_id=?)
      ORDER BY s.at ASC`, me.id, t, me.id, me.id, me.id, me.id, me.id, me.id);
    const groups = new Map();
    for (const r of rows) {
      if (!groups.has(r.user_id)) groups.set(r.user_id, { user: { id: r.user_id, name: r.name, photo: r.uphoto ? mediaUrl(r.uphoto) : null, username: r.username }, items: [], me: r.user_id === me.id });
      groups.get(r.user_id).items.push({ id: r.id, media: mediaUrl(r.media_id), text: r.text, bg: r.bg, at: r.at, expires: r.expires, viewed: !!r.viewed || r.user_id === me.id, views: r.user_id === me.id ? r.views : null, privacy: r.privacy });
    }
    const list = [...groups.values()].map(g => ({ ...g, all_viewed: g.items.every(i => i.viewed), last: g.items[g.items.length - 1].at }));
    list.sort((a, b) => (b.me - a.me) || (a.all_viewed - b.all_viewed) || (b.last - a.last));
    if (!list.some(g => g.me)) list.unshift({ user: { id: me.id, name: me.name, photo: me.photo ? mediaUrl(me.photo) : null, username: me.username }, items: [], me: true, all_viewed: true, last: 0 });
    return json({ groups: list });
  }
  if (p === '/stories' && M === 'POST') {
    const b = await body();
    const media = b.media_id ? clean(b.media_id, 64) : null;
    const text = clean(b.text, 700);
    if (!media && !text) fail(400, 'История пуста');
    const t = now();
    const id = await insert(db, 'INSERT INTO stories (user_id,media_id,text,bg,privacy,at,expires) VALUES (?,?,?,?,?,?,?)',
      me.id, media, text, int(b.bg), b.privacy === 'contacts' ? 'contacts' : 'all', t, t + STORY_TTL);
    return json({ id });
  }
  if ((mm = p.match(/^\/stories\/(\d+)(\/[a-z]+)?$/))) {
    const s = await one(db, 'SELECT * FROM stories WHERE id=?', int(mm[1]));
    if (!s) fail(404, 'История не найдена');
    const sub = mm[2] || '';
    if (sub === '' && M === 'DELETE') {
      if (s.user_id !== me.id) fail(403, 'Это не ваша история');
      await run(db, 'DELETE FROM stories WHERE id=?', s.id);
      await run(db, 'DELETE FROM story_views WHERE story_id=?', s.id);
      return json({ ok: true });
    }
    if (sub === '/view' && M === 'POST') {
      if (s.user_id !== me.id) await run(db, 'INSERT OR IGNORE INTO story_views (story_id,user_id,at) VALUES (?,?,?)', s.id, me.id, now());
      return json({ ok: true });
    }
    if (sub === '/viewers' && M === 'GET') {
      if (s.user_id !== me.id) fail(403, 'Только автор видит просмотры');
      const rows = await all(db, 'SELECT u.*, v.at vat, v.reaction FROM story_views v JOIN users u ON u.id=v.user_id WHERE v.story_id=? ORDER BY v.at DESC', s.id);
      const out = []; for (const u of rows) out.push({ ...(await userCard(db, me, u)), viewed_at: u.vat, reaction: u.reaction });
      return json({ viewers: out });
    }
    if (sub === '/react' && M === 'POST') {
      const b = await body();
      await run(db, 'INSERT INTO story_views (story_id,user_id,at,reaction) VALUES (?,?,?,?) ON CONFLICT(story_id,user_id) DO UPDATE SET reaction=excluded.reaction', s.id, me.id, now(), clean(b.emoji, 16) || null);
      return json({ ok: true });
    }
    if (sub === '/reply' && M === 'POST') {
      const b = await body();
      const text = clean(b.text, 4096);
      if (!text) fail(400, 'Пустой ответ');
      if (s.user_id === me.id) fail(400, 'Это ваша история');
      const c = await privateChat(db, me.id, s.user_id);
      const t = now();
      const id = await insert(db, "INSERT INTO messages (chat_id,sender_id,kind,text,story_id,at,updated) VALUES (?,?,'text',?,?,?,?)", c.id, me.id, text, s.id, t, t);
      await run(db, 'UPDATE chats SET last_at=? WHERE id=?', t, c.id);
      await run(db, 'UPDATE members SET read_up_to=?, hidden=0 WHERE chat_id=? AND user_id=?', id, c.id, me.id);
      await run(db, 'UPDATE members SET hidden=0 WHERE chat_id=?', c.id);
      return json({ ok: true, chat_id: c.id });
    }
  }

  // ── жалобы ──
  if (p === '/report' && M === 'POST') {
    const b = await body();
    await run(db, 'INSERT INTO reports (reporter_id,target,reason,at) VALUES (?,?,?,?)', me.id, clean(b.target, 64), clean(b.reason, 200), now());
    return json({ ok: true });
  }

  fail(404, 'Нет такого адреса');
}

async function joinChat(db, me, c) {
  if (c.kind !== 'group' && c.kind !== 'channel') fail(400, 'Нельзя вступить');
  const ex = await one(db, 'SELECT * FROM members WHERE chat_id=? AND user_id=?', c.id, me.id);
  if (ex && !ex.left) return;
  if (ex) await run(db, "UPDATE members SET left=0, hidden=0, role='member', joined=? WHERE chat_id=? AND user_id=?", now(), c.id, me.id);
  else await run(db, "INSERT INTO members (chat_id,user_id,role,joined) VALUES (?,?,'member',?)", c.id, me.id, now());
  if (c.kind === 'group') await serviceMsg(db, c.id, me.id, `${me.name} присоединился(-ась) к группе`);
}

export default {
  async fetch(req, env, ctx) {
    try {
      return await handle(req, env, ctx);
    } catch (e) {
      if (e instanceof HttpError) return json({ error: e.message }, e.status);
      console.error(e);
      return json({ error: 'Ошибка сервера: ' + (e?.message || e) }, 500);
    }
  },
  async scheduled(ev, env) {
    await ensureSchema(env.DB);
    const t = now();
    await run(env.DB, 'DELETE FROM typing WHERE at<?', t - 60_000);
    await run(env.DB, 'DELETE FROM login_codes WHERE created<?', t - 3600_000);
    const old = await all(env.DB, 'SELECT id FROM stories WHERE expires<?', t - 7 * 24 * 3600_000);
    for (const s of old) { await run(env.DB, 'DELETE FROM story_views WHERE story_id=?', s.id); await run(env.DB, 'DELETE FROM stories WHERE id=?', s.id); }
  },
};
