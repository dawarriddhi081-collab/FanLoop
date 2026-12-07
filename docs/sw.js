// Network first, so updates show straight away; the cache is only an offline fallback.
const CACHE = "fanloop-v1";

self.addEventListener("install", () => self.skipWaiting());
self.addEventListener("activate", (event) => event.waitUntil(self.clients.claim()));

self.addEventListener("fetch", (event) => {
  const request = event.request;
  // Never cache anything from Supabase or other sites.
  if (request.method !== "GET" || new URL(request.url).origin !== self.location.origin) return;
  event.respondWith(
    fetch(request, { cache: "no-cache" }) // always check the server for a newer copy
      .then((response) => {
        if (response.ok) {
          const copy = response.clone();
          caches.open(CACHE).then((cache) => cache.put(request, copy));
        }
        return response;
      })
      .catch(() => caches.match(request, { ignoreSearch: true }))
  );
});

// Phone notifications.
self.addEventListener("push", (event) => {
  let note = {};
  try { note = event.data.json(); } catch (e) { /* show a plain one */ }
  event.waitUntil(self.registration.showNotification(note.title || "Fan Loop", {
    body: note.body || "",
    icon: "icons/icon-192.png",
    badge: "icons/icon-192.png",
  }));
});

self.addEventListener("notificationclick", (event) => {
  event.notification.close();
  const app = new URL("app/", self.registration.scope).href;
  event.waitUntil(self.clients.matchAll({ type: "window", includeUncontrolled: true }).then((open) => {
    const existing = open.find((client) => client.url.startsWith(app));
    return existing ? existing.focus() : self.clients.openWindow(app + "index.html");
  }));
});
