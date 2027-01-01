import { createServer } from 'node:http';
import { readFile, stat } from 'node:fs/promises';
import { extname, join, normalize, resolve, sep } from 'node:path';
import { fileURLToPath } from 'node:url';

import openCodeGoHandler from './netlify/functions/opencode-go-ai.mjs';

const root = resolve(fileURLToPath(new URL('./public', import.meta.url)));
const port = Number.parseInt(process.env.PORT || '3000', 10);
const host = process.env.HOST || '0.0.0.0';
const MAX_PROXY_BODY_BYTES = 1_500_000;

const mimeTypes = {
  '.html': 'text/html; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
  '.js': 'text/javascript; charset=utf-8',
  '.mjs': 'text/javascript; charset=utf-8',
  '.json': 'application/json; charset=utf-8',
  '.svg': 'image/svg+xml',
  '.png': 'image/png',
  '.jpg': 'image/jpeg',
  '.jpeg': 'image/jpeg',
  '.ico': 'image/x-icon',
  '.wasm': 'application/wasm',
  '.txt': 'text/plain; charset=utf-8',
  '.map': 'application/json; charset=utf-8',
};

const baseHeaders = {
  'X-Content-Type-Options': 'nosniff',
  'Referrer-Policy': 'strict-origin-when-cross-origin',
  'X-Frame-Options': 'SAMEORIGIN',
  'Permissions-Policy': 'camera=(), microphone=(), geolocation=()',
};

function sendJson(res, status, payload) {
  const body = JSON.stringify(payload);
  res.writeHead(status, {
    ...baseHeaders,
    'Content-Type': 'application/json; charset=utf-8',
    'Cache-Control': 'no-store',
    'Content-Length': Buffer.byteLength(body),
  });
  res.end(body);
}

async function readBody(req, limit) {
  const chunks = [];
  let total = 0;
  for await (const chunk of req) {
    total += chunk.length;
    if (total > limit) {
      const error = new Error('Request body too large');
      error.statusCode = 413;
      throw error;
    }
    chunks.push(chunk);
  }
  return Buffer.concat(chunks);
}

async function handleProxy(req, res) {
  let body;
  try {
    body = await readBody(req, MAX_PROXY_BODY_BYTES);
  } catch (error) {
    sendJson(res, error.statusCode || 400, { error: { message: error.message } });
    return;
  }
  const headers = new Headers();
  for (const name of ['authorization', 'content-type', 'accept', 'x-opencode-session']) {
    const value = req.headers[name];
    if (typeof value === 'string') headers.set(name, value);
  }
  const request = new Request(`http://${req.headers.host || 'localhost'}${req.url}`, {
    method: 'POST',
    headers,
    body,
  });
  try {
    const response = await openCodeGoHandler(request);
    const responseHeaders = Object.fromEntries(response.headers.entries());
    const payload = Buffer.from(await response.arrayBuffer());
    res.writeHead(response.status, {
      ...baseHeaders,
      ...responseHeaders,
      'Content-Length': payload.length,
    });
    res.end(payload);
  } catch {
    sendJson(res, 502, { error: { message: 'OpenCode Go proxy failed unexpectedly. Try again in a moment.' } });
  }
}

async function handleStatic(req, res, pathname) {
  let decoded;
  try {
    decoded = decodeURIComponent(pathname);
  } catch {
    sendJson(res, 400, { error: { message: 'Bad request path.' } });
    return;
  }
  const relative = decoded === '/' ? 'index.html' : decoded.replace(/^\/+/, '');
  const target = resolve(join(root, normalize(relative)));
  if (target !== root && !target.startsWith(root + sep)) {
    sendJson(res, 403, { error: { message: 'Forbidden.' } });
    return;
  }
  let filePath = target;
  try {
    const info = await stat(filePath);
    if (info.isDirectory()) filePath = join(filePath, 'index.html');
    const data = await readFile(filePath);
    const extension = extname(filePath).toLowerCase();
    const cacheControl = extension === '.html' || extension === '.js' || extension === '.css'
      ? 'no-cache'
      : 'public, max-age=86400';
    res.writeHead(200, {
      ...baseHeaders,
      'Content-Type': mimeTypes[extension] || 'application/octet-stream',
      'Cache-Control': cacheControl,
      'Content-Length': data.length,
    });
    if (req.method === 'HEAD') {
      res.end();
    } else {
      res.end(data);
    }
  } catch {
    const notFound = 'Not found';
    res.writeHead(404, {
      ...baseHeaders,
      'Content-Type': 'text/plain; charset=utf-8',
      'Cache-Control': 'no-store',
      'Content-Length': Buffer.byteLength(notFound),
    });
    res.end(req.method === 'HEAD' ? undefined : notFound);
  }
}

const server = createServer(async (req, res) => {
  const method = (req.method || 'GET').toUpperCase();
  const url = new URL(req.url || '/', `http://${req.headers.host || 'localhost'}`);
  if (url.pathname === '/healthz') {
    sendJson(res, 200, { ok: true, service: 'refract' });
    return;
  }
  if (url.pathname === '/api/ai/opencode-go') {
    if (method !== 'POST') {
      res.writeHead(405, { ...baseHeaders, Allow: 'POST', 'Content-Type': 'application/json; charset=utf-8' });
      res.end(JSON.stringify({ error: { message: 'Use POST to reach the OpenCode Go proxy.' } }));
      return;
    }
    await handleProxy(req, res);
    return;
  }
  if (method !== 'GET' && method !== 'HEAD') {
    sendJson(res, 405, { error: { message: 'Method not allowed.' } });
    return;
  }
  await handleStatic(req, res, url.pathname);
});

server.listen(port, host, () => {
  console.log(`Refract listening on http://${host}:${port}`);
});
