// Локальный сервер Saya для разработки и для скриншотов в облачной сборке.
// Запускает тот же worker.js, а вместо Cloudflare D1 — встроенный SQLite из Node 22.
//   node backend/dev/server.mjs [--port 8787] [--seed]
import http from 'node:http';
import { DatabaseSync } from 'node:sqlite';
import worker from '../src/worker.js';
import { seed } from './seed.mjs';

const args = process.argv.slice(2);
const port = Number(args[args.indexOf('--port') + 1]) || 8787;
const dbPath = process.env.SAYA_DB || ':memory:';

export function makeD1(path = ':memory:') {
  const sq = new DatabaseSync(path);
  const norm = v => (v === undefined ? null : typeof v === 'boolean' ? (v ? 1 : 0) : v);
  const fix = row => {
    if (!row) return row;
    const o = {};
    for (const k of Object.keys(row)) o[k] = row[k];
    return o;
  };
  class Stmt {
    constructor(sql, params = []) { this.sql = sql; this.params = params; }
    bind(...a) { return new Stmt(this.sql, a.map(norm)); }
    _run() { return sq.prepare(this.sql).run(...this.params); }
    async first() { return fix(sq.prepare(this.sql).get(...this.params)) ?? null; }
    async all() { return { results: sq.prepare(this.sql).all(...this.params).map(fix), success: true }; }
    async run() { const r = this._run(); return { success: true, meta: { last_row_id: Number(r.lastInsertRowid), changes: r.changes } }; }
  }
  return {
    prepare: sql => new Stmt(sql),
    async batch(stmts) {
      sq.exec('BEGIN');
      try { const out = stmts.map(s => { const r = s._run(); return { success: true, meta: { last_row_id: Number(r.lastInsertRowid), changes: r.changes } }; }); sq.exec('COMMIT'); return out; }
      catch (e) { sq.exec('ROLLBACK'); throw e; }
    },
    async exec(sql) { sq.exec(sql); },
  };
}

export function makeEnv(db) {
  return { DB: db, DEV_LOGIN: '1', OWNER_TG_ID: '6254951831', BOT_USERNAME: 'SayaLoginBot' };
}

export async function call(env, method, path, { token, body, raw, type } = {}) {
  const headers = {};
  if (token) headers.authorization = 'Bearer ' + token;
  if (raw) headers['content-type'] = type || 'image/jpeg';
  else if (body) headers['content-type'] = 'application/json';
  const res = await worker.fetch(new Request('http://127.0.0.1:' + port + path, { method, headers, body: raw || (body ? JSON.stringify(body) : undefined) }), env, {});
  const ct = res.headers.get('content-type') || '';
  const data = ct.includes('json') ? await res.json() : await res.text();
  if (res.status >= 400) throw new Error(`${method} ${path} → ${res.status}: ${JSON.stringify(data)}`);
  return data;
}

const isMain = import.meta.url === `file://${process.argv[1]}`;
if (isMain) {
  const env = makeEnv(makeD1(dbPath));
  if (args.includes('--seed')) {
    const r = await seed(env, call);
    console.log('Демо-данные загружены:', JSON.stringify(r));
  }
  http.createServer(async (req, res) => {
    const chunks = [];
    for await (const c of req) chunks.push(c);
    const buf = Buffer.concat(chunks);
    const host = `http://${req.headers.host || '127.0.0.1:' + port}`;
    const r = new Request(host + req.url, { method: req.method, headers: req.headers, body: ['GET', 'HEAD'].includes(req.method) ? undefined : buf });
    try {
      const out = await worker.fetch(r, env, {});
      const h = {}; out.headers.forEach((v, k) => { h[k] = v; });
      res.writeHead(out.status, h);
      res.end(Buffer.from(await out.arrayBuffer()));
    } catch (e) {
      res.writeHead(500); res.end(String(e));
    }
    if (process.env.SAYA_LOG) console.log(req.method, req.url, req.method === 'POST' && buf.length < 300 ? buf.toString() : '', req.headers['content-type'] || '');
  }).listen(port, () => console.log(`Saya dev server: http://127.0.0.1:${port}`));
}
