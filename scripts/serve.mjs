import { createServer } from 'node:http';
import { readFile } from 'node:fs/promises';
import { extname, resolve, sep } from 'node:path';

const root = process.cwd();
const host = '127.0.0.1';
const port = Number(process.env.PORT || 4173);
const types = {
  '.css': 'text/css; charset=utf-8',
  '.html': 'text/html; charset=utf-8',
  '.js': 'application/javascript; charset=utf-8',
  '.json': 'application/json; charset=utf-8',
  '.svg': 'image/svg+xml',
  '.png': 'image/png',
  '.ico': 'image/x-icon',
  '.webmanifest': 'application/manifest+json',
  '.woff2': 'font/woff2'
};

// Local dev server must only expose the public app shell — never secrets,
// migrations, tooling, or audit artifacts that happen to sit in the repo.
const blockedSegments = new Set(['.git', '.wrangler', '.impeccable', 'supabase', 'scripts', 'tests', 'node_modules', 'dist']);
const blockedExtensions = new Set(['.sql', '.toml', '.md', '.example.js']);
const isPublicPath = relativePath => {
  const segments = relativePath.split(/[\\/]+/).filter(Boolean);
  if (segments.some(segment => segment.startsWith('.'))) return false;
  if (segments.some(segment => blockedSegments.has(segment))) return false;
  if (segments.some(segment => segment.startsWith('.env'))) return false;
  const lower = relativePath.toLowerCase();
  if ([...blockedExtensions].some(ext => lower.endsWith(ext))) return false;
  if (lower === 'package.json' || lower === 'config.example.js') return false;
  return true;
};

const csp = "default-src 'self'; script-src 'self'; worker-src 'self'; manifest-src 'self'; " +
  "connect-src 'self' https://*.supabase.co wss://*.supabase.co; style-src 'self' 'unsafe-inline'; " +
  "img-src 'self' data: blob:; font-src 'self'; object-src 'none'; base-uri 'self'; frame-src 'none'; " +
  "frame-ancestors 'none'; form-action 'self'";

const sendFile = async (response, filePath) => {
  const body = await readFile(filePath);
  response.writeHead(200, {
    'Cache-Control': 'no-store',
    'Content-Security-Policy': csp,
    'Referrer-Policy': 'no-referrer',
    'X-Content-Type-Options': 'nosniff',
    'X-Frame-Options': 'DENY',
    'Permissions-Policy': 'camera=(), geolocation=(), microphone=(self), payment=(), usb=()',
    'Content-Type': types[extname(filePath)] || 'application/octet-stream'
  });
  response.end(body);
};

createServer(async (request, response) => {
  try {
    const pathname = decodeURIComponent(new URL(request.url, `http://${host}:${port}`).pathname);
    const relativePath = pathname === '/' ? 'index.html' : pathname.slice(1);
    const filePath = resolve(root, relativePath);

    if (filePath !== root && !filePath.startsWith(`${root}${sep}`)) {
      response.writeHead(403).end('Forbidden');
      return;
    }
    if (!isPublicPath(relativePath)) {
      response.writeHead(404).end('Not found');
      return;
    }

    try {
      await sendFile(response, filePath);
    } catch (error) {
      if (error.code !== 'ENOENT') throw error;
      if (request.headers.accept?.includes('text/html')) {
        await sendFile(response, resolve(root, 'index.html'));
      } else {
        response.writeHead(404).end('Not found');
      }
    }
  } catch {
    response.writeHead(400).end('Bad request');
  }
}).listen(port, host, () => {
  console.log(`Cuadra local: http://${host}:${port}`);
});
