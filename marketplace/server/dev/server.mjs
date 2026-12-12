// Local test server: node dev/server.mjs [port] [dbfile]
// Runs the Worker with a local SQLite file instead of Cloudflare D1.
import http from 'node:http';
import { existsSync } from 'node:fs';
import worker from '../src/index.js';
import { D1Shim, assetsShim } from '../test/d1-shim.js';

const port = Number(process.argv[2] || 8787);
const file = process.argv[3] || 'dev/local.db';
const fresh = !existsSync(file);
const DB = new D1Shim(file);
if (fresh) DB.migrate();
const env = { DB, ASSETS: assetsShim, ADMIN_SETUP_KEY: process.env.ADMIN_SETUP_KEY || 'local-setup-key-123456' };

http.createServer(async (req, res) => {
  const chunks = [];
  for await (const c of req) chunks.push(c);
  const body = chunks.length ? Buffer.concat(chunks) : undefined;
  const request = new Request(`http://localhost:${port}${req.url}`, {
    method: req.method, headers: req.headers, body: ['GET', 'HEAD'].includes(req.method) ? undefined : body,
  });
  const out = await worker.fetch(request, env);
  res.writeHead(out.status, Object.fromEntries(out.headers));
  res.end(Buffer.from(await out.arrayBuffer()));
}).listen(port, '127.0.0.1', () => console.log(`Zahi Karigar marketplace on http://127.0.0.1:${port} (db ${file}${fresh ? ', new' : ''})`));
