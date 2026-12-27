// Seiten: Touren (Liste und Tourseite), Lawinenbericht, Begriffe, Mehr
import { Z, el, regionName, setzePaket, fuellen } from "./zustand.js";
import * as D from "./daten.js";
import * as L from "./lawine.js";
import { glossarText, begriffe, teile } from "./glossar.js";
import { stufenKachel, stufenZeile, hoehenStufen, problemZeile, hoehenprofil } from "./teile.js";
import { wannFahren } from "./saison.js";

const leise = (t) => el("p.leise", {}, t);
const flaeche = (...k) => el("section.flaeche", {}, ...k);
const ueberschrift = (t) => el("p.ueberschrift", {}, t);

// ================= Touren =================

const filter = { suche: "", klassen: new Set(), hm: "alle", gebirge: "", expo: new Set(), ampel: "alle", geprueft: false, sort: "name" };
const risikoCache = new Map();

function risiko(t) {
  const b = L.bulletinFuerTour(t);
  const k = `${t.id}|${b?.bulletinID ?? "-"}`;
  if (!risikoCache.has(k)) risikoCache.set(k, L.tourRisiko(D.punkte(t), b));
  return risikoCache.get(k);
}

// ohne Bericht ans Ende, wie in TourenListe.swift
const rang = (t) => (risiko(t).ampel === "grau" ? 9 : L.AMPEL[risiko(t).ampel].rang);

function gefiltert() {
  let liste = Z.touren.filter((t) => {
    if (!D.passt(t, filter.suche)) return false;
    if (filter.klassen.size && !filter.klassen.has(D.klasse(t))) return false;
    const hm = D.hoehenmeter(t);
    if (filter.hm === "800" && hm > 800) return false;
    if (filter.hm === "1200" && hm > 1200) return false;
    if (filter.hm === "1600" && hm > 1600) return false;
    if (filter.hm === "mehr" && hm <= 1600) return false;
    if (filter.gebirge && t.gebirge !== filter.gebirge) return false;
    if (filter.expo.size && !D.expositionen(t).some((e) => filter.expo.has(e))) return false;
    if (filter.geprueft && t.pruefung !== "gruen") return false;
    if (filter.ampel !== "alle") {
      const a = risiko(t).ampel;
      if (filter.ampel === "gruen" && a !== "gruen") return false;
      if (filter.ampel === "gelb" && !(a === "gruen" || a === "gelb")) return false;
    }
    return true;
  });
  const vgl = {
    name: (a, b) => a.name.localeCompare(b.name, "de"),
    hm: (a, b) => D.hoehenmeter(a) - D.hoehenmeter(b),
    gipfel: (a, b) => D.gipfelHoehe(b) - D.gipfelHoehe(a),
    ampel: (a, b) => rang(a) - rang(b) || a.name.localeCompare(b.name, "de"),
  }[filter.sort];
  return liste.sort(vgl);
}

function tourZeile(t, gewaehlt) {
  const k = D.klasse(t);
  const a = L.AMPEL[risiko(t).ampel];
  return el("a.tour-zeile" + (gewaehlt ? ".gewaehlt" : ""), { href: `#/tour/${encodeURIComponent(t.id)}`, style: { "--farbe": D.KLASSEN_FARBEN[k] } },
    el("span.rahmen", { title: D.KLASSEN_NAMEN[k] }),
    el("span.inhalt", {},
      el("b", {}, t.name),
      el("span.leise", {}, [t.gebirge, `${D.zahl(D.hoehenmeter(t))} hm`, `${D.zahl(D.gipfelHoehe(t))} m`, D.expositionen(t).join("/")].filter(Boolean).join(" · "))),
    risiko(t).ampel === "grau" ? null : el("span.ampel", { style: { background: a.farbe }, title: a.text }));
}

function filterLeiste(neuZeichnen) {
  const chip = (text, an, klick, farbe) =>
    el("button.chip" + (an ? ".an" : ""), { type: "button", onclick: klick, "aria-pressed": an ? "true" : "false", style: farbe ? { "--farbe": farbe } : null }, farbe ? el("i") : null, text);
  const umschalten = (set, w) => () => { set.has(w) ? set.delete(w) : set.add(w); neuZeichnen(); };
  const gebirge = [...new Set(Z.touren.map((t) => t.gebirge).filter(Boolean))].sort((a, b) => a.localeCompare(b, "de"));
  const auswahl = (wert, optionen, aendern, label) =>
    el("select", { "aria-label": label, onchange: (e) => { aendern(e.target.value); neuZeichnen(); } },
      ...optionen.map(([v, t]) => el("option", { value: v, selected: v === wert }, t)));
  return el("div.filter", {},
    el("div.chips", { role: "group", "aria-label": "Schwierigkeit" },
      ...[1, 2, 3, 4, 5].map((k) => chip(D.KLASSEN_NAMEN[k], filter.klassen.has(k), umschalten(filter.klassen, k), D.KLASSEN_FARBEN[k]))),
    el("div.chips", { role: "group", "aria-label": "Exposition" },
      ...D.SEKTOREN.map((s) => chip(s, filter.expo.has(s), umschalten(filter.expo, s)))),
    el("div.auswahlen", {},
      auswahl(filter.hm, [["alle", "Alle Höhenmeter"], ["800", "bis 800 hm"], ["1200", "bis 1.200 hm"], ["1600", "bis 1.600 hm"], ["mehr", "über 1.600 hm"]], (v) => (filter.hm = v), "Höhenmeter"),
      auswahl(filter.gebirge, [["", "Alle Gebirge"], ...gebirge.map((g) => [g, g])], (v) => (filter.gebirge = v), "Gebirge"),
      auswahl(filter.ampel, [["alle", "Jede Lawinenlage"], ["gelb", "Ampel grün oder gelb"], ["gruen", "Nur Ampel grün"]], (v) => (filter.ampel = v), "Lawinenlage heute"),
      auswahl(filter.sort, [["name", "Nach Name"], ["hm", "Wenig Höhenmeter zuerst"], ["gipfel", "Hohe Gipfel zuerst"], ["ampel", "Ampel grün zuerst"]], (v) => (filter.sort = v), "Sortierung"),
      el("label.haken", {}, el("input", { type: "checkbox", checked: filter.geprueft, onchange: (e) => { filter.geprueft = e.target.checked; neuZeichnen(); } }), "nur geprüfte Tracks")));
}

export function tourenSeite(box, gewaehltId) {
  if (!Z.touren.length) {
    fuellen(box, el("div.leer", {}, el("h2", {}, "Noch keine Tourdaten"),
      leise("Die Touren sind privat und nicht im Code. Laden Sie einmal die Datei Skitouren-Daten.json aus OneDrive > Firn App."),
      el("a.knopf.primaer", { href: "#/mehr" }, "Daten laden")));
    return;
  }
  let liste, zaehler, sucheFeld;
  const zeichnen = () => {
    const g = gefiltert();
    zaehler.textContent = `${g.length} von ${Z.touren.length} Touren`;
    fuellen(liste, ...g.map((t) => tourZeile(t, t.id === gewaehltId)));
    fuellen(filterBox, filterLeiste(zeichnen));
  };
  const filterBox = el("div");
  sucheFeld = el("input.suche", { type: "search", placeholder: "Tour, Gipfel, Talort suchen", value: filter.suche, "aria-label": "Touren suchen",
    oninput: (e) => { filter.suche = e.target.value; zeichnen(); } });
  zaehler = el("p.leise.zaehler");
  liste = el("nav.tour-liste", { "aria-label": "Touren" });
  const detail = el("div.detail-spalte");
  fuellen(box, el("div.zwei-spalten" + (gewaehltId ? ".mit-detail" : ""), {},
    el("div.liste-spalte", {}, sucheFeld, filterBox, zaehler, liste), detail));
  zeichnen();
  const t = gewaehltId ? Z.tourById.get(gewaehltId) : null;
  if (t) {
    tourSeite(detail, t);
    liste.querySelector(".gewaehlt")?.scrollIntoView({ block: "nearest" });
  } else {
    detail.append(el("div.leer", {}, leise("Tour links wählen.")));
  }
}

function tourSeite(box, t) {
  const p = D.punkte(t);
  const b = L.bulletinFuerTour(t);
  const r = risiko(t);
  const a = L.AMPEL[r.ampel];
  const k = D.klasse(t);
  const be = t.beschreibung || {};
  const steilste = Math.max(...p.map((q) => q.neigung));

  const stgMeldung = el("p.leise.stg-meldung", { "aria-live": "polite" });
  const wann = wannFahren(t, b);
  const gpx = () => {
    const blob = new Blob([D.gpxText(t)], { type: "application/gpx+xml" });
    const a2 = el("a", { href: URL.createObjectURL(blob), download: `${t.name.replace(/[\\/:*?"<>|]/g, "_")}.gpx` });
    document.body.append(a2); a2.click(); a2.remove();
  };

  const lawine = b
    ? flaeche(
        ueberschrift("Lawinenlage heute"),
        el("div.reihe", {}, stufenZeile(r.maxStufe || L.maxStufe(b)), hoehenStufen(b)),
        el("div.kapseln", {}, el("span.kapsel", { style: { "--farbe": a.farbe } }, el("i"), a.text)),
        el("p.leise", {}, r.meterRot || r.meterGelb
          ? `Steiler als der Richtwert: ${D.meterText(r.meterRot)}, nahe dran: ${D.meterText(r.meterGelb)}.`
          : "Der Track bleibt überall unter dem Richtwert der Hangneigung."),
        r.probleme.length ? el("div.probleme", {}, ueberschrift("Probleme auf der Tour"), ...r.probleme.map(problemZeile)) : null,
        L.schlagzeile(b) ? glossarText(L.schlagzeile(b), "gross") : null,
        el("a.knopf", { href: `#/lawine/${encodeURIComponent(b.bulletinID)}?von=${encodeURIComponent("tour/" + t.id)}` }, "Ganzer Bericht mit Erklärungen"))
    : flaeche(ueberschrift("Lawinenlage heute"), leise("Kein Lawinenbericht für diese Region geladen."));

  const abschnitt = (titel, text) => (text ? el("div.abschnitt", {}, el("h4", {}, titel), ...text.split("\n").filter(Boolean).map((z) => el("p", {}, z))) : null);
  const bilder = (be.bilder || []).slice(0, 24);

  fuellen(box, 
    el("a.zurueck", { href: "#/touren" }, "Alle Touren"),
    el("p.ueberschrift", {}, [t.gebirge, regionName(t.regionen?.[0])].filter(Boolean).join(" · ")),
    el("h1", {}, t.name),
    el("div.knoepfe", {},
      el("a.knopf.primaer", { href: `#/karte?tour=${encodeURIComponent(t.id)}` }, "Auf der Karte"),
      el("button.knopf", { type: "button", onclick: gpx }, "GPX laden"),
      t.url ? el("a.knopf", { href: t.url, target: "_blank", rel: "noopener" }, "Original") : null,
      el("button.knopf", { type: "button", onclick: () => skitourenguruBewerten(t, b, stgMeldung) }, "Bei Skitourenguru bewerten")),
    stgMeldung,
    el("div.kennzahlen.gross", {},
      el("div", {}, el("span", {}, "Aufstieg"), el("b", {}, `${D.zahl(D.hoehenmeter(t))} hm`)),
      el("div", {}, el("span", {}, "Gipfel"), el("b", {}, `${D.zahl(D.gipfelHoehe(t))} m`)),
      el("div", {}, el("span", {}, "Länge"), el("b", {}, D.meterText(t.laengeM))),
      el("div", {}, el("span", {}, "Steilste Stelle"), el("b", { style: { color: steilste >= 30 ? L.NEIGUNG_FARBEN[L.neigungsKlasse(steilste)] : null } }, `${Math.round(steilste)}°`)),
      el("div", {}, el("span", {}, "Exposition"), el("b", {}, D.expositionen(t).join(" / ") || "–")),
      el("div", {}, el("span", {}, "Schwierigkeit"), el("b", { style: { color: D.KLASSEN_FARBEN[k] } }, t.bewertung || D.KLASSEN_NAMEN[k]))),
    t.aufstiegszeit ? leise(`Aufstiegszeit laut Quelle: ${t.aufstiegszeit}`) : null,
    t.hinweis ? el("p.hinweis", {}, t.hinweis) : null,
    lawine,
    flaeche(ueberschrift("Höhenprofil nach Steilheit"), hoehenprofil(p),
      el("div.legende", {}, ...[["unter 30°", 0], ["30°", 1], ["35°", 2], ["40°", 3], ["45°", 4]].map(([tx, kk]) => el("span", {}, el("i", { style: { background: L.NEIGUNG_LINIE[kk] } }), tx)))),
    flaeche(ueberschrift("Wann fahren?"),
      el("p.zeit-empfehlung", {}, wann.zeit),
      el("ul.gruende", {}, ...wann.gruende.map((g) => el("li", {}, g))),
      wann.heute.length ? el("div", {}, el("h4", {}, "Heute"), el("ul.gruende", {}, ...wann.heute.map((g) => el("li", {}, g)))) : null,
      el("p.fein", {}, "Faustregeln aus Steilheit, Exposition, Höhe und Geländeform. Sie ersetzen nicht den Bericht und den Blick vor Ort.")),
    skitourenguruFlaeche(t, b),
    t.skidepotHinweis || t.skidepot
      ? flaeche(ueberschrift("Skidepot und Gehpassagen"), leise(t.skidepotHinweis || "Skidepot laut Skitourenguru."), t.skidepotQuelle ? el("p.fein", {}, `Quelle: ${t.skidepotQuelle}`) : null)
      : null,
    be.charakter || be.route || be.abfahrt
      ? flaeche(ueberschrift("Beschreibung"),
          abschnitt("Charakter", be.charakter), abschnitt("Aufstieg", be.route), abschnitt("Abfahrt", be.abfahrt),
          abschnitt("Anfahrt", be.anreise), abschnitt("Talort", be.talort), abschnitt("Ausgangspunkt", be.ausgangspunkt),
          be.autor || be.infostand ? el("p.fein", {}, [be.autor, be.infostand].filter(Boolean).join(" · ")) : null)
      : null,
    bilder.length
      ? flaeche(ueberschrift("Bilder"), el("div.bilder", {}, ...bilder.map((bi) =>
          el("a", { href: bi.url, target: "_blank", rel: "noopener noreferrer", title: bi.titel || "" },
            el("img", { src: bi.vorschau || bi.url, alt: bi.titel || t.name, loading: "lazy", referrerpolicy: "no-referrer", onerror: (e) => e.target.parentElement.remove() })))))
      : null,
    wetterFlaeche(t),
    el("p.fein", {}, "Lesehilfe, keine Entscheidung. Ersetzt keine Ausbildung und keine Notfallausrüstung.")
  );
  box.scrollTop = 0;
}

// ---------- Skitourenguru ----------

/** Was man bei Skitourenguru aus dem heutigen Bericht einstellt */
function stgWerte(b) {
  if (!b) return null;
  const g = L.hoehengrenze(b);
  const asp = [...new Set(L.echteProbleme(b).flatMap((p) => p.aspects || []))].map(D.deutschAusEAWS);
  return `Gefahrenstufe ${L.maxStufe(b)}${g != null ? `, kritische Höhe ab ${D.zahl(g)} m` : ""}${asp.length ? `, Hangrichtungen ${asp.join(", ")}` : ""}`;
}

async function skitourenguruBewerten(t, b, meldung) {
  // Fenster sofort öffnen, sonst blockiert der Browser es nach der Wartezeit
  const fenster = window.open("about:blank", "_blank");
  meldung.textContent = "Track wird an Skitourenguru übergeben …";
  try {
    const r = await fetch("api/skitourenguru", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ id: t.id, name: t.name, gpx: D.gpxText(t, false) }),
    });
    const j = await r.json().catch(() => ({}));
    if (!r.ok || !j.url) throw new Error(j.fehler || "Der Firn-Server antwortet nicht. Firn über \"Firn starten.cmd\" starten.");
    if (fenster) fenster.location.href = j.url; else window.open(j.url, "_blank");
    meldung.textContent = `Skitourenguru ist offen. Dort einstellen: ${stgWerte(b) ?? "Gefahrenstufe und Höhe aus dem Bericht"}. Dann „Start Bewertung“ klicken.`;
  } catch (e) {
    // Ersatz: GPX laden und die Seite zum Hochladen öffnen
    const blob = new Blob([D.gpxText(t, false)], { type: "application/gpx+xml" });
    const a2 = el("a", { href: URL.createObjectURL(blob), download: `${t.name.replace(/[\\/:*?"<>|]/g, "_")}.gpx` });
    document.body.append(a2); a2.click(); a2.remove();
    if (fenster) fenster.location.href = "https://www.skitourenguru.com/rating-view";
    meldung.textContent = `${e.message} Die GPX-Datei liegt jetzt in Downloads. Bei Skitourenguru auf „Lade GPX-File“ klicken und sie wählen.`;
  }
}

function skitourenguruFlaeche(t, b) {
  return flaeche(ueberschrift("Skitourenguru"),
    leise("Skitourenguru bewertet das Lawinenrisiko entlang der Route und markiert typisches Lawinengelände. Firn legt den Track als geheimen Gist auf GitHub ab und öffnet ihn dort. Geheim heißt: nicht gelistet, aber jeder mit der Adresse kann den Track sehen."),
    b ? el("p", {}, "Heute einstellen: ", el("b", {}, stgWerte(b))) : null,
    el("div.knoepfe", {},
      el("button.knopf.primaer", { type: "button", onclick: (e) => skitourenguruBewerten(t, b, e.target.closest(".flaeche").querySelector(".stg-meldung")) }, "Track bei Skitourenguru bewerten"),
      t.skitourenguru ? el("a.knopf", { href: t.skitourenguru, target: "_blank", rel: "noopener" }, "Diese Route bei Skitourenguru ansehen") : null),
    el("p.leise.stg-meldung", { "aria-live": "polite" }),
    t.skitourenguru ? null : el("p.fein", {}, "Diese Route ist nicht im offenen Routenarchiv von Skitourenguru. Die Bewertung des eigenen Tracks geht trotzdem."));
}

function wetterFlaeche(t) {
  const box = flaeche(ueberschrift("Bergwetter am Gipfel"), leise("Wetter wird geladen …"));
  const g = D.gipfelPunkt(t);
  const url = `https://api.open-meteo.com/v1/forecast?latitude=${g[0].toFixed(4)}&longitude=${g[1].toFixed(4)}&elevation=${Math.round(g[2])}` +
    "&hourly=temperature_2m,wind_speed_10m,wind_gusts_10m,snowfall,cloud_cover,freezing_level_height&timezone=Europe%2FVienna&forecast_days=3";
  fetch(url).then((r) => r.json()).then((w) => {
    const h = w.hourly;
    const jetzt = Date.now();
    const zeilen = [];
    for (let i = 0; i < h.time.length && zeilen.length < 12; i++) {
      const zeit = new Date(h.time[i]);
      if (zeit.getTime() < jetzt - 3600e3 || zeit.getHours() % 3 !== 0) continue;
      // fehlende Werte als Strich, nicht als 0
      const w = (v, f) => (v == null || Number.isNaN(v) ? "–" : f(v));
      zeilen.push(el("tr", {},
        el("td", {}, zeit.toLocaleString("de-AT", { weekday: "short", hour: "2-digit", minute: "2-digit" })),
        el("td", {}, w(h.temperature_2m[i], (v) => `${Math.round(v)}°`)),
        el("td", {}, w(h.wind_speed_10m[i], (v) => `${Math.round(v)}`) + w(h.wind_gusts_10m[i], (v) => ` (${Math.round(v)})`).replace(/^–$/, "")),
        el("td", {}, w(h.snowfall[i], (v) => (v > 0 ? `${v.toFixed(1).replace(".", ",")} cm` : "–"))),
        el("td", {}, w(h.cloud_cover[i], (v) => `${Math.round(v)} %`)),
        el("td", {}, w(h.freezing_level_height[i], (v) => `${D.zahl(v)} m`))));
    }
    fuellen(box, ueberschrift(`Bergwetter am Gipfel (${D.zahl(g[2])} m)`),
      el("div.tabelle-rahmen", {}, el("table.wetter", {},
        el("thead", {}, el("tr", {}, ...["Zeit", "Temp.", "Wind km/h (Böen)", "Neuschnee", "Wolken", "Nullgradgrenze"].map((x) => el("th", {}, x)))),
        el("tbody", {}, ...zeilen))),
      el("p.fein", {}, "Quelle: Open-Meteo (CC BY 4.0)"));
  }).catch(() => fuellen(box, ueberschrift("Bergwetter am Gipfel"), leise("Wetter gerade nicht erreichbar.")));
  return box;
}

// ================= Lawinenbericht =================

function bulletinKarte(b, gewaehlt) {
  const ids = new Set(Z.regionen.map((r) => r.id));
  const reg = b.regions.filter((r) => ids.has(r.regionID));
  const landName = reg[0] ? L.land(reg[0].regionID) : "";
  const namen = reg.map((r) => regionName(r.regionID)).join(" · ");
  return el("a.bulletin" + (gewaehlt ? ".gewaehlt" : ""), { href: `#/lawine/${encodeURIComponent(b.bulletinID)}` },
    el("div.reihe", {}, stufenZeile(L.maxStufe(b)), hoehenStufen(b)),
    L.echteProbleme(b).length ? el("div.kapseln", {}, ...L.echteProbleme(b).map((p) => el("span.kapsel.neutral", {}, L.problemName(p.problemType)))) : null,
    L.schlagzeile(b) ? el("p.schlagzeile", {}, L.schlagzeile(b)) : null,
    el("p.fein", {}, landName === "Kärnten" || !landName ? namen : `${landName}: ${namen}`));
}

function bulletinDetail(b) {
  const text = (titel, t) => {
    const h = L.sauber(t?.highlights), c = L.sauber(t?.comment);
    if (!h && !c) return null;
    return flaeche(ueberschrift(titel), h ? glossarText(h, "gross") : null, c ? glossarText(c) : null);
  };
  const g = L.hoehengrenze(b);
  const oben = L.stufeOben(b), unten = L.stufeUnten(b);
  const ver = b.publicationTime ? new Date(b.publicationTime) : null;
  const bis = b.validTime?.endTime ? new Date(b.validTime.endTime) : null;
  const zeit = (d) => d.toLocaleString("de-AT", { day: "numeric", month: "numeric", hour: "2-digit", minute: "2-digit" });
  return el("div.bericht", {},
    flaeche(ueberschrift("Gefahrenstufe"), stufenZeile(L.maxStufe(b)), hoehenStufen(b),
      el("p", {}, "Richtwert der Hangneigung: ", el("b", {}, oben === unten ? `ab ${L.referenzwinkel(L.maxStufe(b))}°` : `oben ab ${L.referenzwinkel(oben)}°, unten ab ${L.referenzwinkel(unten)}°`),
        g != null ? ` (Grenze ${D.zahl(g)} m)` : "")),
    el("p.hinweis-glossar", {}, "Gepunktet unterstrichene Begriffe sind erklärt. Mit der Maus kurz darauf bleiben, antippen oder länger draufhalten."),
    (b.avalancheProblems || []).length
      ? flaeche(ueberschrift("Lawinenprobleme"), ...(b.avalancheProblems || []).flatMap((p) => [problemZeile(p), L.sauber(p.comment) ? glossarText(L.sauber(p.comment), "leise") : null]))
      : null,
    text("Gefahrenbeurteilung", b.avalancheActivity),
    text("Schneedecke", b.snowpackStructure),
    text("Wetter", b.weatherForecast),
    ...(b.tendency || []).map((t) => (L.sauber(t.highlights ?? t.comment) ? flaeche(ueberschrift("Tendenz"), glossarText(L.sauber(t.highlights ?? t.comment))) : null)),
    flaeche(ueberschrift("Regionen"), el("p", {}, b.regions.map((r) => (Z.regionById.has(r.regionID) ? regionName(r.regionID) : r.name || r.regionID)).join(" · "))),
    ver ? el("p.fein", {}, `Veröffentlicht ${zeit(ver)}${bis ? `, gültig bis ${zeit(bis)}` : ""}`) : null);
}

function gefahrenskala() {
  return flaeche(ueberschrift("Gefahrenskala"),
    el("div.skala", {}, ...[1, 2, 3, 4, 5].map((s) => el("div", {}, stufenKachel(s, 34), el("span", {}, L.stufenName(s))))),
    leise("Fast die Hälfte der Lawinentoten gibt es bei Stufe 3. Sie sieht oft harmlos aus."));
}

export function lawinenSeite(box, gewaehltId, neuLaden, von) {
  const k = L.kaernten();
  const n = L.nachbarn(new Set(Z.regionen.map((r) => r.id)));
  const alle = [...k, ...n];
  const b = alle.find((x) => x.bulletinID === gewaehltId) || null;
  const tag = L.lage.fuerTag ? new Date(L.lage.fuerTag + "T12:00:00").toLocaleDateString("de-AT", { weekday: "long", day: "numeric", month: "long" }) : "Lawinenbericht";
  const geladen = L.lage.geladenAm ? new Date(L.lage.geladenAm).toLocaleString("de-AT", { day: "numeric", month: "numeric", hour: "2-digit", minute: "2-digit" }) : null;
  const liste = el("div.liste-spalte", {},
    ueberschrift("Kärnten"),
    el("h1", {}, tag),
    el("p.leise", {}, geladen ? `Geladen ${geladen}` : "", L.istAlt() && geladen ? " · älter als 6 Stunden" : "", " ",
      el("button.textknopf", { type: "button", onclick: neuLaden }, "Neu laden")),
    L.lage.fehler ? el("p.warnung", {}, L.lage.fehler) : null,
    !alle.length ? leise("Bericht wird geladen …") : null,
    ...k.map((x) => bulletinKarte(x, x === b)),
    n.length ? ueberschrift("Nachbarregionen") : null,
    ...n.map((x) => bulletinKarte(x, x === b)),
    el("a.bulletin", { href: "#/wissen" }, el("b", {}, "Notfall und Lawinenwissen"), el("span.leise", {}, " Rettung Schritt für Schritt, Alarmzeichen, Lawinenprobleme")),
    gefahrenskala(),
    el("a.bulletin", { href: "#/begriffe" }, el("b", {}, "Begriffe erklärt"), el("span.leise", {}, " Alle Fachwörter aus dem Bericht zum Nachschlagen")),
    el("p.fein", {}, "Quelle: Lawinenwarndienste Kärnten und Nachbarn über avalanche.report (EAWS), Lizenz CC BY 4.0. Erklärungen: Glossar der EAWS. Immer den vollständigen Bericht lesen."));
  const vonTour = von?.startsWith("tour/") ? Z.tourById.get(von.slice(5)) : null;
  const rueck = vonTour
    ? el("a.zurueck.immer", { href: `#/tour/${encodeURIComponent(vonTour.id)}` }, `Zurück zur Tour ${vonTour.name}`)
    : von === "karte" ? el("a.zurueck.immer", { href: "#/karte" }, "Zurück zur Karte")
    : b ? el("a.zurueck", { href: "#/lawine" }, "Alle Berichte") : null;
  const detail = el("div.detail-spalte", {}, rueck, b ? bulletinDetail(b) : el("div.leer", {}, leise("Bericht links wählen.")));
  fuellen(box, el("div.zwei-spalten" + (b ? ".mit-detail" : ""), {}, liste, detail));
}

// ================= Lawinenwissen =================

let wissen = null;
export async function wissenSeite(box) {
  try {
    wissen ??= await (await fetch("daten/lawinenwissen.json")).json();
  } catch {
    fuellen(box, el("div.einspaltig", {}, el("p.warnung", {}, "Lawinenwissen konnte nicht geladen werden. Notruf: 140 oder 112.")));
    return;
  }
  if (!location.hash.startsWith("#/wissen")) return; // inzwischen weitergeblättert
  const w = wissen;
  const punkte = (liste) => liste.map((p) => el("div.wissen-punkt", {}, el("b", {}, p.titel), el("p", {}, p.text)));
  const zeile = (t, x) => el("p", {}, el("span.leise", {}, t + ": "), x);
  fuellen(box, el("div.einspaltig", {},
    el("a.zurueck.immer", { href: "#/lawine" }, "Lawinenbericht"),
    el("h1", {}, "Notfall und Lawinenwissen"),
    el("section.flaeche.notfall", {}, ueberschrift("Notfall: Lawine verschüttet jemanden"),
      el("div.notruf", {}, ...w.notfall.nummern.map((n) => el("p", {}, el("b", {}, n.nummer), ` ${n.titel}. ${n.text}`))),
      el("p", {}, el("b", {}, w.notfall.zeit)),
      el("ol.wissen-schritte", {}, ...w.notfall.schritte.map((s) => el("li", {}, el("b", {}, s.titel), el("p", {}, s.text))))),
    flaeche(ueberschrift("Alarmzeichen"), el("ul.wissen-liste", {}, ...w.alarmzeichen.punkte.map((p) => el("li", {}, p))),
      el("p", {}, w.alarmzeichen.text), leise(w.alarmzeichen.anstieg)),
    flaeche(ueberschrift("Die fünf Lawinenprobleme"), ...w.probleme.map((p) => el("div.wissen-punkt", {},
      el("b", {}, L.problemName(p.typ)), " ", el("span.kapsel.neutral", {}, p.kurz),
      zeile("Erkennen", p.erkennen), zeile("Dauer", p.dauer), zeile("Verhalten", p.tun)))),
    flaeche(ueberschrift("Drei Arten von Lawinen"), ...punkte(w.arten)),
    flaeche(ueberschrift("Vor jedem Hang"), el("p", {}, w.faktoren.text), ...punkte(w.faktoren.punkte)),
    flaeche(ueberschrift("Schneeprofil"), el("p", {}, w.schneeprofil)),
    leise(w.hinweis),
    flaeche(ueberschrift(`Quellen, Stand ${w.stand}`), el("ul.quellen", {}, ...w.quellen.map((q) => el("li", {}, el("a", { href: q.url, target: "_blank", rel: "noopener" }, q.titel)))))));
}

// ================= Begriffe =================

let begriffSuche = "";
export function begriffeSeite(box) {
  const liste = el("div.begriffe");
  const zeichnen = () => {
    const s = D.normalisiere(begriffSuche.trim());
    const treffer = begriffe().filter((b) => !s || D.normalisiere(b.titel).includes(s) || D.normalisiere(b.text.join(" ")).includes(s));
    fuellen(liste, ...treffer.map((b) =>
      el("details.begriff-eintrag", {},
        el("summary", {}, el("b", {}, b.titel), el("span.leise", {}, b.text[0]?.slice(0, 140) + (b.text[0]?.length > 140 ? " …" : ""))),
        ...b.text.map((a) => el("p", {}, a)),
        b.bild ? el("img", { src: b.bild, alt: b.titel, loading: "lazy", onerror: (e) => e.target.remove() }) : null)));
  };
  fuellen(box, el("div.einspaltig", {},
    el("a.zurueck", { href: "#/lawine" }, "Lawinenbericht"),
    el("h1", {}, "Begriffe erklärt"),
    leise("Alle Fachwörter, die im Lawinenbericht markiert sind. Quelle: Glossar der Europäischen Lawinenwarndienste (EAWS)."),
    el("input.suche", { type: "search", placeholder: "Begriff suchen, z. B. kantig", value: begriffSuche, "aria-label": "Begriff suchen", oninput: (e) => { begriffSuche = e.target.value; zeichnen(); } }),
    liste));
  zeichnen();
}

// ================= Mehr =================

export function mehrSeite(box, nachImport) {
  const meldung = el("p.leise", { "aria-live": "polite" });
  const datei = el("input", { type: "file", accept: ".json,application/json", hidden: true });
  const laden = async (f) => {
    if (!f) return;
    meldung.textContent = "Datei wird geprüft …";
    try {
      const p = await D.paketImportieren(f);
      setzePaket(p);
      meldung.textContent = `${p.touren.length} Touren geladen.`;
      nachImport();
    } catch (e) {
      meldung.textContent = e.message;
    }
  };
  datei.onchange = () => laden(datei.files[0]);
  const zone = el("div.ablage", {
    ondragover: (e) => { e.preventDefault(); zone.classList.add("ueber"); },
    ondragleave: () => zone.classList.remove("ueber"),
    ondrop: (e) => { e.preventDefault(); zone.classList.remove("ueber"); laden(e.dataTransfer.files[0]); },
  }, el("b", {}, "Skitouren-Daten.json hierher ziehen"), leise("oder"), el("button.knopf.primaer", { type: "button", onclick: () => datei.click() }, "Datei wählen"), datei);
  const p = Z.paket;
  fuellen(box, el("div.einspaltig", {},
    el("h1", {}, "Mehr"),
    flaeche(ueberschrift("Tourdaten"),
      p ? el("p", {}, el("b", {}, `${p.touren.length} Touren`), ` · Stand ${p.erstellt || "unbekannt"}`) : leise("Noch keine Tourdaten geladen."),
      leise("Die Tourdaten sind privat und liegen nicht im Code. Die Datei liegt in OneDrive > Firn App > Skitouren-Daten.json. Die Daten bleiben nur in diesem Browser."),
      zone, meldung),
    flaeche(ueberschrift("Als Programm installieren"),
      leise("In Edge oder Chrome oben rechts in der Adressleiste auf das Symbol \"App installieren\" klicken. Dann startet Firn wie ein eigenes Programm im Startmenü. Läuft Firn vom eigenen PC (localhost), muss vorher \"Firn starten.cmd\" im Ordner web laufen.")),
    flaeche(ueberschrift("Quellen"),
      el("ul.quellen", {},
        el("li", {}, "Lawinenbericht: Lawinenwarndienste über avalanche.report (EAWS), CC BY 4.0"),
        el("li", {}, "Erklärungen der Begriffe: Glossar der Europäischen Lawinenwarndienste (EAWS)"),
        el("li", {}, "Lawinenregionen: EAWS, CC0"),
        el("li", {}, "Geländemodell: Mapterhorn, in Kärnten DGM des Landes Kärnten, CC BY 4.0"),
        el("li", {}, "Grundkarten: basemap.at, Sentinel-2 cloudless by EOX"),
        el("li", {}, "Wetter: Open-Meteo, CC BY 4.0"),
        el("li", {}, "Touren: bergsteigen.com, Bergwelten, Outdooractive, nur private Nutzung"))),
    el("p.fein", {}, "Firn für den PC · Lesehilfe, keine Entscheidung. Ersetzt keine Ausbildung und keine Notfallausrüstung.")));
}

export { teile };
