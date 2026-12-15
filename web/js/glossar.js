// Erklärungen zu Fachbegriffen im Lawinenbericht (EAWS-Glossar, wie auf avalanche.report).
// Maus: kurz auf dem Wort bleiben. Touch: länger draufhalten oder antippen. Tastatur: Tab und Enter.

let glossar = null;
let woerter = [];

export async function glossarLaden() {
  if (glossar) return glossar;
  const r = await fetch("daten/glossar.json");
  glossar = await r.json();
  woerter = glossar.phrasen.map(([w, g]) => [w, g]);
  return glossar;
}

export const begriffe = () => (glossar ? Object.entries(glossar.begriffe).map(([id, b]) => ({ id, ...b })) : []);

const PROBLEM_KENNUNG = {
  new_snow: "new-snow-problem",
  wind_slab: "wind-slab-problem",
  persistent_weak_layers: "persistent-weak-layers",
  wet_snow: "wet-snow-problem",
  gliding_snow: "gliding-snow-problem",
};

export function problemBegriff(typ) {
  if (!glossar) return null;
  if (typ === "cornices") return Object.keys(glossar.begriffe).find((k) => k.includes("cornice")) ?? null;
  const k = PROBLEM_KENNUNG[typ];
  return k && glossar.begriffe[k] ? k : null;
}

const istBuchstabe = (z) => /\p{L}/u.test(z);

/** Zerlegt Text in normale Stücke und Begriffe. Ein Begriff zählt nur am Wortanfang ("Risse" nicht in "Anrisse"). */
export function teile(text) {
  const out = [];
  let puffer = "";
  let i = 0;
  while (i < text.length) {
    let treffer = null;
    if ((i === 0 || !istBuchstabe(text[i - 1])) && istBuchstabe(text[i])) {
      for (const [w, g] of woerter) {
        if (w[0] === text[i] && text.startsWith(w, i)) { treffer = [w, g]; break; }
      }
    }
    if (treffer && glossar.begriffe[treffer[1]]) {
      if (puffer) { out.push({ text: puffer }); puffer = ""; }
      out.push({ text: treffer[0], begriff: treffer[1] });
      i += treffer[0].length;
    } else {
      puffer += text[i];
      i += 1;
    }
  }
  if (puffer) out.push({ text: puffer });
  return out;
}

/** Element für ein Wort mit Erklärung */
export function begriffSpan(wort, id) {
  const s = document.createElement("span");
  s.className = "begriff";
  s.dataset.g = id;
  s.tabIndex = 0;
  s.setAttribute("role", "button");
  s.setAttribute("aria-label", `${wort}, Erklärung anzeigen`);
  s.textContent = wort;
  return s;
}

/** Text mit markierten Begriffen als Absätze */
export function glossarText(text, klasse = "") {
  const box = document.createElement("div");
  box.className = "glossar-text " + klasse;
  for (const absatz of text.split("\n")) {
    if (!absatz.trim()) continue;
    const p = document.createElement("p");
    if (glossar) {
      for (const t of teile(absatz)) p.append(t.begriff ? begriffSpan(t.text, t.begriff) : document.createTextNode(t.text));
    } else {
      p.textContent = absatz;
    }
    box.append(p);
  }
  return box;
}

// ---------- Fenster mit der Erklärung ----------

let fenster, zeigTimer, versteckTimer, gepinnt = false, aktiv = null, druckTimer = null;

function fensterInhalt(id) {
  const b = glossar.begriffe[id];
  fenster.replaceChildren();
  const h = document.createElement("h3");
  h.textContent = b.titel;
  fenster.append(h);
  for (const a of b.text) {
    const p = document.createElement("p");
    p.textContent = a;
    fenster.append(p);
  }
  if (b.bild) {
    const img = document.createElement("img");
    img.src = b.bild;
    img.alt = b.titel;
    img.loading = "lazy";
    img.onerror = () => img.remove();
    fenster.append(img);
  }
  const q = document.createElement("p");
  q.className = "quelle";
  q.textContent = "Quelle: Glossar der Europäischen Lawinenwarndienste (EAWS)";
  fenster.append(q);
}

function zeige(span, pinnen = false) {
  clearTimeout(zeigTimer);
  clearTimeout(versteckTimer);
  if (!glossar) return;
  aktiv?.classList.remove("offen");
  aktiv = span;
  span.classList.add("offen");
  gepinnt = pinnen;
  fensterInhalt(span.dataset.g);
  fenster.hidden = false;
  fenster.scrollTop = 0;
  // unter dem Wort, wenn dort Platz ist, sonst darüber
  const r = span.getBoundingClientRect();
  const fb = Math.min(380, window.innerWidth - 16);
  fenster.style.width = fb + "px";
  let x = Math.min(Math.max(8, r.left + r.width / 2 - fb / 2), window.innerWidth - fb - 8);
  fenster.style.left = x + "px";
  const hoehe = fenster.offsetHeight;
  const unten = window.innerHeight - r.bottom;
  fenster.style.top = (unten > hoehe + 12 || unten > r.top ? r.bottom + 8 : Math.max(8, r.top - hoehe - 8)) + "px";
}

function verstecke() {
  clearTimeout(zeigTimer);
  if (!fenster) return;
  fenster.hidden = true;
  gepinnt = false;
  aktiv?.classList.remove("offen");
  aktiv = null;
}

export function glossarFensterStarten() {
  fenster = document.getElementById("glossar-fenster");
  const begriffVon = (e) => (e.target instanceof Element ? e.target.closest(".begriff") : null);

  // Maus: kurz auf dem Wort bleiben
  document.addEventListener("mouseover", (e) => {
    const s = begriffVon(e);
    if (s) {
      clearTimeout(versteckTimer);
      if (s !== aktiv) { clearTimeout(zeigTimer); zeigTimer = setTimeout(() => zeige(s), 280); }
    }
  });
  document.addEventListener("mouseout", (e) => {
    const s = begriffVon(e);
    if (!s) return;
    clearTimeout(zeigTimer);
    if (!gepinnt) versteckTimer = setTimeout(() => { if (!fenster.matches(":hover")) verstecke(); }, 300);
  });
  fenster.addEventListener("mouseleave", () => { if (!gepinnt) versteckTimer = setTimeout(verstecke, 250); });
  fenster.addEventListener("mouseenter", () => clearTimeout(versteckTimer));

  // Klick oder Tipp: Fenster bleibt offen, bis man woanders hinklickt
  document.addEventListener("click", (e) => {
    const s = begriffVon(e);
    if (s) { e.preventDefault(); e.stopPropagation(); zeige(s, true); return; }
    if (!fenster.hidden && !fenster.contains(e.target)) verstecke();
  }, true);

  // Touch: länger draufhalten
  // Abbruch erst ab 10 px Bewegung, damit leichtes Zittern nicht stört
  let start = null;
  document.addEventListener("pointerdown", (e) => {
    const s = begriffVon(e);
    if (s && e.pointerType !== "mouse") {
      start = [e.clientX, e.clientY];
      druckTimer = setTimeout(() => zeige(s, true), 380);
    }
  });
  document.addEventListener("pointermove", (e) => {
    if (start && Math.hypot(e.clientX - start[0], e.clientY - start[1]) > 10) { clearTimeout(druckTimer); start = null; }
  });
  for (const ev of ["pointerup", "pointercancel"]) document.addEventListener(ev, () => { clearTimeout(druckTimer); start = null; });
  document.addEventListener("contextmenu", (e) => { if (begriffVon(e)) e.preventDefault(); });

  // Tastatur
  document.addEventListener("keydown", (e) => {
    if (e.key === "Escape") verstecke();
    const s = begriffVon(e);
    if (s && (e.key === "Enter" || e.key === " ")) { e.preventDefault(); zeige(s, true); }
  });
  window.addEventListener("scroll", (e) => { if (!gepinnt && e.target !== fenster) verstecke(); }, true);
  window.addEventListener("resize", verstecke);
  window.addEventListener("hashchange", verstecke);
}
