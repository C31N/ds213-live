# DS213 Live

Lokale Windows-Oberfläche und PowerShell-Schnittstelle für das Miniware DS213. Unabhängiges Projekt, nicht vom Hersteller freigegeben.


## Oberfläche starten

Voraussetzung ist Windows mit PowerShell 7 (64 Bit) und WPF. Doppelklick auf `DS213-Live.cmd` startet die lokale Hardwareansicht. Die Schalter `--demo` und `--local` starten die Simulation bzw. die Hardwareansicht mit lokaler Schnittstelle. Ohne Gerät im Projektordner:

```powershell
pwsh -STA -NoProfile -File .\DS213-Dashboard.ps1 -Demo
```

![Demo des Windows-Dashboards mit zwei synthetischen Kurven](docs/dashboard-demo.png)

Die Demo verwendet ausdrücklich gekennzeichnete künstliche Daten. Für Hardware `-Demo` weglassen. Die Anwendung benötigt ein **kompatibles USB-Laborprofil**. Die gewöhnliche Hersteller-Firmware unterstützt diesen Modus nicht. Dieses Repository veröffentlicht weder Firmware-Binärdateien noch einen Ersatz für die Hersteller-Firmware.

Das Dashboard zeigt A/B-Kurven, Start/Stopp, Zeitbasis sowie Kanalbereich und AC/DC-Kopplung. Wenn die Firmware die Funktionen anbietet, zeigt es auch Vavg separat an und kann die vertikale Kurvenposition setzen. Die Kurven selbst sind **ADC-Rohwerte**. Beim schnellen Laborprofil liefert das Gerät beide Kanäle gemeinsam aus demselben Messfenster. Je Kanal werden höchstens 240 gleichmäßig ausgewählte Punkte übertragen; die Rohdatenkurve ist deshalb kein verlustfreier Datenstrom. Ältere Laborprofile übertragen die Kanäle nacheinander.

## Lokale Schnittstelle für Skripte und Assistenten

WinUSB wird von genau einem Prozess gleichzeitig verwendet. Bei geöffnetem Dashboard: Mit `-LocalInterface` starten und vom CLI `-ViaDashboard` verwenden. Das Dashboard hält den USB-Zugriff und bearbeitet Anfragen in derselben Reihenfolge wie seine Bedienelemente. Die lokale Named Pipe ist standardmäßig aus, nur für denselben Windows-Benutzer freigegeben und lehnt entfernte Clients ab. Kein TCP-/HTTP-Port und kein Cloudserver. Ohne Dashboard kann das CLI direkt auf das DS213 zugreifen. Ein Fehler im Dashboard-Modus führt nicht zu einem direkten USB-Ersatzversuch. Im Standard-Laborprofil erfolgt die Freigabe mit **■ + ●** und läuft nach 60 Sekunden ab. Das separate 0224-Kabelprofil ist eine ausdrücklich gewählte Variante für einen vertrauenswürdigen PC: Der Zugriff beginnt mit der USB-Konfiguration, endet beim Trennen oder Deaktivieren der Verbindung und kann am Gerät mit **■ + ●** gesperrt werden.

```powershell
pwsh -NoProfile -File .\DS213-Cli.ps1 -Action frame
pwsh -NoProfile -File .\DS213-Cli.ps1 -Action input -Channel 0 -RangeIndex 8 -CouplingCode 1
pwsh -NoProfile -File .\DS213-Cli.ps1 -Action position -Channel 0 -Position 95
```

Bei geöffnetem Dashboard (erstes Terminal):

```powershell
pwsh -STA -NoProfile -File .\DS213-Dashboard.ps1 -LocalInterface
```

Im zweiten Terminal:

```powershell
pwsh -NoProfile -File .\DS213-Cli.ps1 -ViaDashboard -Action frame
```

Beim Start mit `-Demo -LocalInterface` liefert die Schnittstelle ausschließlich ausdrücklich als Demo gekennzeichnete Daten. Bei einer fehlgeschlagenen Einstellungsbestätigung den Gerätezustand abfragen statt denselben Befehl blind zu wiederholen.

Das erste Beispiel liest Status und verfügbare Daten als JSON. Das zweite stellt Kanal A auf DC und 5 V/div bei ×1; die Änderung wird zurückgelesen. Das dritte positioniert Kanal A bei unterstützter Firmware. Weitere Aktionen: `run`, `hold`, `timebase -Index 0..21` (einen einzelnen Index angeben).

- Kanal: 0 = A, 1 = B.
- Bereichsindex bei ×1: 0–9 entsprechen 10 mV, 20 mV, 50 mV, 100 mV, 200 mV, 500 mV, 1 V, 2 V, 5 V und 10 V pro Division.
- Kopplung: 1 = DC ×1, 2 = AC ×1, 3 = DC ×10, 4 = AC ×10. Beim Wechsel der Tastkopfeinstellung muss der physische Schalter am Tastkopf zum ausgewählten Faktor passen. Nur nach eigener Prüfung `-ProbeSwitchMatches` angeben.
- Kurvenposition: 5–195, nur für unterstützte Firmware und während der Abtastung.
- JSON mit `State=Locked` enthält keine Messdaten. Nicht unterstützte oder ungültige Vavg-Werte sind `null`. Bei USB-Ausfall oder einer verspäteten Antwort bleibt die letzte Kurve als Verlauf gekennzeichnet. Einstellungen gehen beim Wiederverbinden nicht erneut ans Gerät. Der USB-Treiber quittiert nur unterstützte Befehle; Erfolg ist kein Kalibriernachweis.

## Tests

```powershell
pwsh -NoProfile -File .\tests\Transport.Tests.ps1
pwsh -NoProfile -File .\tests\Worker.Tests.ps1
pwsh -NoProfile -File .\tests\Paired.Tests.ps1
pwsh -STA -NoProfile -File .\DS213-Dashboard.ps1 -SelfTest
```

Die Software ist experimentell. Angezeigte Spannungen nicht für sicherheitsrelevante Messungen verwenden. Keine Netzspannung oder unbekannt geerdeten Schaltungen anschließen.

Keine gerätespezifischen Kalibrierdateien, Seriennummern, Lizenzdaten, privaten Firmware-Dateien oder Messmitschnitte in Issues und Pull Requests hochladen.
