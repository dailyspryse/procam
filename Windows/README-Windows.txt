ProCam Studio für Windows
=========================

1. ZIP nur vom GitHub-Projekt dailyspryse/procam beziehen und die Prüfsumme
   mit dem Release vergleichen. In einen eigenen Ordner entpacken.
2. ProCamStudio.exe starten. Der Build ist nicht digital signiert.
3. ProCam auf dem iPhone öffnen. Für WLAN ein vertrauenswürdiges privates
   Netzwerk verwenden. Die Übertragung ist unverschlüsselt. Bei Bedarf die
   IP des iPhones unter „Direkt per IP“ eingeben.
   Für USB (experimentell) Apple-Geräte installieren, ein entsperrtes iPhone
   per Datenkabel anschließen, dem Computer vertrauen und USB wählen.
   Nur die eigene Verbindungsanfrage auf dem iPhone bestätigen.
4. Oben rechts "Webcam einrichten" → Windows fragt einmal nach Admin-Rechten.

Windows 11: Die Kamera heißt "ProCam iPhone (Windows Virtual Camera)" und ist in
kompatiblen Apps sichtbar – Kamera-App, Browser, Discord, Teams, Zoom, OBS.
Voraussetzung: Einstellungen → Datenschutz und Sicherheit → Kamera →
"Kamerazugriff" und "Desktop-Apps den Zugriff auf die Kamera erlauben" an.

Windows 10: Die Kamera heißt "ProCam iPhone" und ist in Zoom, OBS, Discord und
Browsern sichtbar (nicht in der Kamera-App).

Apps, die beim Einrichten schon liefen, komplett beenden (auch aus dem
Infobereich unten rechts, z. B. Discord) und neu starten.

Bedienung
- Klick ins Bild: Fokus · Alt + Klick: Belichtung messen
- Strg+Alt+Z Zebra · Strg+Alt+P Focus Peaking · Strg+Alt+C Falschfarben · Strg+Alt+G Raster
- Doppelklick auf einen Regler setzt ihn zurück
- Fehlerprotokoll: %APPDATA%\ProCam\errors.log
