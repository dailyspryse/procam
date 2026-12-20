# ProCam

ProCam überträgt das Kamerabild vom iPhone an ProCam Studio für Windows und macOS.

[Downloads](https://github.com/dailyspryse/procam/releases) · [Hilfe](SUPPORT.md) · [Datenschutz](PRIVACY.md)

## Verbinden

1. ProCam auf dem iPhone öffnen und den Kamerazugriff erlauben.
2. Für WLAN beide Geräte ins selbe vertrauenswürdige Netz bringen. Der Videostream ist unverschlüsselt. Alternativ per Datenkabel genau ein iPhone anschließen, entsperren und dem Computer vertrauen. Unter Windows muss der Apple Mobile Device Service laufen (Apple-Geräte installieren).
3. Für USB in Studio „Über USB verbinden“ wählen. Studio verbindet sich über den lokalen Apple-Dienst mit Port 47800 auf dem Telefon. Für WLAN die automatische Suche oder die angezeigte IP-Adresse verwenden.
4. Die Anfrage auf dem iPhone prüfen und freigeben. Ablehnen blockiert neue Anfragen für 30 Sekunden. Nach dem Trennen ist eine neue Freigabe nötig. Für Ton das Mikrofon am Computer verwenden.

USB benötigt noch den Gerätetest. Unter Windows 10 und 11 sowie macOS jeweils WLAN deaktivieren, über USB verbinden, die Kamera freigeben und Vorschau, Regler, virtuelle Kamera, Kabelziehen und Wiederanschluss prüfen. Bei Ablehnung darf kein Bild übertragen werden. Danach erneut über WLAN testen. Die lokale USB-Protokollprüfung läuft mit `dotnet run --project Windows/LocalTest -c Release -- --usb-only`.

## Aufbau
- `Shared/` – Protokoll (`Wire.swift`) + Einstellungsmodell (`CameraModel.swift`) + `.cube`-Parser. Von iOS **und** Mac kompiliert – das ist der Vertrag.
- `iOS/` – `CameraEngine` (AVFoundation, alle manuellen Regler), `Grade.metal` + `GradeRenderer` (YUV→RGB, Apple-Log-Umwandlung, Grading, LUT, Hintergrund-Blur), `VideoEncoder` (HEVC/H.264, latenzarm), `StreamServer` (Bonjour `_procam._tcp`, Port 47800).
- `Mac/` – `PhoneLink` (Suche/Verbindung), `VideoDecoder`, `PreviewView` + `Preview.metal` (Zebra, Peaking, Falschfarben – nur Vorschau), `Scopes`, `VirtualCamera` (CMIO-Sink + Installer), UI.
- `CameraExtension/` – CoreMediaIO-Kameraerweiterung (Quelle + Sink-Stream, Platzhalterbild ohne iPhone).

## Bauen
```
xcodegen generate
xcodebuild -scheme ProCamStudio -derivedDataPath build -allowProvisioningUpdates build
ditto "build/Build/Products/Debug/ProCam Studio.app" "/Applications/ProCam Studio.app"
xcodebuild -scheme ProCam -destination 'id=DEINE_GERAETE_ID' -derivedDataPath build -allowProvisioningUpdates build
xcrun devicectl device install app --device DEINE_GERAETE_ID build/Build/Products/Debug-iphoneos/ProCam.app
```

## Fallstricke
- Studio **muss in /Applications** liegen, sonst lädt macOS die Kameraerweiterung nicht. Nicht auf den Desktop bauen (iCloud zerstört Signaturen).
- Erweiterung nach „Webcam einrichten“ in Systemeinstellungen → Anmeldeobjekte & Erweiterungen → Kameraerweiterungen erlauben.
- Mach-Service-Name der Erweiterung muss mit ihrer App-Group beginnen (`8TV3YVJUTQ.de.procam.studio.camera`).
- Info.plist/Entitlements werden von XcodeGen erzeugt – alles in `project.yml` unter `properties:`.
- Braucht die Metal-Toolchain (`xcodebuild -downloadComponent MetalToolchain`).
- Mac merkt sich die letzten Einstellungen und spielt sie beim Verbinden zurück aufs iPhone.

## Stresstest
`swiftc -O tools/stress/main.swift Shared/Wire.swift Shared/CameraModel.swift -o build/stress && build/stress 0.5`
(ProCam Studio vorher beenden, iPhone-App offen.) Fährt jedes Objektiv × Format × fps × Log/HDR und alle
Regler über ihre Grenzen; meldet Abstürze, abgelehnte Werte und Stufen ohne Bild samt Pipeline-Zählern.

## Gelernt
- AVFoundation wirft NSExceptions bei ungültigen Werten → alle Geräte-Aufrufe über `ObjCTry` (`safely`).
- Messwerte nie vom Main-Thread lesen, während die Session umkonfiguriert → nur auf `sessionQueue`.
- VideoToolbox-Encoder kann in EncodeFrame dauerhaft hängen (4K-Wechsel, war mit MaxFrameDelayCount=1) → `EncoderHost` mit Wächter.
- Apple Log gibt es auf dem 15 Pro nur als 10-Bit **4:2:2** (`x422`), nicht als `x420`.

## Stand (08.10.2026)
Getestet: Verbindung, Live-Bild 1080p30 HEVC, Objektiverkennung, Automatik-Werte, Scopes.
Stresstest grün (306 Schritte, inkl. Apple Log, Blur, alle Regler). Noch nicht getestet: virtuelle Kamera (Freigabe nötig), LUT-Datei.
Offen: USB-Verbindung, Ton (virtuelles Mikrofon).

## Windows (`Windows/`)
WPF-App (C#), gleiches Protokoll. FFmpeg 9.0 (LGPL) dekodiert, softcam (DirectShow) liefert die Webcam
„ProCam iPhone“ – in CI mit eigenem Namen/CLSID gepatcht (`{5B0E1D52-…}`, muss zu `VirtualCamera.Clsid` passen).
- Repo: github.com/dailyspryse/procam (öffentlich), CI `.github/workflows/windows.yml` baut + testet auf windows-latest:
  Selbsttest (Protokoll gegen Swift-JSON, Dekodieren mit Farbprüfung), Webcam end-to-end (ffmpeg dshow greift Bild ab),
  UI mit Test-iPhone (`--fakephone`) + Screenshot. Releases: `gh release create`.
- Lokal kompilieren: `~/.dotnet/dotnet build Windows/ProCamStudio -c Release`; Tests ohne Windows:
  `cd Windows/LocalTest && ~/.dotnet/dotnet run -c Release` (nutzt Homebrew-FFmpeg 9 → AutoGen-Version muss passen).
- Testdaten neu erzeugen: `tools/testvector` (siehe Dateikopf).
- **Windows 11 = Media-Foundation-Kamera** (`Windows/VirtualCamera`, Basis VCamSample/MIT): Media Source läuft im
  Frame-Server-Dienst und liest Frames aus `Global\ProCamVirtualCamera` (Layout in FrameGenerator.cpp ↔ MfFrameWriter).
  Nur Dienste dürfen Global-Objekte anlegen → die Source legt an, Studio öffnet. Einrichten (UAC): DLL nach
  Program Files kopieren (Dienste + AppContainer brauchen Lesezugriff), regsvr32, `procam_vcamctl install` (systemweit).
  Name in Apps: „ProCam iPhone (Windows Virtual Camera)“. Windows 10 → softcam (DirectShow).
- **Falle:** `IMFVirtualCamera::Start` → 0x80070005, wenn Kamera-Datenschutz für Desktop-Apps aus ist
  (ConsentStore\webcam = Deny). Studio warnt davor; CI schaltet es ein.
