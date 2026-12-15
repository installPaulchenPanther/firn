// Gemeinsamer Zustand der Web-App
export const Z = {
  paket: null,          // Datenpaket mit allen Touren
  touren: [],
  tourById: new Map(),
  regionen: [],         // Mikroregionen [{id, name, polygone}]
  regionById: new Map(),
};

export function setzePaket(p) {
  Z.paket = p;
  Z.touren = p?.touren ?? [];
  Z.tourById = new Map(Z.touren.map((t) => [t.id, t]));
}

export function regionName(id) {
  if (!id) return "Ohne Lawinenregion";
  return Z.regionById.get(id)?.name ?? id;
}

/** Hilfe zum Bauen von Elementen: el("div.klasse", {attr}, kinder...) */
export function el(tag, attrs = {}, ...kinder) {
  const [name, ...klassen] = tag.split(".");
  const e = document.createElement(name || "div");
  if (klassen.length) e.className = klassen.join(" ");
  for (const [k, v] of Object.entries(attrs || {})) {
    if (v == null || v === false) continue;
    if (k.startsWith("on")) e.addEventListener(k.slice(2), v);
    else if (k === "style" && typeof v === "object") Object.assign(e.style, v);
    else if (k === "html") e.innerHTML = v;
    else e.setAttribute(k, v === true ? "" : v);
  }
  for (const k of kinder.flat()) {
    if (k == null || k === false) continue;
    e.append(k instanceof Node ? k : document.createTextNode(String(k)));
  }
  return e;
}

/** Inhalt ersetzen, leere Teile (null, false) weglassen */
export function fuellen(box, ...kinder) {
  box.replaceChildren(...kinder.flat().filter((k) => k != null && k !== false));
}
