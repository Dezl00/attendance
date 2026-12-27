"use strict";

const CACHE = "beyond-attendance-shell-v5";
const FILES = [
  "/offline.html", "/offline.css", "/offline.js", "/attendance-store.js",
  "/icon.svg", "/logo.svg", "/logo-dark.svg",
  "/apple-touch-icon.png", "/pwa-192.png", "/pwa-512.png", "/pwa-maskable.png",
  "/offline-fonts/arabic.woff2", "/offline-fonts/latin.woff2",
];

try {
  importScripts("https://www.gstatic.com/firebasejs/13.3.0/firebase-app-compat.js");
  importScripts("https://www.gstatic.com/firebasejs/13.3.0/firebase-messaging-compat.js", "/firebase-config.js");
  if (self.__BEYOND_FIREBASE?.projectId) {
    firebase.initializeApp(self.__BEYOND_FIREBASE);
    firebase.messaging().onBackgroundMessage(payload => {
      // FCM already displays notification payloads when the app is in the background.
      if (payload.notification) return;
      const notification = payload.notification || payload.data || {};
      const title = notification.title || "Beyond Attendance";
      return self.registration.showNotification(title, {
        body: notification.body || "",
        icon: notification.icon || "/pwa-192.png",
        image: notification.image,
        data: { link: payload.fcmOptions?.link || payload.data?.link || "/" },
      });
    });
  }
} catch { /* Firebase web messaging remains disabled until its public web config is set. */ }

self.addEventListener("notificationclick", event => {
  event.notification.close();
  // Notification payloads are data, not navigation authority: only a
  // same-origin path may be opened, never an external URL.
  let target = self.location.origin + "/";
  try {
    const parsed = new URL(event.notification.data?.link || "/", self.location.origin);
    if (parsed.origin === self.location.origin) target = parsed.href;
  } catch { /* keep the home target */ }
  event.waitUntil(self.clients.matchAll({ type: "window", includeUncontrolled: true }).then(clients => {
    for (const client of clients) if (client.url.startsWith(self.location.origin)) return client.focus();
    return self.clients.openWindow(target);
  }));
});

self.addEventListener("install", event => {
  event.waitUntil((async () => {
    const cache = await caches.open(CACHE);
    await cache.addAll(FILES.map(path => new Request(path, { cache: "reload", credentials: "omit" })));
    await self.skipWaiting();
  })());
});

self.addEventListener("activate", event => {
  event.waitUntil((async () => {
    for (const key of await caches.keys()) {
      if (key.startsWith("beyond-attendance-shell-") && key !== CACHE) await caches.delete(key);
    }
    await self.clients.claim();
  })());
});

async function staticResponse(request, revalidate) {
  const cache = await caches.open(CACHE);
  const cached = await cache.match(request);
  if (cached && !revalidate) return cached;
  // Fixed-name shell files (offline.html, logos, fonts) are
  // stale-while-revalidate: serve the cache instantly, refresh it in
  // the background, so a deploy is picked up without a manual cache
  // version bump. Fingerprinted /_next/static bundles stay
  // cache-first forever; their URL changes with their content.
  const network = fetch(request).then(async response => {
    if (response.ok && response.type === "basic") {
      await cache.put(request, response.clone());
    }
    return response;
  });
  if (cached) {
    network.catch(() => {});
    return cached;
  }
  return network;
}

async function navigationResponse(request) {
  const controller = new AbortController();
  const timeout = setTimeout(() => controller.abort(), 7000);
  try {
    return await fetch(request, { signal: controller.signal, cache: "no-store" });
  } catch {
    const offline = await (await caches.open(CACHE)).match("/offline.html");
    return offline ?? Response.error();
  } finally {
    clearTimeout(timeout);
  }
}

self.addEventListener("fetch", event => {
  const request = event.request;
  const url = new URL(request.url);
  if (request.method !== "GET" || url.origin !== self.location.origin) return;
  if (url.pathname.startsWith("/api/")) return;
  if (request.mode === "navigate") {
    event.respondWith(navigationResponse(request));
    return;
  }
  // Next.js fingerprinted bundles and the public offline shell contain no account data.
  const bundle = url.pathname.startsWith("/_next/static/") && /\.(?:js|css|woff2?|ttf)$/.test(url.pathname);
  if (FILES.includes(url.pathname)) event.respondWith(staticResponse(request, true));
  else if (bundle) event.respondWith(staticResponse(request, false));
});
