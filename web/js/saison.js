// "Wann fahren?": allgemeine Faustregeln zur Jahres- und Tageszeit aus Steilheit, Exposition, Höhe und Geländeform,
// dazu Hinweise aus dem heutigen Bericht. Lesehilfe, keine Freigabe.
import { punkte, expositionen, gipfelHoehe } from "./daten.js";
import * as L from "./lawine.js";

const SUED = new Set(["SO", "S", "SW"]);
const NORD = new Set(["NW", "N", "NO"]);

/** Steilheit der oberen Tourhälfte (90. Perzentil), damit einzelne Felspixel nicht zählen */
function steilheitOben(t) {
  const p = punkte(t);
  if (!p.length) return 0;
  const hs = p.map((q) => q.hoehe);
  const grenze = Math.min(...hs) + (Math.max(...hs) - Math.min(...hs)) * 0.5;
  const n = p.filter((q) => q.hoehe >= grenze).map((q) => q.neigung).sort((a, b) => a - b);
  return n.length ? n[Math.floor(n.length * 0.9)] : 0;
}

function textVon(t) {
  const b = t.beschreibung || {};
  return [t.name, b.charakter, b.route, b.abfahrt].filter(Boolean).join(" ");
}

export function wannFahren(t, bulletin) {
  const text = textVon(t);
  const rinne = /rinne|couloir|scharte|kar\s?rinne/i.test(text);
  const gletscher = /gletscher|kees\b|kees |firnfeld/i.test(text);
  const steil = steilheitOben(t);
  const expo = expositionen(t);
  const sued = expo.some((e) => SUED.has(e));
  const nord = expo.some((e) => NORD.has(e));
  const hoch = gipfelHoehe(t);
  const tief = t.tiefsterPunktM ?? 0;
  const wald = /wald|forst/i.test(text);

  const gruende = [];
  let zeit;

  if (rinne || steil >= 38) {
    zeit = "Vor allem Frühjahr (März bis Mai), bei Firn";
    gruende.push(rinne
      ? "Rinnen sind eng und steil. Im Hochwinter sammelt sich dort Triebschnee, und Lockerschnee rutscht nach. Im Frühjahr hat sich die Schneedecke durch Schmelzen und Wiedergefrieren gesetzt und ist meist besser verbunden. Darum gelten Rinnen als klassische Frühjahrsziele. Das stimmt als Faustregel."
      : `Die obere Hälfte ist bis etwa ${Math.round(steil)}° steil. So steile Hänge sind im Hochwinter nur bei sehr stabiler Lage sinnvoll (Stufe 1, höchstens 2 ohne Altschneeproblem). Im Frühjahr mit Firn sind sie oft gut und sicherer zu fahren.`);
    gruende.push("Im Hochwinter nur bei Stufe 1 oder 2 ohne Altschnee- und Triebschneeproblem in dieser Exposition, und nur wenn die Steilstelle einsehbar ist.");
  } else if (steil < 30 && (tief < 1200 || wald || hoch < 2000)) {
    zeit = "Hochwinter, sobald genug Schnee liegt (Dezember bis Februar)";
    gruende.push(`Die Tour bleibt meist unter 30° und liegt eher tief (Gipfel ${hoch} m). Sie eignet sich auch bei höherer Gefahrenstufe und nach Neuschnee. Im Frühjahr fehlt unten oft schon der Schnee.`);
  } else if (steil < 30) {
    zeit = "Ganze Saison, auch bei angespannter Lage";
    gruende.push("Die Tour bleibt meist unter 30°. Sie geht im Hochwinter wie im Frühjahr. Wichtig bleibt, ob steilere Hänge darüber liegen.");
  } else {
    zeit = "Hochwinter bei stabiler Lage und Frühjahr";
    gruende.push(`Die obere Hälfte ist bis etwa ${Math.round(steil)}° steil. Im Hochwinter bei Stufe 1 oder 2 gut, im Frühjahr bei Firn.`);
  }

  if (nord) gruende.push("Nordhänge halten Pulverschnee lange und bleiben im Frühjahr länger winterlich. Dort hält sich aber auch schwacher Altschnee (kantige Kristalle) am längsten. Im Bericht prüfen, ob ein Altschneeproblem für Nord gilt.");
  if (sued) gruende.push("Südhänge firnen im Frühjahr zuerst. Nach einer klaren, kalten Nacht früh aufsteigen und abfahren, sobald die Oberfläche angetaut ist (etwa 1 bis 2 cm weich). Wird der Schnee tief sulzig, steigt die Gefahr von Nassschneelawinen, meist ab Mittag.");
  if (hoch >= 2800 || gletscher) gruende.push("Hochtouren und Gletscher gehen meist erst im Frühjahr bis Frühsommer (April bis Juni), wenn Spalten gut eingeschneit sind und die Tage lang sind.");
  if (tief >= 1600) gruende.push(`Der Start liegt hoch (${tief} m). So bleibt die Tour bis weit ins Frühjahr fahrbar.`);

  // Heute
  const heute = [];
  if (bulletin) {
    const probleme = L.echteProbleme(bulletin).map((p) => p.problemType);
    if (probleme.includes("wet_snow") || probleme.includes("gliding_snow")) {
      heute.push("Heute nennt der Bericht Nass- oder Gleitschnee: früh starten und vor der Erwärmung zurück sein.");
    }
    if (probleme.includes("persistent_weak_layers") && (rinne || steil >= 35)) {
      heute.push("Heute gibt es ein Altschneeproblem. Für steile Rinnen und Hänge ist das ein klares Warnzeichen.");
    }
    if (probleme.includes("wind_slab") && rinne) heute.push("Heute gibt es Triebschnee. Rinnen füllen sich besonders schnell damit.");
    if (L.maxStufe(bulletin) >= 3 && (rinne || steil >= 35)) heute.push(`Heute gilt Stufe ${L.maxStufe(bulletin)}. Der Richtwert liegt bei ${L.referenzwinkel(L.maxStufe(bulletin))}°, die Steilstellen dieser Tour liegen darüber.`);
    if (!heute.length) heute.push("Aus dem heutigen Bericht ergibt sich nichts Besonderes für Jahreszeit und Tageszeit. Ampel und Probleme oben trotzdem beachten.");
  }
  return { zeit, gruende, heute, rinne, steil };
}
