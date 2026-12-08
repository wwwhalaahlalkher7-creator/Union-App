/* TRINEX public portal service worker.
 * Version cache when the shell/cache contract changes. Only same-origin public pages/assets are cached.
 */
'use strict';
const CACHE_NAME = 'trinex-public-shell-v1';
const CORE_ASSETS = [
  '/', '/index.html', '/offline.html', '/news.html', '/activities.html',
  '/Injazat.html', '/courses.html', '/committees.html', '/download.html', '/events.html',
  '/site.webmanifest', '/api-config.js', '/site-settings.js', '/analytics.js',
  '/ui-pro.js', '/icons.js', '/pwa.js', '/icons.svg', '/icons.css',
  '/index-page.css', '/news-page.css', '/activities-page.css', '/Injazat-page.css',
  '/courses-page.css', '/committees-page.css', '/download-page.css', '/ui-pro.css',
  '/favicon.png', '/apple-touch-icon.png', '/app-icon.webp',
  '/pwa-icons/icon-192.png', '/pwa-icons/icon-512.png'
];
const CACHE_PREFIX = 'trinex-public-shell-';

self.addEventListener('install', (event) => {
  event.waitUntil(
    caches.open(CACHE_NAME)
      .then((cache) => cache.addAll(CORE_ASSETS))
      .then(() => self.skipWaiting())
  );
});

self.addEventListener('activate', (event) => {
  event.waitUntil((async () => {
    const names = await caches.keys();
    await Promise.all(names.filter((name) => name.startsWith(CACHE_PREFIX) && name !== CACHE_NAME)
      .map((name) => caches.delete(name)));
    await self.clients.claim();
  })());
});

self.addEventListener('fetch', (event) => {
  const request = event.request;
  if (request.method !== 'GET') return;

  const url = new URL(request.url);
  if (url.origin !== self.location.origin) return;
  if (url.pathname === '/admin' || url.pathname.startsWith('/admin/') || url.pathname.startsWith('/api/')) return;

  if (request.mode === 'navigate') {
    event.respondWith((async () => {
      try {
        const response = await fetch(request);
        if (response && response.ok && response.type === 'basic') {
          const cache = await caches.open(CACHE_NAME);
          await cache.put(request, response.clone());
        }
        return response;
      } catch (_) {
        return (await caches.match(request, { ignoreSearch: true })) ||
          (await caches.match('/offline.html')) ||
          new Response('أنت غير متصل بالإنترنت.', {
            status: 503,
            headers: { 'Content-Type': 'text/plain; charset=utf-8' }
          });
      }
    })());
    return;
  }

  const isStaticAsset = /\.(?:css|js|mjs|svg|png|jpe?g|webp|ico|json|webmanifest)$/i.test(url.pathname);
  if (!isStaticAsset) return;

  const cacheKey = new Request(url.origin + url.pathname, { method: 'GET', credentials: 'same-origin' });
  const cachePromise = caches.open(CACHE_NAME);
  // Extend the event synchronously so the refresh can finish after a cached response is returned.
  const updatePromise = cachePromise.then((cache) => fetch(request).then(async (response) => {
    if (response && response.ok && response.type === 'basic') {
      await cache.put(cacheKey, response.clone());
    }
    return response;
  })).catch(() => null);
  event.waitUntil(updatePromise.then(() => undefined));

  event.respondWith(cachePromise.then((cache) => cache.match(cacheKey)).then((cached) => {
    // Fast cached response; refresh in the background for the next visit.
    if (cached) return cached;
    return updatePromise.then((response) => response || new Response('المورد غير متاح دون اتصال.', {
      status: 503,
      headers: { 'Content-Type': 'text/plain; charset=utf-8' }
    }));
  }));
});
