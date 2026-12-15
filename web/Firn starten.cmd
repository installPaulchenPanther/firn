@echo off
rem Startet Firn am PC: kleiner Webserver im Ordner web, dann Firn im Browser.
rem Fenster offen lassen, solange Firn laeuft.
cd /d "%~dp0"
start "" "http://localhost:8765/"
python -m http.server 8765 --bind 127.0.0.1
