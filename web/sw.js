// Hält die App-Dateien und den zuletzt geladenen Bericht für den Start ohne Netz bereit.
const CACHE = "firn-v3";
const DATEIEN = ["./", "index.html", "stil.css", "manifest.webmanifest", "icon-192.png", "icon-512.png",
  "js/app.js", "js/daten.js", "js/glossar.js", "js/karte.js", "js/lawine.js", "js/seiten.js", "js/teile.js", "js/zustand.js", "js/saison.js", "js/kachel-worker.js",
  "daten/glossar.json", "daten/lawinenwissen.json", "daten/regionen.json",
  "https://unpkg.com/maplibre-gl@4.7.1/dist/maplibre-gl.js", "https://unpkg.com/maplibre-gl@4.7.1/dist/maplibre-gl.css"];

self.addEventListener("install", (e) => e.waitUntil(caches.open(CACHE).then((c) => c.addAll(DATEIEN)).then(() => self.skipWaiting())));
self.addEventListener("activate", (e) => e.waitUntil(
  caches.keys().then((k) => Promise.all(k.filter((n) => n !== CACHE).map((n) => caches.delete(n)))).then(() => self.clients.claim())));

// Eigene Dateien: erst Netz (damit Updates sofort da sind), sonst Speicher. Fremde Dienste laufen normal.
self.addEventListener("fetch", (e) => {
  const url = new URL(e.request.url);
  const eigen = url.origin === location.origin || url.hostname === "unpkg.com";
  // private Tourdaten nie in den Speicher des Service Workers
  if (!eigen || e.request.method !== "GET" || url.pathname.includes("/daten/privat/")) return;
  e.respondWith(fetch(e.request).then((r) => {
    const kopie = r.clone();
    caches.open(CACHE).then((c) => c.put(e.request, kopie));
    return r;
  }).catch(() => caches.match(e.request)));
});
