// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Zaiats Andrii
//
// Minimal local runner for the Worker on plain Node (≥18), no workerd needed.
//   node dev-server.mjs [port]     → http://127.0.0.1:8787/v1/threats?lat=50.45&lon=30.52
//   DEMO=1 node dev-server.mjs     → replay the recorded night instead of live data
// Listens on 0.0.0.0 so the Connect IQ simulator / a phone on the same Wi-Fi can reach it.
import http from 'node:http';
import { readFileSync } from 'node:fs';
import worker from './src/index.js';

const port = +(process.argv[2] || 8787);

const env = { API_KEY: process.env.API_KEY || '' };
// DEMO=1 → replay the recorded night of 2026-12-10 00:39 instead of live data
if (process.env.DEMO) {
  const load = (f) => JSON.parse(readFileSync(new URL('./test/fixtures/' + f, import.meta.url)));
  const th = load('neptun-2026-12-10T0039.json');
  env.DEMO = { t: th.t, threats: th.body, alerts: load('neptun-alerts-2026-12-10T0039.json').body };
  console.log('DEMO mode: replaying', th._note);
}

http
  .createServer(async (req, res) => {
    const t0 = Date.now();
    try {
      const r = await worker.fetch(new Request(`http://localhost:${port}${req.url}`, { headers: req.headers }), env);
      const body = Buffer.from(await r.arrayBuffer());
      res.writeHead(r.status, Object.fromEntries(r.headers));
      res.end(body);
      console.log(`${req.method} ${req.url} → ${r.status} ${body.length} B ${Date.now() - t0} ms`);
    } catch (e) {
      res.writeHead(500).end(String(e));
      console.error(e);
    }
  })
  .listen(port, '0.0.0.0', () => console.log(`worker dev server on :${port}`));
