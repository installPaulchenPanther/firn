// Lawinenbericht (EAWS, CAAMLv6, deutsch) von avalanche.report, Ampel wie in Lawine.swift und Risiko.swift.
import { EAWS_CODES, sektorIndex } from "./daten.js";

export const BERICHTE = ["AT-02", "SI", "IT-36", "IT-34", "IT-32-BZ", "AT-07"];
export const WALDGRENZE = 1900;
export const STUFEN_NAMEN = ["Keine Angabe", "Gering", "Mäßig", "Erheblich", "Groß", "Sehr groß"];
export const STUFEN_FARBEN = ["#3A3B40", "#CCFF66", "#FFFF00", "#FF9900", "#FF0000", "#8B0000"];
export const stufenName = (s) => STUFEN_NAMEN[Math.max(0, Math.min(5, s))];
export const aufStufe = (s) => (s === 5 || s === 0 ? "#fff" : "#0B0B0D");

export function stufe(wert) {
  return { low: 1, moderate: 2, considerable: 3, high: 4, very_high: 5 }[wert] ?? 0;
}

/** Richtwert der Hangneigung je Gefahrenstufe (Lesehilfe nach der elementaren Reduktionsmethode) */
export function referenzwinkel(s) {
  return { 1: 40, 2: 39, 3: 34, 4: 29, 5: 0 }[s] ?? 40;
}

const PROBLEME = {
  new_snow: "Neuschnee",
  wind_slab: "Triebschnee",
  persistent_weak_layers: "Altschnee",
  wet_snow: "Nassschnee",
  gliding_snow: "Gleitschnee",
  favourable_situation: "Günstige Situation",
  cornices: "Wechten",
  no_distinct_avalanche_problem: "Kein ausgeprägtes Problem",
};
export const problemName = (typ) => PROBLEME[typ] ?? typ;

function grenze(s) {
  if (s == null) return null;
  if (s === "treeline") return WALDGRENZE;
  const n = parseFloat(s);
  return isNaN(n) ? null : n;
}

function passtHoehe(e, h) {
  if (!e) return true;
  const lo = grenze(e.lowerBound), hi = grenze(e.upperBound);
  if (lo != null && h < lo) return false;
  if (hi != null && h > hi) return false;
  return true;
}

export function hoehenText(e) {
  if (!e) return "alle Höhen";
  if (e.lowerBound) return "über " + (e.lowerBound === "treeline" ? "der Waldgrenze" : `${e.lowerBound} m`);
  if (e.upperBound) return "unter " + (e.upperBound === "treeline" ? "der Waldgrenze" : `${e.upperBound} m`);
  return "alle Höhen";
}

export const zeitText = (p) => ({ earlier: "vormittags", later: "nachmittags" }[p] ?? null);

export const maxStufe = (b) => Math.max(0, ...(b.dangerRatings || []).map((r) => stufe(r.mainValue)));

export function stufeBei(b, hoehe) {
  const passend = (b.dangerRatings || []).filter((r) => passtHoehe(r.elevation, hoehe));
  return passend.length ? Math.max(...passend.map((r) => stufe(r.mainValue))) : maxStufe(b);
}

export function hoehengrenze(b) {
  for (const r of b.dangerRatings || []) {
    const lo = grenze(r.elevation?.lowerBound);
    if (lo != null) return lo;
    const hi = grenze(r.elevation?.upperBound);
    if (hi != null) return hi;
  }
  return null;
}

export function stufeOben(b) {
  const g = hoehengrenze(b);
  return g == null ? maxStufe(b) : stufeBei(b, g + 1);
}

export function stufeUnten(b) {
  const g = hoehengrenze(b);
  return g == null ? maxStufe(b) : stufeBei(b, g - 1);
}

export const echteProbleme = (b) =>
  (b.avalancheProblems || []).filter((p) => p.problemType !== "favourable_situation" && p.problemType !== "no_distinct_avalanche_problem");

export function problemeBei(b, hoehe, exposition) {
  const code = EAWS_CODES[sektorIndex(exposition)];
  return echteProbleme(b).filter(
    (p) => passtHoehe(p.elevation, hoehe) && (!(p.aspects || []).length || p.aspects.includes(code))
  );
}

/** Texte von avalanche.report enthalten HTML-Umbrüche. Für die Anzeige in Absätze umwandeln. */
export function sauber(s) {
  if (!s) return null;
  let t = s.replace(/<br\s*\/?>/gi, "\n").replace(/<[^>]+>/g, "");
  const ta = document.createElement("textarea");
  ta.innerHTML = t;
  t = ta.value;
  const zeilen = t.split("\n").map((z) => z.trim());
  const out = [];
  for (const z of zeilen) if (!(z === "" && (out.length === 0 || out[out.length - 1] === ""))) out.push(z);
  const e = out.join("\n").trim();
  return e || null;
}

export const schlagzeile = (b) =>
  sauber(b.avalancheActivity?.highlights) ?? sauber(b.snowpackStructure?.highlights) ?? sauber(b.avalancheActivity?.comment);

// ---------- Laden ----------

function wienDatum(d) {
  return new Intl.DateTimeFormat("en-CA", { timeZone: "Europe/Vienna", year: "numeric", month: "2-digit", day: "2-digit" }).format(d);
}
function wienStunde(d) {
  return Number(new Intl.DateTimeFormat("de-AT", { timeZone: "Europe/Vienna", hour: "numeric", hourCycle: "h23" }).format(d));
}

export const lage = { bulletins: [], fuerTag: null, geladenAm: null, fehler: null };

function ausCache() {
  try {
    const c = JSON.parse(localStorage.getItem("firn.lawine") || "null");
    if (c?.bulletins) Object.assign(lage, { bulletins: c.bulletins, fuerTag: c.fuerTag, geladenAm: c.geladenAm });
  } catch {}
}
ausCache();

export function istAlt() {
  if (!lage.geladenAm) return true;
  const alter = Date.now() - lage.geladenAm;
  if (alter > 6 * 3600e3) return true;
  const morgen = wienDatum(new Date(Date.now() + 86400e3));
  return wienStunde(new Date()) >= 17 && lage.fuerTag !== morgen && alter > 15 * 60e3;
}

/** Ab 17 Uhr zuerst der Bericht für morgen, sonst heute, notfalls gestern. */
export async function laden(erzwingen = false) {
  if (!erzwingen && !istAlt() && lage.bulletins.length) return lage;
  const jetzt = Date.now();
  const tage = [];
  if (wienStunde(new Date()) >= 17) tage.push(wienDatum(new Date(jetzt + 86400e3)));
  tage.push(wienDatum(new Date(jetzt)), wienDatum(new Date(jetzt - 86400e3)));
  for (const d of tage) {
    try {
      const r = await fetch(`https://static.avalanche.report/eaws_bulletins/${d}/${d}-AT-02.de.json`);
      if (!r.ok) continue;
      let alle = (await r.json()).bulletins || [];
      const nachbarn = await Promise.all(
        BERICHTE.slice(1).map((reg) =>
          fetch(`https://static.avalanche.report/eaws_bulletins/${d}/${d}-${reg}.de.json`)
            .then((x) => (x.ok ? x.json() : { bulletins: [] }))
            .then((j) => j.bulletins || [])
            .catch(() => [])
        )
      );
      for (const n of nachbarn) alle = alle.concat(n);
      const gesehen = new Set();
      alle = alle.filter((b) => !gesehen.has(b.bulletinID) && gesehen.add(b.bulletinID));
      Object.assign(lage, { bulletins: alle, fuerTag: d, geladenAm: Date.now(), fehler: null });
      try {
        localStorage.setItem("firn.lawine", JSON.stringify({ bulletins: alle, fuerTag: d, geladenAm: lage.geladenAm }));
      } catch {}
      return lage;
    } catch {
      continue;
    }
  }
  lage.fehler = lage.bulletins.length ? "Keine Verbindung. Angezeigt wird der zuletzt gespeicherte Bericht." : "Kein Lawinenbericht erreichbar.";
  return lage;
}

export const bulletinFuerRegion = (id) => (id ? lage.bulletins.find((b) => b.regions.some((r) => r.regionID === id)) : null);

export function bulletinFuerTour(t) {
  for (const r of t.regionen || []) {
    const b = bulletinFuerRegion(r);
    if (b) return b;
  }
  return null;
}

export const kaernten = () => lage.bulletins.filter((b) => b.regions.some((r) => r.regionID.startsWith("AT-02")));

export function nachbarn(regionIds) {
  return lage.bulletins.filter(
    (b) => !b.regions.some((r) => r.regionID.startsWith("AT-02")) && b.regions.some((r) => regionIds.has(r.regionID))
  );
}

export function land(id) {
  if (id.startsWith("AT-02")) return "Kärnten";
  if (id.startsWith("AT-07")) return "Tirol";
  if (id.startsWith("SI")) return "Slowenien";
  if (id.startsWith("IT-36")) return "Friaul";
  if (id.startsWith("IT-34")) return "Venetien";
  if (id.startsWith("IT-32-BZ")) return "Südtirol";
  return id;
}

// ---------- Ampel ----------

export const AMPEL = {
  grau: { text: "Kein Bericht", farbe: "#7C7C82", rang: -1 },
  gruen: { text: "Unter dem Richtwert", farbe: "#30D158", rang: 0 },
  gelb: { text: "Nahe am Richtwert", farbe: "#FFB340", rang: 1 },
  rot: { text: "Steiler als der Richtwert", farbe: "#FF453A", rang: 2 },
};

export function bewerte(neigung, hoehe, exposition, b) {
  if (!b) return { ampel: "grau", stufe: 0, referenz: 40, probleme: [] };
  const s = stufeBei(b, hoehe);
  const ref = referenzwinkel(s);
  const pr = problemeBei(b, hoehe, exposition);
  let a = "gruen";
  if (neigung > ref) a = !pr.length && s < 3 ? "gelb" : "rot";
  else if (neigung > ref - 3) a = "gelb";
  if (s >= 4 && neigung >= 30) a = "rot";
  return { ampel: a, stufe: s, referenz: ref, probleme: pr };
}

/** Bewertet eine Tour. Ein Abschnitt zählt erst ab 50 m Länge. */
export function tourRisiko(p, b) {
  if (!b || p.length < 2) return { ampel: "grau", meterRot: 0, meterGelb: 0, maxStufe: 0, kritisch: null, probleme: [] };
  let meterRot = 0, meterGelb = 0, laufRot = 0, laufGelb = 0, maxRot = 0, maxGelb = 0, ms = 0;
  let kritisch = null, bester = -Infinity;
  const probleme = new Map();
  for (let i = 1; i < p.length; i++) {
    const q = p[i];
    const seg = q.distanz - p[i - 1].distanz;
    const w = bewerte(q.neigung, q.hoehe, q.exposition, b);
    ms = Math.max(ms, w.stufe);
    for (const pr of w.probleme) probleme.set(pr.problemType, pr);
    const ueber = q.neigung - w.referenz;
    if (ueber > bester) { bester = ueber; kritisch = q; }
    if (w.ampel === "rot") { meterRot += seg; laufRot += seg; laufGelb += seg; }
    else if (w.ampel === "gelb") { meterGelb += seg; laufGelb += seg; laufRot = 0; }
    else { laufRot = 0; laufGelb = 0; }
    maxRot = Math.max(maxRot, laufRot);
    maxGelb = Math.max(maxGelb, laufGelb);
  }
  const ampel = maxRot >= 50 ? "rot" : maxGelb >= 50 ? "gelb" : "gruen";
  return { ampel, meterRot, meterGelb, maxStufe: ms, kritisch, probleme: [...probleme.values()] };
}

export function neigungsKlasse(g) {
  if (g < 30) return 0;
  if (g < 35) return 1;
  if (g < 40) return 2;
  if (g < 45) return 3;
  return 4;
}
export const NEIGUNG_FARBEN = ["#7FD4FF", "#FFD60A", "#FF9F0A", "#FF453A", "#BF5AF2"];
export const NEIGUNG_LINIE = ["#30D158", "#FFD60A", "#FF9F0A", "#FF453A", "#BF5AF2"];
