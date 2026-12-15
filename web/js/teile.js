// Kleine Bausteine wie in Bausteine.swift: Stufe, Höhenstufen, Expositionsrose, Lawinenproblem, Höhenprofil
import { el } from "./zustand.js";
import { EAWS_CODES, SEKTOREN, deutschAusEAWS, zahl, meterText } from "./daten.js";
import * as L from "./lawine.js";
import { begriffSpan, problemBegriff } from "./glossar.js";

const SVG = "http://www.w3.org/2000/svg";
function svg(tag, attrs = {}, ...kinder) {
  const e = document.createElementNS(SVG, tag);
  for (const [k, v] of Object.entries(attrs)) e.setAttribute(k, v);
  for (const k of kinder) if (k) e.append(k);
  return e;
}

export function stufenKachel(s, groesse = 28) {
  return el("span.stufe", {
    style: { width: groesse + "px", height: groesse + "px", background: L.STUFEN_FARBEN[s] ?? L.STUFEN_FARBEN[0], color: L.aufStufe(s), fontSize: groesse * 0.55 + "px" },
    title: `Gefahrenstufe ${s}, ${L.stufenName(s)}`,
  }, s > 0 ? String(s) : "–");
}

export const stufenZeile = (s) => el("span.stufen-zeile", {}, stufenKachel(s, 24), el("b", {}, L.stufenName(s)));

/** Berg-Symbol: Stufe oberhalb und unterhalb der Höhengrenze */
export function hoehenStufen(b) {
  const oben = L.stufeOben(b), unten = L.stufeUnten(b), g = L.hoehengrenze(b);
  const berg = "M0 34 L17 4 L24 13 L31 0 L44 34 Z";
  const s = svg("svg", { viewBox: "0 0 44 34", width: 44, height: 34, "aria-hidden": "true" },
    svg("defs", {}, svg("clipPath", { id: "oben-" + b.bulletinID }, svg("rect", { x: 0, y: 0, width: 44, height: 17 }))),
    svg("path", { d: berg, fill: L.STUFEN_FARBEN[unten] }),
    svg("path", { d: berg, fill: L.STUFEN_FARBEN[oben], "clip-path": `url(#oben-${b.bulletinID})` }),
    g != null ? svg("rect", { x: 0, y: 16.3, width: 44, height: 1.4, fill: "#0B0B0D" }) : null);
  const text = g != null && oben !== unten
    ? el("span", {}, el("b", {}, `über ${zahl(g)} m: ${oben}`), el("br"), el("span.leise", {}, `darunter: ${unten}`))
    : el("b", {}, `alle Höhen: ${oben}`);
  return el("div.hoehen-stufen", {}, s, text);
}

/** Expositionsrose mit acht Sektoren (EAWS-Codes) */
export function rose(aktiv, groesse = 46, farbe = "#FFB340") {
  const r = 20, c = 22;
  const s = svg("svg", { viewBox: "0 0 44 50", width: groesse, height: groesse * 50 / 44, role: "img", "aria-label": "Expositionen: " + aktiv.map(deutschAusEAWS).join(", ") });
  s.append(svg("text", { x: 22, y: 5.5, "text-anchor": "middle", "font-size": 6, "font-weight": 700, fill: "#8E8E93" }, document.createTextNode("N")));
  EAWS_CODES.forEach((code, i) => {
    const mitte = i * 45 - 90;
    const a1 = ((mitte - 22.5) * Math.PI) / 180, a2 = ((mitte + 22.5) * Math.PI) / 180;
    const x1 = c + r * Math.cos(a1), y1 = c + 6 + r * Math.sin(a1), x2 = c + r * Math.cos(a2), y2 = c + 6 + r * Math.sin(a2);
    s.append(svg("path", {
      d: `M${c} ${c + 6} L${x1.toFixed(2)} ${y1.toFixed(2)} A${r} ${r} 0 0 1 ${x2.toFixed(2)} ${y2.toFixed(2)} Z`,
      fill: aktiv.includes(code) ? farbe : "#1F2025", stroke: "#0B0B0D", "stroke-width": 1.2,
    }));
  });
  return s;
}

/** Lawinenproblem: Rose, Name (mit Erklärung), Expositionen, Höhe, Tageszeit */
export function problemZeile(p) {
  const kennung = problemBegriff(p.problemType);
  const name = kennung ? begriffSpan(L.problemName(p.problemType), kennung) : document.createTextNode(L.problemName(p.problemType));
  const info = [(p.aspects || []).map(deutschAusEAWS).join(" · "), L.hoehenText(p.elevation), L.zeitText(p.validTimePeriod)].filter(Boolean).join(", ");
  return el("div.problem", {}, rose(p.aspects || []), el("div", {}, el("b", {}, name), el("span.leise", {}, info)));
}

/** Höhenprofil mit Farben der Steilheit */
export function hoehenprofil(p) {
  if (p.length < 2) return el("p.leise", {}, "Kein Profil.");
  const B = 720, H = 200, rl = 44, ru = 22, ro = 10;
  const len = p[p.length - 1].distanz || 1;
  const hs = p.map((q) => q.hoehe);
  let lo = Math.min(...hs), hi = Math.max(...hs);
  const spanne = Math.max(100, hi - lo);
  lo -= spanne * 0.08; hi += spanne * 0.08;
  const X = (d) => rl + (d / len) * (B - rl - 4);
  const Y = (h) => ro + (1 - (h - lo) / (hi - lo)) * (H - ro - ru);
  const s = svg("svg", { viewBox: `0 0 ${B} ${H}`, class: "profil", role: "img", "aria-label": `Höhenprofil von ${zahl(Math.min(...hs))} bis ${zahl(Math.max(...hs))} m` });
  // Hilfslinien
  const schritt = [50, 100, 200, 250, 500].find((x) => (hi - lo) / x <= 5) ?? 500;
  for (let h = Math.ceil(lo / schritt) * schritt; h <= hi; h += schritt) {
    s.append(svg("line", { x1: rl, x2: B - 4, y1: Y(h), y2: Y(h), stroke: "rgba(255,255,255,.08)" }));
    s.append(svg("text", { x: rl - 6, y: Y(h) + 3.5, "text-anchor": "end", "font-size": 10, fill: "#8E8E93" }, document.createTextNode(zahl(h))));
  }
  // Fläche
  const flaeche = `M${X(0)} ${H - ru} ` + p.map((q) => `L${X(q.distanz).toFixed(1)} ${Y(q.hoehe).toFixed(1)}`).join(" ") + ` L${X(len)} ${H - ru} Z`;
  s.append(svg("path", { d: flaeche, fill: "rgba(127,212,255,.08)" }));
  // Linie nach Steilheit
  for (let i = 1; i < p.length; i++) {
    const k = L.neigungsKlasse(p[i].neigung);
    s.append(svg("line", { x1: X(p[i - 1].distanz), y1: Y(p[i - 1].hoehe), x2: X(p[i].distanz), y2: Y(p[i].hoehe), stroke: L.NEIGUNG_LINIE[k], "stroke-width": 3, "stroke-linecap": "round" }));
  }
  for (const d of [0, len / 2, len]) {
    s.append(svg("text", { x: Math.min(B - 30, Math.max(rl, X(d))), y: H - 6, "text-anchor": d === 0 ? "start" : d === len ? "end" : "middle", "font-size": 10, fill: "#8E8E93" }, document.createTextNode(meterText(d))));
  }
  return s;
}

export const SEKTOR_NAMEN = SEKTOREN;
