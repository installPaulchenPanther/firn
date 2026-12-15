"""Baut Resources/glossar.json aus dem deutschen EAWS-Glossar von avalanche.report.

Quelle: gitlab.com/albina-euregio/albina-website, app/components/bulletin/
  bulletin-glossary-de-links.json   (Begriff -> Wörter im Bericht)
  bulletin-glossary-de-content.json (Begriff -> Überschrift, Text, Bild)
Die Texte stammen aus dem Glossar der Europäischen Lawinenwarndienste (EAWS).

Aufruf: python Scripts/glossar.py
Ergebnis wird von der iPhone-/Mac-App (Resources) und der Web-App (web/) gelesen.
"""
import html
import json
import re
import urllib.parse
import urllib.request
from pathlib import Path

PROJEKT = urllib.parse.quote("albina-euregio/albina-website", safe="")
BASIS = f"https://gitlab.com/api/v4/projects/{PROJEKT}/repository/files/"
WURZEL = Path(__file__).resolve().parent.parent


def laden(name: str):
    pfad = urllib.parse.quote(f"app/components/bulletin/{name}", safe="")
    with urllib.request.urlopen(f"{BASIS}{pfad}/raw?ref=master", timeout=60) as r:
        return json.loads(r.read().decode("utf-8"))


def absaetze(text_html: str) -> list[str]:
    t = text_html or ""
    t = re.sub(r"<li[^>]*>", "\n• ", t)
    t = re.sub(r"</(p|li|h\d|div|ul|ol)>|<br\s*/?>", "\n", t)
    t = re.sub(r"<[^>]+>", "", t)
    t = html.unescape(t).replace("\xa0", " ")
    teile = [re.sub(r"[ \t]+", " ", z).strip() for z in t.split("\n")]
    return [z for z in teile if z]


def bild(img_html: str | None) -> str | None:
    if not img_html:
        return None
    m = re.search(r'srcset="([^"]+)"', img_html)
    if m:
        kandidaten = []
        for teil in m.group(1).split(","):
            stuecke = teil.strip().split()
            if len(stuecke) == 2 and stuecke[1].endswith("w"):
                kandidaten.append((int(stuecke[1][:-1]), stuecke[0]))
        if kandidaten:
            # Breite um 768 Pixel reicht für das Fenster und lädt schnell
            passend = [k for k in kandidaten if k[0] <= 1024]
            return max(passend or kandidaten)[1]
    m = re.search(r'src="([^"]+)"', img_html)
    return m.group(1) if m else None


def main():
    links = laden("bulletin-glossary-de-links.json")
    inhalt = laden("bulletin-glossary-de-content.json")

    begriffe = {}
    for gid, e in inhalt.items():
        text = absaetze(e.get("text", ""))
        if not text:
            continue
        begriffe[gid] = {"titel": e.get("heading", gid).strip(), "text": text, "bild": bild(e.get("img"))}

    phrasen = {}
    for gid, wort_liste in links.items():
        if gid not in begriffe:
            continue
        for p in wort_liste.strip().split("\n"):
            p = p.strip()
            # Platzhalter ohne deutsche Wörter (Wort = Kennung) überspringen
            if not p or p == gid or len(p) < 3:
                continue
            phrasen.setdefault(p, gid)

    # Längste zuerst, damit "Altschneedecke" vor "Schneedecke" greift
    liste = sorted(phrasen.items(), key=lambda kv: (-len(kv[0]), kv[0]))
    ergebnis = {
        "quelle": "Glossar der Europäischen Lawinenwarndienste (EAWS), über avalanche.report",
        "begriffe": dict(sorted(begriffe.items(), key=lambda kv: kv[1]["titel"].lower())),
        "phrasen": [[p, g] for p, g in liste],
    }
    text = json.dumps(ergebnis, ensure_ascii=False, separators=(",", ":"))
    for ziel in (WURZEL / "Resources" / "glossar.json", WURZEL / "web" / "daten" / "glossar.json"):
        ziel.parent.mkdir(parents=True, exist_ok=True)
        ziel.write_text(text, encoding="utf-8")
        print(f"{len(begriffe)} Begriffe, {len(liste)} Wörter -> {ziel} ({ziel.stat().st_size // 1024} KB)")


if __name__ == "__main__":
    main()
