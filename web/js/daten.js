// Tourdaten: Import aus "Skitouren-Daten.json" (OneDrive > Firn App), Speicher im Browser (IndexedDB),
// dieselben Hilfen wie in der iPhone-App (Modelle.swift, Geo.swift).

const DB_NAME = "firn";
const STORE = "kv";

function db() {
  return new Promise((ok, fehler) => {
    const r = indexedDB.open(DB_NAME, 1);
    r.onupgradeneeded = () => r.result.createObjectStore(STORE);
    r.onsuccess = () => ok(r.result);
    r.onerror = () => fehler(r.error);
  });
}

export async function speicherLesen(key) {
  const d = await db();
  return new Promise((ok, fehler) => {
    const r = d.transaction(STORE).objectStore(STORE).get(key);
    r.onsuccess = () => ok(r.result);
    r.onerror = () => fehler(r.error);
  });
}

export async function speicherSchreiben(key, wert) {
  const d = await db();
  return new Promise((ok, fehler) => {
    const t = d.transaction(STORE, "readwrite");
    t.objectStore(STORE).put(wert, key);
    t.oncomplete = () => ok();
    t.onerror = () => fehler(t.error);
  });
}

export async function paketLaden() {
  let gespeichert = null;
  try { gespeichert = (await speicherLesen("paket")) ?? null; } catch {}
  // "Firn starten.cmd" legt die Datei aus OneDrive > Firn App nach daten/privat (nie im Repository).
  // Ist sie da und neuer oder anders als der Stand im Browser, wird sie ohne Nachfrage übernommen.
  try {
    const r = await fetch("daten/privat/Skitouren-Daten.json", { cache: "no-store" });
    if (r.ok) {
      const neu = await r.json();
      if (Array.isArray(neu?.touren) && neu.touren.length &&
          (!gespeichert || gespeichert.erstellt !== neu.erstellt || gespeichert.touren?.length !== neu.touren.length)) {
        try { await speicherSchreiben("paket", neu); } catch {}
        return neu;
      }
    }
  } catch {}
  return gespeichert;
}

/** Prüft und speichert ein Datenpaket aus einer Datei. Gibt das Paket zurück oder wirft einen lesbaren Fehler. */
export async function paketImportieren(datei) {
  let paket;
  try {
    paket = JSON.parse(await datei.text());
  } catch {
    throw new Error("Die Datei ist kein gültiges JSON.");
  }
  if (!paket || !Array.isArray(paket.touren) || paket.touren.length === 0) {
    throw new Error("In der Datei stehen keine Touren. Gesucht ist Skitouren-Daten.json aus OneDrive > Firn App.");
  }
  const kaputt = paket.touren.filter((t) => !t.id || !t.name || !Array.isArray(t.track) || t.track.length < 2 || t.track.some((p) => !Array.isArray(p) || p.length < 5));
  if (kaputt.length) throw new Error(`${kaputt.length} Touren ohne Track oder Namen. Datei bitte neu erzeugen.`);
  await speicherSchreiben("paket", paket);
  return paket;
}

// ---------- Geo ----------

export const SEKTOREN = ["N", "NO", "O", "SO", "S", "SW", "W", "NW"];
export const EAWS_CODES = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"];

export function distanz(lat1, lon1, lat2, lon2) {
  const r = 6371000;
  const p1 = (lat1 * Math.PI) / 180, p2 = (lat2 * Math.PI) / 180;
  const dp = p2 - p1, dl = ((lon2 - lon1) * Math.PI) / 180;
  const h = Math.sin(dp / 2) ** 2 + Math.cos(p1) * Math.cos(p2) * Math.sin(dl / 2) ** 2;
  return 2 * r * Math.asin(Math.min(1, Math.sqrt(h)));
}

export function sektorIndex(grad) {
  const g = ((grad % 360) + 360) % 360;
  return Math.floor((g + 22.5) / 45) % 8;
}

export const sektor = (grad) => SEKTOREN[sektorIndex(grad)];

export function deutschAusEAWS(code) {
  const i = EAWS_CODES.indexOf(String(code).toUpperCase());
  return i >= 0 ? SEKTOREN[i] : code;
}

function kurzAusWort(wort) {
  const w = wort.toLowerCase().replace(/[- ]/g, "");
  const tab = { nord: "N", nordost: "NO", ost: "O", südost: "SO", suedost: "SO", süd: "S", sued: "S", südwest: "SW", suedwest: "SW", west: "W", nordwest: "NW" };
  if (tab[w]) return tab[w];
  if (SEKTOREN.includes(wort.toUpperCase())) return wort.toUpperCase();
  return "";
}

export function enthaelt(ring, lat, lon) {
  let drin = false;
  for (let i = 0, j = ring.length - 1; i < ring.length; j = i++) {
    const [xi, yi] = ring[i], [xj, yj] = ring[j];
    if (yi > lat !== yj > lat && lon < ((xj - xi) * (lat - yi)) / (yj - yi + 1e-12) + xi) drin = !drin;
  }
  return drin;
}

export const zahl = (n) => Math.round(n).toLocaleString("de-DE");
export const meterText = (m) => (m >= 1000 ? `${(m / 1000).toFixed(1).replace(".", ",")} km` : `${Math.round(m)} m`);

// ---------- Tour ----------

const punkteCache = new WeakMap();

/** Trackpunkte mit Strecke, Neigung über fünf Punkte geglättet (Median), auf 60° begrenzt. */
export function punkte(tour) {
  if (punkteCache.has(tour)) return punkteCache.get(tour);
  const roh = [];
  let d = 0, vorher = null;
  for (const p of tour.track) {
    if (p.length < 5) continue;
    if (vorher) d += distanz(vorher[0], vorher[1], p[0], p[1]);
    roh.push({ lat: p[0], lon: p[1], hoehe: p[2], neigung: p[3], exposition: p[4], distanz: d });
    vorher = p;
  }
  const out = roh.map((q, i) => {
    let n = q.neigung;
    if (roh.length > 4 && i >= 2 && i < roh.length - 2) {
      n = [roh[i - 2], roh[i - 1], q, roh[i + 1], roh[i + 2]].map((x) => x.neigung).sort((a, b) => a - b)[2];
    }
    return { ...q, neigung: Math.min(n, 60) };
  });
  punkteCache.set(tour, out);
  return out;
}

export const hoehenmeter = (t) => t.hoehenmeter ?? t.aufstiegTrackM;
export const gipfelHoehe = (t) => t.gipfelhoehe ?? t.hoechsterPunktM;

export function expositionen(t) {
  if (t.ausrichtung) {
    return t.ausrichtung.split(/[,/]/).map((s) => kurzAusWort(s.trim())).filter(Boolean);
  }
  const p = punkte(t);
  if (!p.length) return [];
  const hs = p.map((q) => q.hoehe);
  const lo = Math.min(...hs), hi = Math.max(...hs);
  const grenze = lo + (hi - lo) * 0.5;
  let sx = 0, sy = 0;
  for (const q of p) {
    if (q.hoehe >= grenze && q.neigung >= 20) {
      const g = q.neigung - 15;
      sx += g * Math.sin((q.exposition * Math.PI) / 180);
      sy += g * Math.cos((q.exposition * Math.PI) / 180);
    }
  }
  if (sx === 0 && sy === 0) return [];
  return [sektor(((Math.atan2(sx, sy) * 180) / Math.PI + 360) % 360)];
}

/** Klasse 1 bis 5 aus der Bewertung von bergsteigen.com, 0 = unbekannt (wie schwierigkeitsKlasse in Swift). */
export function klasse(t) {
  if (t.bewertung) {
    const werte = [];
    for (const teil of t.bewertung.split("/")) {
      const z = teil.trim().split("-").map((s) => parseFloat(s.trim())).filter((x) => !isNaN(x));
      if (z.length) werte.push(z.reduce((a, b) => a + b, 0) / z.length);
    }
    if (werte.length) {
      const m = Math.max(...werte);
      if (m <= 1.5) return 1;
      if (m <= 2) return 2;
      if (m <= 3) return 3;
      if (m <= 4) return 4;
      return 5;
    }
  }
  const s = (t.schwierigkeit || "").toLowerCase();
  if (s.startsWith("leicht")) return 2;
  if (s.startsWith("mittel")) return 3;
  if (s.startsWith("schwer") || s.startsWith("sehr")) return 4;
  return 0;
}

export const KLASSEN_NAMEN = ["unbekannt", "sehr leicht", "leicht", "mittel", "schwer", "sehr schwer"];
export const KLASSEN_FARBEN = ["#8E8E93", "#30D158", "#0A84FF", "#FF9F0A", "#FF453A", "#BF5AF2"];

export function normalisiere(s) {
  return (s || "")
    .toLowerCase()
    .normalize("NFD")
    .replace(/[̀-ͯ]/g, "")
    .replace(/ß/g, "ss")
    .replace(/ae/g, "a").replace(/oe/g, "o").replace(/ue/g, "u")
    .replace(/-/g, " ");
}

export function suchText(t) {
  const b = t.beschreibung || {};
  return normalisiere([t.name, t.berg, t.gebirge, b.talort, b.ausgangspunkt].filter(Boolean).join(" "));
}

export function passt(t, suche) {
  const woerter = normalisiere(suche).split(" ").filter(Boolean);
  if (!woerter.length) return true;
  const heu = suchText(t);
  return woerter.every((w) => heu.includes(w));
}

export function gipfelPunkt(t) {
  return t.track.reduce((a, b) => (b[2] > a[2] ? b : a), t.track[0]);
}

export function grenzen(t) {
  let w = 180, s = 90, o = -180, n = -90;
  for (const p of t.track) {
    w = Math.min(w, p[1]); o = Math.max(o, p[1]);
    s = Math.min(s, p[0]); n = Math.max(n, p[0]);
  }
  return [[w, s], [o, n]];
}

/** GPX-Datei aus dem Track */
export function gpxText(t, mitWegpunkten = true) {
  const esc = (s) => String(s).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;");
  const pts = t.track.map((p) => `      <trkpt lat="${p[0].toFixed(6)}" lon="${p[1].toFixed(6)}"><ele>${p[2].toFixed(1)}</ele></trkpt>`).join("\n");
  const wpts = [];
  if (mitWegpunkten && t.skidepot?.length === 2) wpts.push(`  <wpt lat="${t.skidepot[0]}" lon="${t.skidepot[1]}"><name>Skidepot</name></wpt>`);
  return `<?xml version="1.0" encoding="UTF-8"?>
<gpx version="1.1" creator="Firn" xmlns="http://www.topografix.com/GPX/1/1">
  <metadata><name>${esc(t.name)}</name></metadata>
${wpts.join("\n")}
  <trk>
    <name>${esc(t.name)}</name>
    <trkseg>
${pts}
    </trkseg>
  </trk>
</gpx>
`;
}
