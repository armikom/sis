// Serves the Flutter web build under /app/ (as the SIS server does) and forwards everything else — /api, /mcp,
// the SSE streams — to the server container, so the browser sees one origin as in production.
// Files are sent with the server's Content-Security-Policy to catch anything that would be blocked there.
// Usage (in the pw container): node serve.mjs [root=./web] [port=8080]
import http from 'node:http';
import fs from 'node:fs';
import path from 'node:path';

const root = path.resolve(process.argv[2] ?? './web');
const port = Number(process.argv[3] ?? 8080);
const upstreamUrl = new URL(process.env.API ?? 'http://app:8080');
// Keep in sync with SecurityConfig.CSP.
const CSP = "default-src 'self'; img-src 'self' blob: data:; worker-src 'self' blob:; frame-src 'self' blob:; "
  + "script-src 'self' 'wasm-unsafe-eval'; style-src 'self' 'unsafe-inline'; connect-src 'self'";
const types = { '.html': 'text/html; charset=utf-8', '.js': 'text/javascript', '.mjs': 'text/javascript', '.json': 'application/json',
  '.wasm': 'application/wasm', '.png': 'image/png', '.ttf': 'font/ttf', '.otf': 'font/otf', '.css': 'text/css' };

http.createServer((req, res) => {
  const pathname = decodeURIComponent(req.url.split('?')[0]);
  if (pathname === '/app' || pathname.startsWith('/app/')) {
    let file = path.join(root, pathname.slice('/app'.length) || '/');
    if (!file.startsWith(root)) { res.writeHead(403); res.end(); return; }
    if (fs.existsSync(file) && fs.statSync(file).isDirectory()) file = path.join(file, 'index.html');
    if (!fs.existsSync(file)) { res.writeHead(404); res.end('not found'); return; }
    res.writeHead(200, { 'Content-Type': types[path.extname(file)] ?? 'application/octet-stream', 'Cache-Control': 'no-store',
      'Content-Security-Policy': CSP, 'Permissions-Policy': 'camera=(self), geolocation=(self), bluetooth=(self)' });
    fs.createReadStream(file).pipe(res);
    return;
  }
  const upstream = http.request({ host: upstreamUrl.hostname, port: upstreamUrl.port, path: req.url, method: req.method,
    headers: { ...req.headers, host: upstreamUrl.host } }, (r) => {
    res.writeHead(r.statusCode, r.headers);
    r.pipe(res);
  });
  upstream.on('error', (e) => { res.writeHead(502); res.end(String(e)); });
  req.pipe(upstream);
}).listen(port, '127.0.0.1', () => console.log(`http://127.0.0.1:${port}/app/ → ${root}`));
