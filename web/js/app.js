// Firn für den PC: Navigation über die Adresse (#/karte, #/touren, #/tour/<id>, #/lawine, #/lawine/<id>, #/begriffe, #/wissen, #/mehr)
import { Z, setzePaket } from "./zustand.js";
import { paketLaden } from "./daten.js";
import * as L from "./lawine.js";
import { glossarLaden, glossarFensterStarten } from "./glossar.js";
import { karteZeigen, tourAufKarte, karteAktualisieren } from "./karte.js";
import { tourenSeite, lawinenSeite, begriffeSeite, wissenSeite, mehrSeite } from "./seiten.js";

const SEITEN = ["karte", "touren", "lawine", "mehr"];

function route() {
  const [pfad, query] = (location.hash.replace(/^#\/?/, "") || "karte").split("?");
  const [name, ...rest] = pfad.split("/");
  let id = null;
  try { id = rest.length ? decodeURIComponent(rest.join("/")) : null; } catch { id = rest.join("/"); }
  return { name, id, query: new URLSearchParams(query || "") };
}

function zeigen() {
  const r = route();
  const tab = r.name === "tour" ? "touren" : ["begriffe", "wissen"].includes(r.name) ? "lawine" : SEITEN.includes(r.name) ? r.name : "karte";
  for (const s of document.querySelectorAll(".seite")) s.hidden = s.id !== (r.name === "tour" ? "touren" : ["begriffe", "wissen"].includes(r.name) ? "begriffe" : tab);
  for (const a of document.querySelectorAll("nav a")) a.setAttribute("aria-current", a.dataset.tab === tab ? "page" : "false");
  const titel = { karte: "Karte", touren: "Touren", tour: "Tour", lawine: "Lawinenbericht", begriffe: "Begriffe erklärt", wissen: "Notfall und Lawinenwissen", mehr: "Mehr" }[r.name] || "Karte";
  document.title = `${titel} · Firn`;

  if (tab === "karte") {
    karteZeigen();
    const t = r.query.get("tour");
    if (t) tourAufKarte(t);
  } else if (r.name === "touren" || r.name === "tour") {
    tourenSeite(document.getElementById("touren"), r.name === "tour" ? r.id : null);
  } else if (r.name === "begriffe") {
    begriffeSeite(document.getElementById("begriffe"));
  } else if (r.name === "wissen") {
    wissenSeite(document.getElementById("begriffe"));
  } else if (tab === "lawine") {
    const kaernten = L.kaernten();
    if (!r.id && kaernten.length && window.innerWidth >= 960) {
      location.replace(`#/lawine/${encodeURIComponent(kaernten[0].bulletinID)}`);
      return;
    }
    lawinenSeite(document.getElementById("lawine"), r.id, () => berichtLaden(true), r.query.get("von"));
  } else if (tab === "mehr") {
    mehrSeite(document.getElementById("mehr"), () => { karteAktualisieren(); standZeigen(); });
  }
}

function standZeigen() {
  const s = document.getElementById("stand");
  s.textContent = Z.touren.length ? `${Z.touren.length} Touren` : "Keine Tourdaten";
}

async function berichtLaden(erzwingen = false) {
  await L.laden(erzwingen);
  karteAktualisieren();
  const r = route();
  if (r.name !== "karte") zeigen();
}

async function start() {
  glossarFensterStarten();
  const [paket, regionen] = await Promise.all([
    paketLaden(),
    fetch("daten/regionen.json").then((r) => r.json()).catch(() => []),
    glossarLaden().catch(() => null),
  ]);
  Z.regionen = regionen;
  Z.regionById = new Map(regionen.map((r) => [r.id, r]));
  if (paket) setzePaket(paket);
  standZeigen();
  window.addEventListener("hashchange", zeigen);
  zeigen();
  berichtLaden();
  // alle 30 Minuten prüfen, ob ein neuer Bericht da ist (ab 17 Uhr für morgen)
  setInterval(() => { if (L.istAlt()) berichtLaden(); }, 30 * 60e3);
  if ("serviceWorker" in navigator && (location.protocol === "https:" || location.hostname === "localhost")) navigator.serviceWorker.register("sw.js").catch(() => {});
}

start();
