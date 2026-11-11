"use strict";

const CACHE = "beyond-attendance-shell-v1";
const FILES = [
  "/offline.html", "/offline.css", "/offline.js", "/attendance-store.js",
  "/icon.svg", "/logo.svg", "/logo-dark.svg",
  "/apple-touch-icon.png", "/pwa-192.png", "/pwa-512.png", "/pwa-maskable.png",
  "/offline-fonts/arabic.woff2", "/offline-fonts/latin.woff2",
];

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

async function staticResponse(request) {
  const cache = await caches.open(CACHE);
  const cached = await cache.match(request);
  if (cached) return cached;
  const response = await fetch(request);
  if (response.ok && response.type === "basic") await cache.put(request, response.clone());
  return response;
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
  if (FILES.includes(url.pathname) || bundle) event.respondWith(staticResponse(request));
});
