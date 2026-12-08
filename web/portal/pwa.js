/* Registers the public-portal offline shell. No authenticated API payloads are cached. */
(function () {
  'use strict';
  if (!('serviceWorker' in navigator)) return;
  const isSecureContext = location.protocol === 'https:' || location.hostname === 'localhost';
  if (!isSecureContext) return;
  window.addEventListener('load', function () {
    navigator.serviceWorker.register('/sw.js', { scope: '/' }).catch(function () {
      // PWA install/offline support is progressive enhancement; the website remains usable.
    });
  }, { once: true });
})();
