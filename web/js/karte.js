// Karte: basemap.at, Hangneigung aus dem Geländemodell (Mapterhorn, in Kärnten das 1-m-DGM des Landes),
// Touren nach Schwierigkeit, Lawinenlage nach Mikroregion, 3D. Klick ins Gelände zeigt Neigung, Höhe, Exposition und Lage.
/* global maplibregl */
import { Z, el, regionName, fuellen } from "./zustand.js";
import { punkte, klasse, KLASSEN_FARBEN, KLASSEN_NAMEN, hoehenmeter, gipfelHoehe, grenzen, enthaelt, zahl, meterText, sektor } from "./daten.js";
import * as L from "./lawine.js";
import { stufenKachel, rose, problemZeile } from "./teile.js";

let map = null;
const z = { grund: "ortho", neigung: true, lawine: false, touren: true, dreiD: false };
let auswahl = null;

// ---------- Geländemodell ----------

const DEM = (zz, x, y) => `https://tiles.mapterhorn.com/${zz}/${x}/${y}.webp`;
const demCache = new Map();

function demKachel(zz, x, y) {
  const k = `${zz}/${x}/${y}`;
  if (demCache.has(k)) return demCache.get(k);
  const p = (async () => {
    const r = await fetch(DEM(zz, x, y));
    if (!r.ok) throw new Error("Geländekachel " + r.status);
    const bmp = await createImageBitmap(await r.blob());
    const c = new OffscreenCanvas(bmp.width, bmp.height);
    const ctx = c.getContext("2d", { willReadFrequently: true });
    ctx.drawImage(bmp, 0, 0);
    const d = ctx.getImageData(0, 0, bmp.width, bmp.height).data;
    const e = new Float32Array(bmp.width * bmp.height);
    for (let i = 0; i < e.length; i++) e[i] = d[4 * i] * 256 + d[4 * i + 1] + d[4 * i + 2] / 256 - 32768;
    return { w: bmp.width, h: bmp.height, e };
  })();
  demCache.set(k, p);
  p.catch(() => demCache.delete(k));
  if (demCache.size > 160) demCache.delete(demCache.keys().next().value);
  return p;
}

const kachelLat = (y, zz) => (Math.atan(Math.sinh(Math.PI - (2 * Math.PI * y) / 2 ** zz)) * 180) / Math.PI;

function kachelVon(lng, lat, zz) {
  const n = 2 ** zz;
  const x = ((lng + 180) / 360) * n;
  const r = (lat * Math.PI) / 180;
  const y = ((1 - Math.log(Math.tan(r) + 1 / Math.cos(r)) / Math.PI) / 2) * n;
  return { x, y };
}

/** Binomialfilter 3x3 (etwa Gauß mit 1,2 px nach drei Durchgängen), Rand bleibt stehen */
function binomial(src, w, h) {
  const s = new Float32Array(src);
  for (let y = 1; y < h - 1; y++) {
    for (let x = 1; x < w - 1; x++) {
      const o = y * w + x;
      s[o] = (src[o - w - 1] + 2 * src[o - w] + src[o - w + 1] + 2 * src[o - 1] + 4 * src[o] + 2 * src[o + 1] + src[o + w - 1] + 2 * src[o + w] + src[o + w + 1]) / 16;
    }
  }
  return s;
}

/** Neigung in Grad nach Horn über d Pixel Abstand, wie rechneNeigung in Gelaende.swift */
function horn(e, w, h, x, y, d, m) {
  const at = (xx, yy) => e[Math.min(h - 1, Math.max(0, yy)) * w + Math.min(w - 1, Math.max(0, xx))];
  const a = at(x - d, y - d), b = at(x, y - d), c = at(x + d, y - d);
  const l = at(x - d, y), r = at(x + d, y);
  const g = at(x - d, y + d), hh = at(x, y + d), i = at(x + d, y + d);
  const acht = 8 * m * d;
  const dx = (c + 2 * r + i - (a + 2 * l + g)) / acht;
  const dy = (g + 2 * hh + i - (a + 2 * b + c)) / acht;
  return { neigung: (Math.atan(Math.hypot(dx, dy)) * 180) / Math.PI, dx, dy };
}

const NEIGUNG_RGB = [null, [255, 214, 10], [255, 159, 10], [255, 69, 58], [191, 90, 242]];
let leer = null;

async function leereKachel() {
  if (!leer) leer = await (await new OffscreenCanvas(1, 1).convertToBlob({ type: "image/png" })).arrayBuffer();
  return leer.slice(0);
}

// ---------- Rechnen im Hintergrund ----------

const arbeiter = [];
const offen = new Map();
let naechsteId = 1, reihum = 0;

function arbeiterStarten() {
  const n = Math.max(2, Math.min(6, (navigator.hardwareConcurrency || 4) - 1));
  for (let i = 0; i < n; i++) {
    const w = new Worker(new URL("./kachel-worker.js", import.meta.url));
    w.onmessage = (e) => {
      const f = offen.get(e.data.id);
      if (!f) return;
      offen.delete(e.data.id);
      f(e.data.daten);
    };
    arbeiter.push(w);
  }
}

function imHintergrund(auftrag, abbruch) {
  return new Promise((ok) => {
    const id = naechsteId++;
    offen.set(id, ok);
    arbeiter[reihum++ % arbeiter.length].postMessage({ id, ...auftrag });
    abbruch?.signal?.addEventListener("abort", () => { if (offen.delete(id)) ok(null); });
  });
}

/** Neigungskachel ab 30° in den Farben der App */
async function neigungKachel(params, abbruch) {
  const [zz, x, y] = params.url.slice("neigung://".length).split("/").map(Number);
  const daten = await imHintergrund({ art: "neigung", url: DEM(zz, x, y), z: zz, y }, abbruch);
  return { data: daten ?? (await leereKachel()) };
}

/** basemap.at hat außerhalb Österreichs weiße Flächen. Diese werden durchsichtig, darunter liegt Sentinel-2. */
async function grundKachel(params, abbruch) {
  const [name, zz, x, y] = params.url.slice("grund://".length).split("/");
  const url = GRUND[name].replace("{z}", zz).replace("{x}", x).replace("{y}", y);
  const daten = await imHintergrund({ art: "grund", url }, abbruch);
  return { data: daten ?? (await leereKachel()) };
}

/** Neigung, Höhe und Exposition an einem Punkt (Kachel Zoom 14, Abstand zwei Pixel, rund 13 m) */
async function gelaendeBei(lng, lat) {
  const zz = 14;
  const t = kachelVon(lng, lat, zz);
  const tx = Math.floor(t.x), ty = Math.floor(t.y);
  const dem = await demKachel(zz, tx, ty);
  const { w, h, e } = dem;
  const px = Math.min(w - 1, Math.floor((t.x - tx) * w)), py = Math.min(h - 1, Math.floor((t.y - ty) * h));
  const m = (40075016.686 * Math.cos((lat * Math.PI) / 180)) / (w * 2 ** zz);
  const glatt = binomial(binomial(binomial(e, w, h), w, h), w, h);
  const hn = horn(glatt, w, h, px, py, 3, m);
  const neigung = hn.neigung;
  const exposition = ((Math.atan2(-hn.dx, hn.dy) * 180) / Math.PI + 360) % 360;
  return { hoehe: e[py * w + px], neigung, exposition };
}

function regionBei(lng, lat) {
  for (const r of Z.regionen) {
    for (const poly of r.polygone) {
      if (poly[0] && enthaelt(poly[0], lat, lng) && !poly.slice(1).some((loch) => enthaelt(loch, lat, lng))) return r;
    }
  }
  return null;
}

// ---------- Daten für die Karte ----------

function tourPunkte() {
  return {
    type: "FeatureCollection",
    features: Z.touren.map((t) => ({
      type: "Feature",
      geometry: { type: "Point", coordinates: [t.start[1], t.start[0]] },
      properties: { id: t.id, name: t.name, farbe: KLASSEN_FARBEN[klasse(t)], hm: `${zahl(hoehenmeter(t))} hm` },
    })),
  };
}

function tourLinien() {
  return {
    type: "FeatureCollection",
    features: Z.touren.map((t) => ({
      type: "Feature",
      geometry: { type: "LineString", coordinates: t.track.map((p) => [p[1], p[0]]) },
      properties: { id: t.id, farbe: KLASSEN_FARBEN[klasse(t)] },
    })),
  };
}

/** Track der Auswahl in Abschnitten nach Steilheit */
function auswahlLinie(t) {
  if (!t) return { type: "FeatureCollection", features: [] };
  const p = punkte(t);
  const f = [];
  let start = 0;
  for (let i = 1; i <= p.length; i++) {
    const k0 = L.neigungsKlasse(p[start].neigung);
    if (i === p.length || L.neigungsKlasse(p[i].neigung) !== k0) {
      const stueck = p.slice(start, Math.min(i + 1, p.length)).map((q) => [q.lon, q.lat]);
      if (stueck.length > 1) f.push({ type: "Feature", geometry: { type: "LineString", coordinates: stueck }, properties: { farbe: L.NEIGUNG_LINIE[k0] } });
      start = i;
    }
  }
  return { type: "FeatureCollection", features: f };
}

function lawinenFlaechen() {
  return {
    type: "FeatureCollection",
    features: Z.regionen.map((r) => {
      const b = L.bulletinFuerRegion(r.id);
      return {
        type: "Feature",
        geometry: { type: "MultiPolygon", coordinates: r.polygone },
        properties: { id: r.id, stufe: b ? L.maxStufe(b) : 0 },
      };
    }),
  };
}

// ---------- Aufbau ----------

const GRUND = {
  ortho: "https://mapsneu.wien.gv.at/basemap/bmaporthofoto30cm/normal/google3857/{z}/{y}/{x}.jpeg",
  karte: "https://mapsneu.wien.gv.at/basemap/bmaphidpi/normal/google3857/{z}/{y}/{x}.jpeg",
  relief: "https://mapsneu.wien.gv.at/basemap/bmapgelaende/grau/google3857/{z}/{y}/{x}.jpeg",
};

function stil() {
  const raster = (url, max, attribution) => ({ type: "raster", tiles: [url], tileSize: 256, maxzoom: max, attribution });
  return {
    version: 8,
    glyphs: "https://demotiles.maplibre.org/font/{fontstack}/{range}.pbf",
    sources: {
      s2: raster("https://tiles.maps.eox.at/wmts/1.0.0/s2cloudless-2023_3857/default/g/{z}/{y}/{x}.jpg", 15,
        "Sentinel-2 cloudless by EOX (Copernicus Sentinel data 2023)"),
      ortho: raster("grund://ortho/{z}/{x}/{y}", 19, "basemap.at"),
      karte: raster("grund://karte/{z}/{x}/{y}", 19, "basemap.at"),
      relief: raster("grund://relief/{z}/{x}/{y}", 17, "basemap.at"),
      dem: { type: "raster-dem", tiles: [DEM("{z}", "{x}", "{y}")], tileSize: 512, encoding: "terrarium", maxzoom: 14, attribution: "Mapterhorn, DGM Kärnten (CC BY 4.0)" },
      neigung: { type: "raster", tiles: ["neigung://{z}/{x}/{y}"], tileSize: 256, minzoom: 12, maxzoom: 14 },
    },
    layers: [
      { id: "hintergrund", type: "background", paint: { "background-color": "#0B0B0D" } },
      { id: "s2", type: "raster", source: "s2" },
      { id: "ortho", type: "raster", source: "ortho" },
      { id: "karte", type: "raster", source: "karte", layout: { visibility: "none" } },
      { id: "relief", type: "raster", source: "relief", layout: { visibility: "none" } },
      { id: "neigung", type: "raster", source: "neigung", minzoom: 13, paint: { "raster-opacity": 0.55, "raster-resampling": "nearest" } },
    ],
  };
}

function ebenenAnlegen() {
  map.addSource("lawine", { type: "geojson", data: lawinenFlaechen() });
  map.addLayer({
    id: "lawine-flaeche", type: "fill", source: "lawine", layout: { visibility: "none" },
    paint: { "fill-color": ["match", ["get", "stufe"], 1, L.STUFEN_FARBEN[1], 2, L.STUFEN_FARBEN[2], 3, L.STUFEN_FARBEN[3], 4, L.STUFEN_FARBEN[4], 5, L.STUFEN_FARBEN[5], L.STUFEN_FARBEN[0]], "fill-opacity": 0.32 },
  });
  map.addLayer({ id: "lawine-rand", type: "line", source: "lawine", layout: { visibility: "none" }, paint: { "line-color": "#0B0B0D", "line-width": 1, "line-opacity": 0.6 } });

  map.addSource("linien", { type: "geojson", data: tourLinien() });
  map.addLayer({ id: "linien-rand", type: "line", source: "linien", minzoom: 11, layout: { "line-cap": "round", "line-join": "round" }, paint: { "line-color": "#0B0B0D", "line-width": 4, "line-opacity": 0.6 } });
  map.addLayer({ id: "linien", type: "line", source: "linien", minzoom: 11, layout: { "line-cap": "round", "line-join": "round" }, paint: { "line-color": ["get", "farbe"], "line-width": 2, "line-opacity": 0.9 } });

  map.addSource("auswahl", { type: "geojson", data: auswahlLinie(null) });
  map.addLayer({ id: "auswahl-rand", type: "line", source: "auswahl", layout: { "line-cap": "round", "line-join": "round" }, paint: { "line-color": "#ffffff", "line-width": ["interpolate", ["linear"], ["zoom"], 10, 5, 15, 9] } });
  map.addLayer({ id: "auswahl", type: "line", source: "auswahl", layout: { "line-cap": "round", "line-join": "round" }, paint: { "line-color": ["get", "farbe"], "line-width": ["interpolate", ["linear"], ["zoom"], 10, 3, 15, 5.5] } });

  map.addSource("touren", { type: "geojson", data: tourPunkte(), cluster: true, clusterMaxZoom: 10, clusterRadius: 42 });
  map.addLayer({ id: "gruppe", type: "circle", source: "touren", filter: ["has", "point_count"], paint: { "circle-color": "#17181C", "circle-radius": ["step", ["get", "point_count"], 14, 10, 18, 30, 22], "circle-stroke-color": "#7FD4FF", "circle-stroke-width": 2 } });
  map.addLayer({ id: "gruppe-zahl", type: "symbol", source: "touren", filter: ["has", "point_count"], layout: { "text-field": ["get", "point_count_abbreviated"], "text-font": ["Open Sans Semibold"], "text-size": 13 }, paint: { "text-color": "#F5F5F7" } });
  map.addLayer({ id: "punkt", type: "circle", source: "touren", filter: ["!", ["has", "point_count"]], paint: { "circle-color": ["get", "farbe"], "circle-radius": ["interpolate", ["linear"], ["zoom"], 8, 5, 13, 8], "circle-stroke-color": "#0B0B0D", "circle-stroke-width": 2.5 } });
  map.addLayer({
    id: "punkt-name", type: "symbol", source: "touren", minzoom: 11.5, filter: ["!", ["has", "point_count"]],
    layout: { "text-field": ["format", ["get", "name"], {}, "\n", {}, ["get", "hm"], { "font-scale": 0.85 }], "text-font": ["Open Sans Semibold"], "text-size": 12, "text-offset": [0, 1.1], "text-anchor": "top", "text-max-width": 12 },
    paint: { "text-color": "#F5F5F7", "text-halo-color": "#0B0B0D", "text-halo-width": 1.6 },
  });
}

function sichtbar(id, an) {
  if (map.getLayer(id)) map.setLayoutProperty(id, "visibility", an ? "visible" : "none");
}

function zustandAnwenden() {
  for (const g of Object.keys(GRUND)) sichtbar(g, z.grund === g);
  sichtbar("neigung", z.neigung);
  sichtbar("lawine-flaeche", z.lawine);
  sichtbar("lawine-rand", z.lawine);
  for (const id of ["gruppe", "gruppe-zahl", "punkt", "punkt-name", "linien", "linien-rand"]) sichtbar(id, z.touren);
  if (z.dreiD) {
    map.setTerrain({ source: "dem", exaggeration: 1.25 });
    if (map.getPitch() < 30) map.easeTo({ pitch: 60, duration: 600 });
  } else {
    map.setTerrain(null);
    if (map.getPitch() > 0) map.easeTo({ pitch: 0, bearing: 0, duration: 600 });
  }
  try { localStorage.setItem("firn.karte", JSON.stringify(z)); } catch {}
  werkzeugAktualisieren();
}

// ---------- Bedienung ----------

let werkzeug;

function werkzeugBauen() {
  const knopf = (text, aktiv, klick, titel) => el("button.schalter" + (aktiv ? ".an" : ""), { type: "button", onclick: klick, title: titel || null, "aria-pressed": aktiv ? "true" : "false" }, text);
  fuellen(werkzeug, 
    el("div.gruppe-knoepfe", { role: "group", "aria-label": "Grundkarte" },
      knopf("Foto", z.grund === "ortho", () => { z.grund = "ortho"; zustandAnwenden(); }),
      knopf("Karte", z.grund === "karte", () => { z.grund = "karte"; zustandAnwenden(); }),
      knopf("Relief", z.grund === "relief", () => { z.grund = "relief"; zustandAnwenden(); })),
    el("div.gruppe-knoepfe", { role: "group", "aria-label": "Ebenen" },
      knopf("Steilheit", z.neigung, () => { z.neigung = !z.neigung; zustandAnwenden(); }, "Hangneigung ab 30 Grad, sichtbar ab Zoom 13"),
      knopf("Lawinenlage", z.lawine, () => { z.lawine = !z.lawine; zustandAnwenden(); }),
      knopf("Touren", z.touren, () => { z.touren = !z.touren; zustandAnwenden(); }),
      knopf("3D", z.dreiD, () => { z.dreiD = !z.dreiD; zustandAnwenden(); })),
    z.neigung
      ? el("div.legende", {},
          ...[["30°", 1], ["35°", 2], ["40°", 3], ["45°", 4]].map(([t, k]) => el("span", {}, el("i", { style: { background: L.NEIGUNG_FARBEN[k] } }), t)),
          map && map.getZoom() < 13 ? el("em", {}, "Näher zoomen für die Steilheit") : null)
      : null
  );
}
const werkzeugAktualisieren = () => werkzeug && werkzeugBauen();

// ---------- Vorschau rechts ----------

let vorschau;

function vorschauZu() {
  vorschau.hidden = true;
  auswahl = null;
  map.getSource("auswahl")?.setData(auswahlLinie(null));
}

function vorschauTour(t) {
  auswahl = t;
  map.getSource("auswahl").setData(auswahlLinie(t));
  const b = L.bulletinFuerTour(t);
  const risiko = L.tourRisiko(punkte(t), b);
  const a = L.AMPEL[risiko.ampel];
  const k = klasse(t);
  fuellen(vorschau, 
    el("button.zu", { type: "button", "aria-label": "Schließen", onclick: vorschauZu }, "×"),
    el("p.ueberschrift", {}, t.gebirge || regionName(t.regionen?.[0])),
    el("h2", {}, t.name),
    el("div.kennzahlen", {},
      el("div", {}, el("span", {}, "Aufstieg"), el("b", {}, `${zahl(hoehenmeter(t))} hm`)),
      el("div", {}, el("span", {}, "Gipfel"), el("b", {}, `${zahl(gipfelHoehe(t))} m`)),
      el("div", {}, el("span", {}, "Länge"), el("b", {}, meterText(t.laengeM)))),
    el("div.kapseln", {},
      el("span.kapsel", { style: { "--farbe": KLASSEN_FARBEN[k] } }, el("i"), t.bewertung ? `${KLASSEN_NAMEN[k]} (${t.bewertung})` : KLASSEN_NAMEN[k]),
      el("span.kapsel", { style: { "--farbe": a.farbe } }, el("i"), a.text)),
    b ? el("div.zeile-stufe", {}, stufenKachel(risiko.maxStufe || L.maxStufe(b), 26), el("span", {}, `${L.stufenName(risiko.maxStufe || L.maxStufe(b))} entlang der Tour`)) : el("p.leise", {}, "Kein Lawinenbericht für diese Region geladen."),
    el("div.knoepfe", {},
      el("a.knopf.primaer", { href: `#/tour/${encodeURIComponent(t.id)}` }, "Tourseite"),
      el("button.knopf", { type: "button", onclick: () => map.fitBounds(grenzen(t), { padding: { top: 60, bottom: 60, left: 60, right: 420 }, maxZoom: 15, duration: 700 }) }, "Ganze Tour"))
  );
  vorschau.hidden = false;
}

async function vorschauPunkt(lng, lat) {
  auswahl = null;
  map.getSource("auswahl").setData(auswahlLinie(null));
  const r = regionBei(lng, lat);
  const b = r ? L.bulletinFuerRegion(r.id) : null;
  fuellen(vorschau, el("button.zu", { type: "button", "aria-label": "Schließen", onclick: vorschauZu }, "×"), el("p.leise", {}, "Gelände wird gelesen …"));
  vorschau.hidden = false;
  let g;
  try { g = await gelaendeBei(lng, lat); } catch { g = null; }
  const kopf = [el("button.zu", { type: "button", "aria-label": "Schließen", onclick: vorschauZu }, "×"), el("p.ueberschrift", {}, r ? `${L.land(r.id)} · ${r.name}` : "Außerhalb der Lawinenregionen")];
  if (!g) {
    fuellen(vorschau, ...kopf, el("p.leise", {}, "Für diesen Punkt gibt es keine Geländedaten."));
    return;
  }
  const w = L.bewerte(g.neigung, g.hoehe, g.exposition, b);
  const a = L.AMPEL[w.ampel];
  fuellen(vorschau, 
    ...kopf,
    el("div.kennzahlen", {},
      el("div", {}, el("span", {}, "Neigung"), el("b", { style: { color: g.neigung >= 30 ? L.NEIGUNG_FARBEN[L.neigungsKlasse(g.neigung)] : null } }, `${Math.round(g.neigung)}°`)),
      el("div", {}, el("span", {}, "Höhe"), el("b", {}, `${zahl(g.hoehe)} m`)),
      el("div", {}, el("span", {}, "Exposition"), el("b", {}, sektor(g.exposition)))),
    b
      ? el("div", {},
          el("div.zeile-stufe", {}, stufenKachel(w.stufe, 26), el("span", {}, `${L.stufenName(w.stufe)} in dieser Höhe, Richtwert ${w.referenz}°`)),
          el("div.kapseln", {}, el("span.kapsel", { style: { "--farbe": a.farbe } }, el("i"), a.text)),
          w.probleme.length ? el("div.probleme-klein", {}, el("p.ueberschrift", {}, "Trifft hier zu"), ...w.probleme.map((p) => problemZeile(p))) : el("p.leise", {}, "Kein Lawinenproblem für diese Höhe und Exposition."),
          el("a.knopf", { href: `#/lawine/${encodeURIComponent(b.bulletinID)}` }, "Ganzer Bericht"))
      : el("p.leise", {}, "Kein Lawinenbericht für diesen Punkt."),
    el("p.fein", {}, "Lesehilfe aus dem Geländemodell, keine Entscheidung.")
  );
}

// ---------- öffentlich ----------

export function karteZeigen() {
  if (map) {
    requestAnimationFrame(() => map.resize());
    return;
  }
  try { Object.assign(z, JSON.parse(localStorage.getItem("firn.karte") || "{}")); } catch {}
  arbeiterStarten();
  maplibregl.addProtocol("neigung", neigungKachel);
  maplibregl.addProtocol("grund", grundKachel);
  const box = document.getElementById("karte");
  werkzeug = el("div.kartenwerkzeug");
  vorschau = el("aside.vorschau", { hidden: true, "aria-live": "polite" });
  box.append(werkzeug, vorschau);
  map = new maplibregl.Map({
    container: "map",
    style: stil(),
    center: [13.85, 46.78],
    zoom: 8.2,
    maxPitch: 75,
    attributionControl: { compact: true },
  });
  map.addControl(new maplibregl.NavigationControl({ visualizePitch: true }), "bottom-right");
  map.addControl(new maplibregl.ScaleControl({ unit: "metric" }), "bottom-left");
  // Nicht auf "load" warten: das kommt erst, wenn alle Kacheln da sind
  map.once("style.load", () => {
    ebenenAnlegen();
    zustandAnwenden();
    const wunsch = new URLSearchParams(location.hash.split("?")[1] || "").get("tour");
    if (wunsch) tourAufKarte(wunsch);
  });
  map.on("zoomend", werkzeugAktualisieren);

  const zeiger = (id) => {
    map.on("mouseenter", id, () => (map.getCanvas().style.cursor = "pointer"));
    map.on("mouseleave", id, () => (map.getCanvas().style.cursor = ""));
  };
  ["punkt", "gruppe", "linien"].forEach(zeiger);

  map.on("click", (e) => {
    const f = map.queryRenderedFeatures(e.point, { layers: ["gruppe", "punkt", "linien"].filter((l) => map.getLayer(l)) });
    const gruppe = f.find((x) => x.layer.id === "gruppe");
    if (gruppe) {
      map.getSource("touren").getClusterExpansionZoom(gruppe.properties.cluster_id).then((zz) =>
        map.easeTo({ center: gruppe.geometry.coordinates, zoom: zz + 0.5 }));
      return;
    }
    const tour = f.find((x) => x.layer.id === "punkt" || x.layer.id === "linien");
    if (tour) { const t = Z.tourById.get(tour.properties.id); if (t) vorschauTour(t); return; }
    vorschauPunkt(e.lngLat.lng, e.lngLat.lat);
  });
  werkzeugBauen();
}

export function tourAufKarte(id) {
  const t = Z.tourById.get(id);
  if (!t || !map) return;
  const los = () => {
    vorschauTour(t);
    map.fitBounds(grenzen(t), { padding: { top: 60, bottom: 60, left: 60, right: 420 }, maxZoom: 15, duration: 0 });
  };
  if (map.getSource("auswahl")) los();
  else map.once("style.load", () => setTimeout(los, 0));
}

/** Nach neuem Bericht oder neuen Tourdaten */
export function karteAktualisieren() {
  if (!map || !map.getSource("touren")) return;
  map.getSource("touren").setData(tourPunkte());
  map.getSource("linien").setData(tourLinien());
  map.getSource("lawine").setData(lawinenFlaechen());
  if (auswahl && !vorschau.hidden) vorschauTour(auswahl);
}
