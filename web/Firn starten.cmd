@echo off
rem Startet Firn am PC: holt die Tourdaten aus OneDrive > Firn App, startet einen kleinen Webserver
rem im Ordner web und oeffnet Firn im Browser. Fenster offen lassen, solange Firn laeuft.
cd /d "%~dp0"
set "QUELLE=%OneDrive%\Firn App\Skitouren-Daten.json"
if not exist "%QUELLE%" set "QUELLE=%USERPROFILE%\OneDrive\Firn App\Skitouren-Daten.json"
if not exist "daten\privat" mkdir "daten\privat"
if exist "%QUELLE%" (
  copy /y "%QUELLE%" "daten\privat\Skitouren-Daten.json" >nul
  echo Tourdaten aus OneDrive geladen.
) else (
  echo Keine Tourdaten in OneDrive gefunden: %QUELLE%
)
rem laeuft schon ein Firn-Server, nur den Browser oeffnen
netstat -ano | findstr /r /c:"127.0.0.1:8765 .*LISTENING" /c:"127.0.0.1:8765 .*ABH" >nul && (
  start "" "http://localhost:8765/"
  exit /b
)
start "" "http://localhost:8765/"
python -m http.server 8765 --bind 127.0.0.1
