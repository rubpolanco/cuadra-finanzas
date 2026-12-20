const CACHE = 'cuadra-shell-finance-v33';
const SHELL = [
  '/', '/index.html', '/theme-init.js?v=cuadra-finance-33', '/styles.css?v=cuadra-finance-33', '/finance.css?v=cuadra-finance-33', '/app-demo-pages.js?v=cuadra-finance-33', '/app.js?v=cuadra-finance-33', '/finance-dialogs.js?v=cuadra-finance-33', '/finance-features.js?v=cuadra-finance-33', '/native-bridge.js?v=cuadra-finance-33',
  '/offline-queue.js?v=cuadra-finance-33', '/cloud.js?v=cuadra-finance-33', '/manifest.webmanifest?v=cuadra-finance-33', '/assets/supabase-2.120.1.js?v=cuadra-finance-33',
  '/offline.html', '/assets/icon.svg', '/assets/icon-192.png', '/assets/icon-512.png', '/assets/icon-maskable-512.png',
  '/assets/apple-touch-icon.png?v=cuadra-finance-33', '/assets/fonts/inter-latin.woff2', '/assets/fonts/sora-latin.woff2'
];

self.addEventListener('install', event => {
  event.waitUntil(caches.open(CACHE).then(cache => cache.addAll(SHELL)).then(() => self.skipWaiting()));
});

self.addEventListener('activate', event => {
  event.waitUntil(caches.keys().then(keys => Promise.all(keys.filter(key => key !== CACHE).map(key => caches.delete(key)))).then(() => self.clients.claim()));
});

self.addEventListener('fetch', event => {
  const request = event.request;
  if (request.method !== 'GET') return;
  const url = new URL(request.url);
  // Never intercept or cache API traffic, live config, or range requests.
  if (url.protocol !== 'http:' && url.protocol !== 'https:') return;
  if (url.origin !== self.location.origin || url.pathname === '/config.js' || request.headers.has('range')) return;

  if (request.mode === 'navigate') {
    event.respondWith(fetch(request).then(response => {
      if (response.ok) {
        const copy = response.clone();
        event.waitUntil(caches.open(CACHE).then(cache => cache.put('/index.html', copy)));
      }
      return response;
    }).catch(() => caches.match('/index.html').then(response => response || caches.match('/offline.html'))));
    return;
  }

  event.respondWith(caches.match(request).then(cached => cached || fetch(request).then(response => {
    if (response.ok && response.type === 'basic') {
      const copy = response.clone();
      event.waitUntil(caches.open(CACHE).then(cache => cache.put(request, copy)));
    }
    return response;
  })));
});
