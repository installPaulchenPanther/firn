"""Kleiner Webserver für Firn am PC (nur auf diesem Rechner erreichbar, 127.0.0.1:8765).

Liefert die Web-App aus dem Ordner web und bietet eine Funktion an:
POST /api/skitourenguru legt den Track als geheimen Gist auf GitHub ab (über die Anmeldung von gh)
und gibt den Skitourenguru-Link mit ?gpxurl= zurück. Gleicher Track wird nicht doppelt angelegt.
Wie GistDienst.swift in der iPhone-App, nur ohne Schlüssel im Browser.
"""
import functools
import os
import hashlib
import http.server
import json
import re
import shutil
import subprocess
import urllib.parse
from pathlib import Path

WEB = Path(__file__).resolve().parent
PRIVAT = WEB / "daten" / "privat"
ZUORDNUNG = PRIVAT / "gists.json"
PORT = int(os.environ.get("FIRN_PORT", "8765"))
ERLAUBT = {f"http://localhost:{PORT}", f"http://127.0.0.1:{PORT}"}


def zuordnung_lesen() -> dict:
    try:
        return json.loads(ZUORDNUNG.read_text(encoding="utf-8"))
    except Exception:
        return {}


def gist_anlegen(tid: str, name: str, gpx: str) -> str:
    pruef = hashlib.sha1(gpx.encode("utf-8")).hexdigest()
    z = zuordnung_lesen()
    if z.get(tid, {}).get("pruef") == pruef:
        return z[tid]["raw"]
    gh = shutil.which("gh")
    if not gh:
        raise RuntimeError("Das Programm gh (GitHub CLI) fehlt auf diesem PC.")
    datei = re.sub(r"[^A-Za-z0-9ÄÖÜäöüß._ -]", "_", name).strip()[:80] or "Track"
    body = json.dumps({
        "description": f"Firn: {name} (für Skitourenguru)",
        "public": False,
        "files": {f"{datei}.gpx": {"content": gpx}},
    })
    r = subprocess.run([gh, "api", "gists", "--method", "POST", "--input", "-"], input=body,
                       capture_output=True, text=True, encoding="utf-8", timeout=60)
    if r.returncode != 0:
        raise RuntimeError("GitHub hat den Track nicht angenommen: " + (r.stderr or r.stdout).strip()[:300])
    j = json.loads(r.stdout)
    raw = next(iter(j["files"].values()))["raw_url"]
    z[tid] = {"gist": j["id"], "raw": raw, "pruef": pruef}
    PRIVAT.mkdir(parents=True, exist_ok=True)
    ZUORDNUNG.write_text(json.dumps(z, ensure_ascii=False, indent=1), encoding="utf-8")
    return raw


class Handler(http.server.SimpleHTTPRequestHandler):
    def antwort(self, code: int, daten: dict):
        b = json.dumps(daten, ensure_ascii=False).encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(b)))
        self.end_headers()
        self.wfile.write(b)

    def do_POST(self):
        if self.path != "/api/skitourenguru":
            return self.antwort(404, {"fehler": "Unbekannte Adresse"})
        # nur Anfragen von Firn selbst, nicht von fremden Seiten im Browser
        if self.headers.get("Origin") not in ERLAUBT:
            return self.antwort(403, {"fehler": "Nicht erlaubt"})
        laenge = int(self.headers.get("Content-Length", "0") or 0)
        if laenge <= 0 or laenge > 5_000_000:
            return self.antwort(413, {"fehler": "Track zu groß"})
        try:
            a = json.loads(self.rfile.read(laenge).decode("utf-8"))
            gpx = str(a["gpx"])
            if "<gpx" not in gpx:
                return self.antwort(400, {"fehler": "Kein GPX"})
            raw = gist_anlegen(str(a["id"]), str(a.get("name", "Track")), gpx)
            url = "https://www.skitourenguru.com/?gpxurl=" + urllib.parse.quote(raw, safe=":/")
            return self.antwort(200, {"url": url})
        except Exception as e:  # Meldung geht lesbar an die Seite
            return self.antwort(502, {"fehler": str(e)})

    def log_message(self, *args):
        pass


class Server(http.server.ThreadingHTTPServer):
    # unter Windows sonst zwei Server auf demselben Port möglich, dann antwortet zufällig einer
    allow_reuse_address = False


def main():
    PRIVAT.mkdir(parents=True, exist_ok=True)
    handler = functools.partial(Handler, directory=str(WEB))
    with Server(("127.0.0.1", PORT), handler) as s:
        print(f"Firn läuft: http://localhost:{PORT}  (Fenster offen lassen, zum Beenden schließen)")
        s.serve_forever()


if __name__ == "__main__":
    main()
