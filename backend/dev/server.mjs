// Локальный сервер Saya (тот же worker.js) на Node 22: D1 заменён встроенным SQLite.
//   node backend/dev/server.mjs [--port 8787]
import http from 'node:http';
import { DatabaseSync } from 'node:sqlite';
import worker from '../worker.js';

const args = process.argv.slice(2);
const port = Number(args[args.indexOf('--port') + 1]) || 8787;

export function makeD1(path = ':memory:') {
  const sq = new DatabaseSync(path);
  const norm = v => (v === undefined ? null : typeof v === 'boolean' ? (v ? 1 : 0) : v instanceof ArrayBuffer ? new Uint8Array(v) : v);
  const fix = row => (row ? { ...row } : row);
  class Stmt {
    constructor(sql, params = []) { this.sql = sql; this.params = params; }
    bind(...a) { return new Stmt(this.sql, a.map(norm)); }
    _run() { return sq.prepare(this.sql).run(...this.params); }
    async first(col) { const r = fix(sq.prepare(this.sql).get(...this.params)) ?? null; return col && r ? r[col] : r; }
    async all() { return { results: sq.prepare(this.sql).all(...this.params).map(fix), success: true, meta: {} }; }
    async raw() { const st = sq.prepare(this.sql); return st.all(...this.params).map(r => Object.values(r)); }
    async run() { const r = this._run(); return { success: true, meta: { last_row_id: Number(r.lastInsertRowid), changes: r.changes } }; }
  }
  return {
    prepare: sql => new Stmt(sql),
    async batch(stmts) {
      sq.exec('SAVEPOINT b');
      try {
        const out = [];
        for (const s of stmts) {
          if (/^\s*(SELECT|WITH)/i.test(s.sql)) out.push(await s.all());
          else { const r = s._run(); out.push({ success: true, meta: { last_row_id: Number(r.lastInsertRowid), changes: r.changes } }); }
        }
        sq.exec('RELEASE b'); return out;
      } catch (e) { sq.exec('ROLLBACK TO b'); sq.exec('RELEASE b'); throw e; }
    },
    async exec(sql) { sq.exec(sql); return { count: 1 }; },
  };
}

export function makeEnv(db) {
  return { DB: db, DEV_LOGIN: '1', APP_NAME: 'Saya', BOT_USERNAME: 'SayaLoginBot', ADMIN_IDS: '6254951831' };
}

export async function call(env, method, path, { token, body, form } = {}) {
  const headers = {};
  if (token) headers.authorization = 'Bearer ' + token;
  let b;
  if (form) b = form; else if (body) { headers['content-type'] = 'application/json'; b = JSON.stringify(body); }
  const res = await worker.fetch(new Request('http://localhost:' + port + path, { method, headers, body: b }), env, { waitUntil() {}, passThroughOnException() {} });
  const ct = res.headers.get('content-type') || '';
  const data = ct.includes('json') ? await res.json() : await res.text();
  if (res.status >= 400) throw new Error(`${method} ${path} → ${res.status}: ${JSON.stringify(data).slice(0, 300)}`);
  return data;
}

const isMain = import.meta.url === `file://${process.argv[1]}`;
if (isMain) {
  const env = makeEnv(makeD1(process.env.SAYA_DB || ':memory:'));
  if (args.includes('--seed')) {
    const { seed } = await import('./seed.mjs');
    console.log('Демо-данные:', JSON.stringify(await seed(env, call)));
  }
  http.createServer(async (req, res) => {
    const chunks = []; for await (const c of req) chunks.push(c);
    const buf = Buffer.concat(chunks);
    const r = new Request(`http://${req.headers.host}${req.url}`, { method: req.method, headers: req.headers, body: ['GET', 'HEAD'].includes(req.method) ? undefined : buf });
    try {
      const out = await worker.fetch(r, env, { waitUntil(p) { p?.catch?.(() => {}); }, passThroughOnException() {} });
      const h = {}; out.headers.forEach((v, k) => { h[k] = v; });
      res.writeHead(out.status, h); res.end(Buffer.from(await out.arrayBuffer()));
      if (process.env.SAYA_LOG) console.log(out.status, req.method, req.url);
    } catch (e) { res.writeHead(500); res.end(String(e)); console.log('ERR', req.url, e); }
  }).listen(port, () => console.log(`Saya dev: http://localhost:${port}`));
}
