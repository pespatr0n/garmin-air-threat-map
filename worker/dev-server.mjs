// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Zaiats Andrii
//
// Minimal local runner for the Worker on plain Node (≥18), no workerd needed.
//   node dev-server.mjs [port]      → http://127.0.0.1:8787/v1/threats?lat=50.45&lon=30.52
// Listens on 0.0.0.0 so the Connect IQ simulator / a phone on the same Wi-Fi can reach it.
import http from 'node:http';
import worker from './src/index.js';

const port = +(process.argv[2] || 8787);
const env = { API_KEY: process.env.API_KEY || '' };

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
