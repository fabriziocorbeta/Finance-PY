const CACHE_VERSION = 'v8';
const RUNTIME_CACHE = 'runtime-v1';
const SWR_CACHE = 'swr-v2';
const SWR_REVALIDATE_COOLDOWN_MS = 10000;
const swrLastRevalidatedAt = new Map();
const OFFLINE_ASSETS = [
  '/offline.html',
  '/logo-offline.svg',
  '/logo-pwa.png'
];

// Fingerprinted app-shell assets (CSS/JS/fonts, served under /assets by Propshaft, plus the
// PWA icons) are safe to cache aggressively: their filenames change whenever their content
// does, so a cached entry either still matches the current deploy or is simply never
// requested again once a new deploy ships new digested filenames. Caching them means repeat
// app opens can be served instantly from cache instead of re-fetching the whole shell.
const CACHEABLE_ASSET_PATTERNS = [
  /^\/assets\//,
  /^\/android-chrome-(192x192|512x512)\.png$/,
  /^\/apple-touch-icon\.png$/,
  /^\/logo-pwa\.png$/
];

function isCacheableAsset(pathname) {
  return CACHEABLE_ASSET_PATTERNS.some((pattern) => pattern.test(pathname));
}

// Turbo Drive navega entre pantallas con fetch() normal, no con una
// navegacion de browser real -- event.request.mode nunca es 'navigate'
// para estos requests, asi que el branch de cold-open no los ve. Se
// identifican por el Accept header que Turbo manda en sus visitas.
function isTurboVisit(request) {
  const accept = request.headers.get('Accept') || '';
  return accept.includes('text/html') || accept.includes('text/vnd.turbo-stream.html');
}

function isUncacheableFormRequest(request, url) {
  if (request.headers.has('Turbo-Frame')) return true;
  return /\/(new|edit)$/.test(url.pathname);
}

// Install event - cache the offline page and assets
self.addEventListener('install', (event) => {
  event.waitUntil(
    caches.open(CACHE_VERSION).then((cache) => {
      return cache.addAll(OFFLINE_ASSETS);
    })
  );
  // Activate immediately
  self.skipWaiting();
});

// Activate event - clean up old caches
self.addEventListener('activate', (event) => {
  event.waitUntil(
    caches.keys().then((cacheNames) => {
      return Promise.all(
        cacheNames.map((cacheName) => {
          if (cacheName !== CACHE_VERSION && cacheName !== RUNTIME_CACHE && cacheName !== SWR_CACHE) {
            return caches.delete(cacheName);
          }
        })
      );
    }).then(() => {
      // Take control of all pages immediately
      return self.clients.claim();
    })
  );
});

// Serve the last cached copy of this page, or the generic offline page if this
// URL was never visited.
function serveFromCache(request) {
  return caches.match(request).then((cached) => {
    return cached || caches.match('/offline.html');
  });
}

// Status codes that mean "the origin is unreachable", not "the app answered with
// an error". Cloudflare sits in front of this app and answers on its own when the
// tunnel is down (530/1033), as do the other 52x codes; 502/503/504 cover a proxy
// that is up but cannot reach the app behind it. A `fetch()` for any of these
// RESOLVES normally - it is a real HTTP response - so the `.catch()` below never
// runs and the user gets the CDN's error page instead of the offline experience.
// They have to be treated as network failures explicitly.
function isOriginUnreachable(response) {
  const s = response.status;
  return s === 502 || s === 503 || s === 504 || (s >= 520 && s <= 530);
}

// Fetch event - serve offline page when network fails
self.addEventListener('fetch', (event) => {
  const url = new URL(event.request.url);

  // Invalida el cache SWR despues de cualquier escritura exitosa, para que
  // la proxima pantalla de lectura visitada por Turbo refleje el cambio de
  // inmediato en vez de esperar su propia revalidacion en background. El
  // submit en si nunca se toca -- siempre va a red igual que antes, solo
  // se inspecciona la respuesta para decidir si limpiar el cache.
  if (['POST', 'PATCH', 'PUT', 'DELETE'].includes(event.request.method) &&
      url.origin === self.location.origin) {
    event.respondWith(
      fetch(event.request).then((response) => {
        if (response.ok) {
          caches.delete(SWR_CACHE);
          swrLastRevalidatedAt.clear();
        }
        return response;
      })
    );
    return;
  }

  // Handle navigation requests (page loads) - network-first: try the live
  // page (financial data changes, freshness matters more than instant load
  // here), cache the successful response so the same page can be reopened
  // offline later, and fall back to the last cached copy (or the generic
  // offline page if this URL was never visited) when the network fails.
  if (event.request.mode === 'navigate') {
    event.respondWith(
      fetch(event.request)
        .then((response) => {
          if (response.ok) {
            const clone = response.clone();
            caches.open(RUNTIME_CACHE).then((cache) => cache.put(event.request, clone));
            return response;
          }
          if (isOriginUnreachable(response)) {
            return serveFromCache(event.request);
          }
          // Genuine application responses (404, 422, 500...) are shown as-is:
          // hiding them behind the offline page would mask real bugs.
          return response;
        })
        .catch(() => serveFromCache(event.request))
    );
    return;
  }

  // Cache-first for fingerprinted app-shell assets (CSS/JS/fonts/icons): makes 2nd+ opens
  // fast regardless of network/hosting latency, since nothing needs to round-trip at all.
  if (event.request.method === 'GET' && url.origin === self.location.origin && isCacheableAsset(url.pathname)) {
    event.respondWith(
      caches.open(CACHE_VERSION).then((cache) =>
        cache.match(event.request).then((cached) => {
          if (cached) return cached;
          return fetch(event.request).then((response) => {
            if (response.ok) cache.put(event.request, response.clone());
            return response;
          });
        })
      )
    );
    return;
  }

  // Stale-while-revalidate para navegaciones Turbo Drive (cambiar de
  // pantalla con la app ya abierta). Sirve la ultima version cacheada al
  // toque -- sin distincion visual entre stale y fresco, decision
  // confirmada en el spec -- mientras revalida en background siempre,
  // dejando el cache listo para la PROXIMA visita a esa misma pantalla
  // (la visita actual nunca espera a la revalidacion).
  if (event.request.method === 'GET' &&
      url.origin === self.location.origin &&
      event.request.mode !== 'navigate' &&
      !isCacheableAsset(url.pathname) &&
      !isUncacheableFormRequest(event.request, url) &&
      isTurboVisit(event.request)) {
    event.respondWith(
      caches.open(SWR_CACHE).then((cache) =>
        cache.match(event.request).then((cached) => {
          const now = Date.now();
          const lastAt = swrLastRevalidatedAt.get(event.request.url) || 0;
          if (cached && (now - lastAt) < SWR_REVALIDATE_COOLDOWN_MS) {
            return cached;
          }

          swrLastRevalidatedAt.set(event.request.url, now);
          const revalidate = fetch(event.request).then((response) => {
            if (response.ok) cache.put(event.request, response.clone());
            return response;
          });
          if (cached) {
            event.waitUntil(revalidate.catch(() => {}));
            return cached;
          }
          return revalidate;
        })
      )
    );
    return;
  }

  // Handle offline assets (logo, etc.)
  if (OFFLINE_ASSETS.some(asset => url.pathname === asset)) {
    event.respondWith(
      caches.match(event.request).then((response) => {
        return response || fetch(event.request);
      })
    );
  }
});

// --- Background Sync: replay queued offline Sale submissions ---
//
// This duplicates the small IndexedDB helper from
// app/javascript/services/offline_sales_db.js on purpose: this file is
// served as a classic (non-module) script by Rails' rails/pwa controller,
// so it cannot `import` that module.

const OFFLINE_DB_NAME = 'financespy_offline';
const OFFLINE_DB_VERSION = 1;
const PENDING_SALES_STORE = 'pending_sales';
const MAX_SYNC_ATTEMPTS = 5;

function openOfflineDb() {
  return new Promise((resolve, reject) => {
    const request = indexedDB.open(OFFLINE_DB_NAME, OFFLINE_DB_VERSION);
    request.onupgradeneeded = (event) => {
      const db = event.target.result;
      if (!db.objectStoreNames.contains(PENDING_SALES_STORE)) {
        db.createObjectStore(PENDING_SALES_STORE, { keyPath: 'id', autoIncrement: true });
      }
    };
    request.onsuccess = (event) => resolve(event.target.result);
    request.onerror = (event) => reject(event.target.error);
  });
}

function getAllPendingSales() {
  return openOfflineDb().then((db) => new Promise((resolve, reject) => {
    const tx = db.transaction(PENDING_SALES_STORE, 'readonly');
    const store = tx.objectStore(PENDING_SALES_STORE);
    const request = store.getAll();
    request.onsuccess = (event) => resolve(event.target.result);
    request.onerror = (event) => reject(event.target.error);
  }));
}

function deletePendingSaleRecord(id) {
  return openOfflineDb().then((db) => new Promise((resolve, reject) => {
    const tx = db.transaction(PENDING_SALES_STORE, 'readwrite');
    const store = tx.objectStore(PENDING_SALES_STORE);
    const request = store.delete(id);
    request.onsuccess = () => resolve();
    request.onerror = (event) => reject(event.target.error);
  }));
}

function updatePendingSaleRecord(record) {
  return openOfflineDb().then((db) => new Promise((resolve, reject) => {
    const tx = db.transaction(PENDING_SALES_STORE, 'readwrite');
    const store = tx.objectStore(PENDING_SALES_STORE);
    const request = store.put(record);
    request.onsuccess = () => resolve();
    request.onerror = (event) => reject(event.target.error);
  }));
}

let replayInFlight = false;

async function replayPendingSales() {
  if (replayInFlight) return;
  replayInFlight = true;

  try {
    await doReplayPendingSales();
  } finally {
    replayInFlight = false;
  }
}

async function doReplayPendingSales() {
  const pending = await getAllPendingSales();

  for (const sale of pending) {
    if (sale.status === 'needs_review') continue;

    const body = new FormData();
    sale.formData.forEach(([key, value]) => body.append(key, value));

    try {
      const response = await fetch('/sales', {
        method: 'POST',
        body,
        headers: { Accept: 'application/json' },
        credentials: 'same-origin'
      });

      if (response.ok) {
        await deletePendingSaleRecord(sale.id);
      } else if (response.status === 422) {
        sale.status = 'needs_review';
        sale.errorMessage = 'Datos inválidos - revisar manualmente';
        await updatePendingSaleRecord(sale);
      } else {
        sale.attempts = (sale.attempts || 0) + 1;
        if (sale.attempts >= MAX_SYNC_ATTEMPTS) {
          sale.status = 'needs_review';
          sale.errorMessage = 'Falló tras varios intentos';
        }
        await updatePendingSaleRecord(sale);
      }
    } catch (error) {
      sale.attempts = (sale.attempts || 0) + 1;
      if (sale.attempts >= MAX_SYNC_ATTEMPTS) {
        sale.status = 'needs_review';
        sale.errorMessage = 'Sin conexión tras varios intentos';
      }
      await updatePendingSaleRecord(sale);
    }
  }
}

self.addEventListener('sync', (event) => {
  if (event.tag === 'sale-sync') {
    event.waitUntil(replayPendingSales());
  }
});

// Manual trigger for browsers without Background Sync support (iOS Safari):
// application.js posts a message here on the 'online' event.
self.addEventListener('message', (event) => {
  if (event.data === 'replay-pending-sales') {
    event.waitUntil(replayPendingSales());
  }
});

self.addEventListener("push", (event) => {
  if (!event.data) return;

  let data = {};
  try {
    data = event.data.json();
  } catch (_e) {
    data = { title: "FinancePY", body: event.data.text() };
  }

  const title = data.title || "FinancePY";
  const options = {
    body: data.body || "",
    icon: "/android-chrome-192x192.png",
    badge: "/favicon-32x32.png",
    tag: data.tag || "financepy-reminder",
    data: { url: data.url || "/" }
  };

  event.waitUntil(self.registration.showNotification(title, options));
});

self.addEventListener("notificationclick", (event) => {
  event.notification.close();
  const targetUrl = (event.notification.data && event.notification.data.url) || "/";

  event.waitUntil(
    clients.matchAll({ type: "window", includeUncontrolled: true }).then((clientList) => {
      for (const client of clientList) {
        const clientPath = new URL(client.url).pathname;
        if (clientPath === targetUrl && "focus" in client) {
          return client.focus();
        }
      }

      if (clients.openWindow) {
        return clients.openWindow(targetUrl);
      }
    })
  );
});
