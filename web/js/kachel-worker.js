// Rechnet Kacheln im Hintergrund: Hangneigung aus dem Geländemodell und durchsichtige Ränder der Grundkarte.
// Verfahren wie rechneNeigung in Gelaende.swift: Binomialfilter, dann Horn über rund 20 m Basis.

const NEIGUNG_RGB = [null, [255, 214, 10], [255, 159, 10], [255, 69, 58], [191, 90, 242]];

const klasse = (g) => (g < 30 ? 0 : g < 35 ? 1 : g < 40 ? 2 : g < 45 ? 3 : 4);
const kachelLat = (y, z) => (Math.atan(Math.sinh(Math.PI - (2 * Math.PI * y) / 2 ** z)) * 180) / Math.PI;

async function pixel(roh) {
  const bmp = await createImageBitmap(new Blob([roh]));
  const c = new OffscreenCanvas(bmp.width, bmp.height);
  const ctx = c.getContext("2d", { willReadFrequently: true });
  ctx.drawImage(bmp, 0, 0);
  return { c, ctx, img: ctx.getImageData(0, 0, bmp.width, bmp.height), w: bmp.width, h: bmp.height };
}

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

async function neigung(url, z, y) {
  const r = await fetch(url);
  if (!r.ok) return null;
  const { img, w, h } = await pixel(await r.arrayBuffer());
  const d0 = img.data;
  let e = new Float32Array(w * h);
  for (let i = 0; i < e.length; i++) e[i] = d0[4 * i] * 256 + d0[4 * i + 1] + d0[4 * i + 2] / 256 - 32768;
  const m = (40075016.686 * Math.cos((kachelLat(y + 0.5, z) * Math.PI) / 180)) / (w * 2 ** z);
  for (let k = 0; k < (m < 5 ? 3 : 1); k++) e = binomial(e, w, h);
  const d = Math.max(1, Math.round(10 / m));
  const acht = 8 * m * d;
  const out = new ImageData(w, h);
  const o = out.data;
  for (let yy = 0; yy < h; yy++) {
    const yo = Math.max(0, yy - d) * w, yu = Math.min(h - 1, yy + d) * w, ym = yy * w;
    for (let xx = 0; xx < w; xx++) {
      const xl = Math.max(0, xx - d), xr = Math.min(w - 1, xx + d);
      const a = e[yo + xl], b = e[yo + xx], c = e[yo + xr];
      const l = e[ym + xl], rr = e[ym + xr];
      const g = e[yu + xl], hh = e[yu + xx], ii = e[yu + xr];
      const dx = (c + 2 * rr + ii - (a + 2 * l + g)) / acht;
      const dy = (g + 2 * hh + ii - (a + 2 * b + c)) / acht;
      const kl = klasse((Math.atan(Math.hypot(dx, dy)) * 180) / Math.PI);
      if (!kl) continue;
      const i = 4 * (ym + xx);
      const f = NEIGUNG_RGB[kl];
      o[i] = f[0]; o[i + 1] = f[1]; o[i + 2] = f[2]; o[i + 3] = 255;
    }
  }
  const c = new OffscreenCanvas(w, h);
  c.getContext("2d").putImageData(out, 0, 0);
  return (await c.convertToBlob({ type: "image/png" })).arrayBuffer();
}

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
  const { id, art, url, z, y } = ev.data;
  try {
    const daten = art === "neigung" ? await neigung(url, z, y) : await grund(url);
    self.postMessage({ id, daten }, daten ? [daten] : []);
  } catch (e) {
    self.postMessage({ id, daten: null, fehler: String(e) });
  }
};
