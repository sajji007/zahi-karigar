// Keeps the app's own files on the phone so it opens fast on a slow connection.
// API answers are never cached.
const CACHE = 'zk-v1';
const FILES = ['/', '/index.html', '/karigar.html', '/styles.css', '/common.js', '/app.js', '/karigar.js', '/urdu.js', '/icon.svg', '/fonts/NotoNaskhArabic.ttf'];
self.addEventListener('install', (e) => e.waitUntil(caches.open(CACHE).then((c) => c.addAll(FILES)).then(() => self.skipWaiting())));
self.addEventListener('activate', (e) => e.waitUntil(caches.keys().then((ks) => Promise.all(ks.filter((k) => k !== CACHE).map((k) => caches.delete(k)))).then(() => self.clients.claim())));
self.addEventListener('fetch', (e) => {
  const u = new URL(e.request.url);
  if (e.request.method !== 'GET' || u.origin !== location.origin || u.pathname.startsWith('/api/')) return;
  // Network first, so updates show at once; the saved copy is used when offline.
  e.respondWith(fetch(e.request).then((r) => {
    const copy = r.clone();
    if (r.ok) caches.open(CACHE).then((c) => c.put(e.request, copy));
    return r;
  }).catch(() => caches.match(e.request).then((r) => r || caches.match('/index.html'))));
});
