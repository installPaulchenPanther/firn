// Rechnet im Hintergrund: Hangneigung aus dem Geländemodell, Geländewerte an einem Punkt
// und durchsichtige Ränder der Grundkarte.
// Verfahren wie rechneNeigung in Gelaende.swift: 3x3 Kacheln zusammensetzen (keine Nähte am Rand),
// Binomialfilter, dann Horn über rund 20 m Basis.

const NEIGUNG_RGB = [null, [255, 214, 10], [255, 159, 10], [255, 69, 58], [191, 90, 242]];
const PAD = 8;

const klasse = (g) => (g < 30 ? 0 : g < 35 ? 1 : g < 40 ? 2 : g < 45 ? 3 : 4);
const kachelLat = (y, z) => (Math.atan(Math.sinh(Math.PI - (2 * Math.PI * y) / 2 ** z)) * 180) / Math.PI;
const DEM = (z, x, y) => `https://tiles.mapterhorn.com/${z}/${x}/${y}.webp`;

async function pixel(roh) {
  const bmp = await createImageBitmap(new Blob([roh]));
  const c = new OffscreenCanvas(bmp.width, bmp.height);
  const ctx = c.getContext("2d", { willReadFrequently: true });
  ctx.drawImage(bmp, 0, 0);
  return { c, ctx, img: ctx.getImageData(0, 0, bmp.width, bmp.height), w: bmp.width, h: bmp.height };
}

// ---------- Geländemodell ----------

const demCache = new Map();

function demKachel(z, x, y) {
  const k = `${z}/${x}/${y}`;
  if (demCache.has(k)) return demCache.get(k);
  const p = fetch(DEM(z, x, y))
    .then((r) => (r.ok ? r.arrayBuffer() : null))
    .then(async (roh) => {
      if (!roh) return null;
      const { img, w } = await pixel(roh);
      const d = img.data;
      const e = new Float32Array(w * w);
      for (let i = 0; i < e.length; i++) e[i] = d[4 * i] * 256 + d[4 * i + 1] + d[4 * i + 2] / 256 - 32768;
      return { n: w, e };
    })
    .catch(() => null);
  demCache.set(k, p);
  if (demCache.size > 120) demCache.delete(demCache.keys().next().value);
  return p;
}

/** Mittelkachel mit 8 Pixel Rand aus den Nachbarkacheln (fehlt eine, wird der Rand der Mitte verlängert) */
async function feld(z, x, y) {
  const k = await Promise.all([-1, 0, 1].flatMap((dy) => [-1, 0, 1].map((dx) => demKachel(z, x + dx, y + dy))));
  const mitte = k[4];
  if (!mitte) return null;
  const n = mitte.n, W = n + 2 * PAD;
  const p = new Float32Array(W * W);
  for (let yy = 0; yy < W; yy++) {
    for (let xx = 0; xx < W; xx++) {
      let px = xx - PAD, py = yy - PAD, tx = 1, ty = 1;
      if (px < 0) { tx = 0; px += n; } else if (px >= n) { tx = 2; px -= n; }
      if (py < 0) { ty = 0; py += n; } else if (py >= n) { ty = 2; py -= n; }
      const t = k[ty * 3 + tx];
      if (t && t.n === n) p[yy * W + xx] = t.e[py * n + px];
      else p[yy * W + xx] = mitte.e[Math.min(n - 1, Math.max(0, yy - PAD)) * n + Math.min(n - 1, Math.max(0, xx - PAD))];
    }
  }
  return { p, W, n, roh: mitte.e };
}

function binomial(src, W) {
  const s = new Float32Array(src);
  for (let y = 1; y < W - 1; y++) {
    for (let x = 1; x < W - 1; x++) {
      const o = y * W + x;
      s[o] = (src[o - W - 1] + 2 * src[o - W] + src[o - W + 1] + 2 * src[o - 1] + 4 * src[o] + 2 * src[o + 1] + src[o + W - 1] + 2 * src[o + W] + src[o + W + 1]) / 16;
    }
  }
  return s;
}

/** Horn über d Pixel am Feldindex o */
function horn(s, W, o, d, m) {
  const a = s[o - d * W - d], b = s[o - d * W], c = s[o - d * W + d];
  const l = s[o - d], r = s[o + d];
  const g = s[o + d * W - d], h = s[o + d * W], i = s[o + d * W + d];
  const acht = 8 * m * d;
  const dx = (c + 2 * r + i - (a + 2 * l + g)) / acht;
  const dy = (g + 2 * h + i - (a + 2 * b + c)) / acht;
  return { neigung: (Math.atan(Math.hypot(dx, dy)) * 180) / Math.PI, dx, dy };
}

const meterProPixel = (lat, n, z) => (40075016.686 * Math.cos((lat * Math.PI) / 180)) / (n * 2 ** z);

async function neigung(z, x, y) {
  const f = await feld(z, x, y);
  if (!f) return null;
  const { W, n } = f;
  const m = meterProPixel(kachelLat(y + 0.5, z), n, z);
  let s = f.p;
  for (let k = 0; k < (m < 5 ? 3 : 1); k++) s = binomial(s, W);
  const d = Math.min(PAD - 1, Math.max(1, Math.round(10 / m)));
  const out = new ImageData(n, n);
  const o = out.data;
  for (let yy = 0; yy < n; yy++) {
    for (let xx = 0; xx < n; xx++) {
      const kl = klasse(horn(s, W, (yy + PAD) * W + xx + PAD, d, m).neigung);
      if (!kl) continue;
      const i = 4 * (yy * n + xx);
      const c = NEIGUNG_RGB[kl];
      o[i] = c[0]; o[i + 1] = c[1]; o[i + 2] = c[2]; o[i + 3] = 255;
    }
  }
  const c = new OffscreenCanvas(n, n);
  c.getContext("2d").putImageData(out, 0, 0);
  return (await c.convertToBlob({ type: "image/png" })).arrayBuffer();
}

/** Neigung, Höhe und Exposition an einem Punkt (Zoom 14, wie Gelaende.swift) */
async function punkt(lng, lat) {
  const z = 14, n2 = 2 ** z;
  const fx = ((lng + 180) / 360) * n2;
  const r = (lat * Math.PI) / 180;
  const fy = ((1 - Math.log(Math.tan(r) + 1 / Math.cos(r)) / Math.PI) / 2) * n2;
  const tx = Math.floor(fx), ty = Math.floor(fy);
  const f = await feld(z, tx, ty);
  if (!f) return null;
  const { W, n } = f;
  const px = Math.min(n - 1, Math.floor((fx - tx) * n)), py = Math.min(n - 1, Math.floor((fy - ty) * n));
  const m = meterProPixel(lat, n, z);
  const s = binomial(binomial(binomial(f.p, W), W), W);
  const h = horn(s, W, (py + PAD) * W + px + PAD, 3, m);
  return { hoehe: f.roh[py * n + px], neigung: h.neigung, exposition: ((Math.atan2(-h.dx, h.dy) * 180) / Math.PI + 360) % 360 };
}

// ---------- Grundkarte ----------

/** basemap.at ist außerhalb Österreichs weiß gefüllt: diese Flächen werden durchsichtig. */
async function grund(url) {
  const r = await fetch(url);
  if (!r.ok) return null;
  const roh = await r.arrayBuffer();
  const { c, ctx, img } = await pixel(roh);
  const d = img.data;
  let weiss = 0;
  for (let i = 0; i < d.length; i += 4) {
    if (d[i] > 251 && d[i + 1] > 251 && d[i + 2] > 251) { d[i + 3] = 0; weiss++; }
  }
  // einzelne weiße Pixel (Schnee im Luftbild) bleiben, nur echte Füllflächen werden durchsichtig
  if (weiss < d.length / 4 / 200) return roh;
  ctx.putImageData(img, 0, 0);
  return (await c.convertToBlob({ type: "image/png" })).arrayBuffer();
}

self.onmessage = async (ev) => {
  const a = ev.data;
  try {
    let daten;
    if (a.art === "neigung") daten = await neigung(a.z, a.x, a.y);
    else if (a.art === "punkt") daten = await punkt(a.lng, a.lat);
    else daten = await grund(a.url);
    self.postMessage({ id: a.id, daten }, daten instanceof ArrayBuffer ? [daten] : []);
  } catch (e) {
    self.postMessage({ id: a.id, daten: null, fehler: String(e) });
  }
};
