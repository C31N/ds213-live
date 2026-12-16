# DS213 Live

Lokale Windows-Oberfläche und PowerShell-Schnittstelle für das Miniware DS213. Unabhängiges Projekt, nicht vom Hersteller freigegeben.


## Windows-Beta 0.1.0-beta.1

Im ZIP zuerst **START-HIER.html** öffnen. **DS213-Demo.cmd** startet ohne Gerät; **DS213-USB-UART.cmd** startet die Liveansicht mit UART-Dialog und lokaler Schnittstelle. Für Live-USB braucht das Gerät bereits ein kompatibles USB-Laborprofil. Ohne dieses Profil ist die Windows-Beta als Demo und Offline-Analyse nutzbar. Es werden weder Firmware noch Treiber mitgeliefert.

Die Windows-Erstabnahme und der Hardwaretest für I²C/SPI stehen aus. Android folgt als eigene Projektphase, siehe [Android-Ausblick](docs/android-ausblick.md).

## Oberfläche starten

Voraussetzung ist Windows mit PowerShell 7.6 oder neuer (x64) und WPF. Doppelklick auf `DS213-Live.cmd` startet die lokale Hardwareansicht. Die Schalter `--demo` und `--local` starten die Simulation bzw. die Hardwareansicht mit lokaler Schnittstelle. Ohne Gerät im Projektordner:

```powershell
pwsh -STA -NoProfile -File .\DS213-Dashboard.ps1 -Demo
```

![Demo des Windows-Dashboards mit zwei synthetischen Kurven](docs/dashboard-demo.png)

Die Demo verwendet ausdrücklich gekennzeichnete künstliche Daten. Für Hardware `-Demo` weglassen. Die Anwendung benötigt ein **kompatibles USB-Laborprofil**. Die gewöhnliche Hersteller-Firmware unterstützt diesen Modus nicht. Dieses Repository veröffentlicht weder Firmware-Binärdateien noch einen Ersatz für die Hersteller-Firmware.

Das Dashboard zeigt A/B-Kurven, Start/Stopp, Zeitbasis sowie Kanalbereich und AC/DC-Kopplung. Wenn die Firmware die Funktionen anbietet, zeigt es auch Vavg separat an und kann die vertikale Kurvenposition setzen. Die Kurven selbst sind **ADC-Rohwerte**. Beim schnellen Laborprofil liefert das Gerät beide Kanäle gemeinsam aus demselben Messfenster. Je Kanal werden höchstens 240 gleichmäßig ausgewählte Punkte übertragen; die Rohdatenkurve ist deshalb kein verlustfreier Datenstrom. Ältere Laborprofile übertragen die Kanäle nacheinander.

## Messblock speichern und offline analysieren

Mit privatem USB-Laborprofil **0225** im laufenden Messbetrieb **Messblock sichern…** wählen, einen Dateinamen vergeben und die Aufnahme in der geöffneten Analyse prüfen. Das Gerät friert ein A/B-Fenster für die Übertragung ein. Die App akzeptiert nur vollständige, zusammengehörige Seiten. Speichern sichert alle vom Firmware-Erfassungspfad veröffentlichten Samplepaare, nicht nur die Vorschau. Die Begrenzung auf höchstens 512 Paare ist keine Zusicherung über den gesamten FPGA-Speicher. Bei Überlauf wird kein vollständiger Block vorgetäuscht.

In **Offline-Analyse…** lässt sich eine `.ds213rec`-Datei auch ohne Gerät öffnen. Die zwei Cursor grenzen die Auswahl ein; die Statistik gilt nur für die Stelle zwischen ihnen. CSV enthält je Zeile den Sampleindex und beide unkalibrierten ADC-Codes. Die native Aufnahme enthält zusätzlich den Software-Publikationszähler, den Empfangszeitpunkt am PC und Geräteeinstellungen. Publikationszähler und Empfangszeitpunkt sind keine Hardware-Trigger-ID und keine Abtastzeit. Das Format speichert einzelne Messfenster, keinen lückenlosen Strom. Deshalb gibt es keine angezeigte Volt-, Zeit- oder Frequenzmessung auf Basis dieser Rohdaten. Der Geräte-Mittelwert in Live bleibt separat gekennzeichnet.

Der **Periodenhinweis** prüft jeden Kanal nur zwischen den Cursorn des aktuellen Messfensters. Er nennt entweder eine mögliche Wiederholung in Samples oder den Grund, warum keine Schätzung möglich ist. Mindestens drei regelmäßige Intervalle auf steigenden und fallenden Flanken sind nötig. Ein plausibler Kandidat ist kein Nachweis der Grundfrequenz: Aliasing, regelmäßige Störungen und Oberschwingungen können täuschen. Ohne extern verifizierte Abtastzeit gibt es keine Anzeige in Hertz.

Mit **Vergleich laden…** in der Offline-Analyse lassen sich zwei Dateien öffnen. Bei gleicher Punktzahl, Quelle (Gerät oder Demo) und gleichen gespeicherten Geräteeinstellungen erscheint die zweite Kurve gestrichelt über der ersten. Die Referenz lässt sich mit dem Regler oder den Schritten −1/+1 um ganze Sampleindizes verschieben. Plus bedeutet rechts, beide Referenzkanäle verschieben sich gemeinsam. **Auf 0** setzt die Anzeige zurück; beim Wechsel einer Datei oder eines Messfensters wird ebenfalls auf 0 zurückgesetzt. Die Cursor nennen Hauptindex und ursprünglichen Referenzindex; ohne Überlappung bleibt die Differenz leer. Es wird nichts interpoliert oder an den anderen Rand übernommen. Aufnahme und CSV behalten ihre Originalindizes und Originaldaten. Das ist ein visueller Vergleich, keine Trigger- oder Phasenausrichtung und keine Kalibrierung. Weichen Einstellungen oder Punktzahl ab, zeigt das Programm zwei getrennte Fenster mit eigenen Indizes und nennt die Unterschiede. Weder werden Punkte ergänzt noch wird zwischen Messfenstern eine Zeitachse konstruiert. CSV exportiert weiterhin nur die geöffnete Hauptaufnahme.

### Aufnahmeserie als Filmstreifen

In **Offline-Analyse…** kannst du **10 Blöcke aufnehmen…** wählen, wenn das Live-Dashboard mit lokaler Schnittstelle geöffnet ist. Die Abfragen laufen nacheinander; das aktuelle Ergebnis wird nach jedem Abruf lokal gespeichert. Das Live-Dashboard bleibt Eigentümer der USB-Verbindung. Bei einer unterbrochenen Verbindung oder einem erkannten Zählerrücksprung stoppt die Serie; vorhandene Blöcke bleiben in der Datei. Dieselbe Firmware-Publikation wird nicht als neues Fenster übernommen.

Mit **Filmstreifen öffnen…** kannst du eine Serien-Datei (*.ds213series) oder bis zu 64 einzelne Aufnahmen (*.ds213rec) auswählen. Einzeldateien werden nach Empfangszeit am PC sortiert. Jede Kachel zeigt ein in sich vollständiges übertragenes Fenster; die Anzahl der Samplepaare kann auch bei unveränderter Zeitbasis wechseln. Fehlende Abrufe haben eine eigene Kachel, keine Kurve und keinen CSV-Export. Es gibt keine verbundene Zeitachse. Der Verlauf zwischen den Fenstern ist nicht erfasst; die beim Überfahren angezeigte PC-Empfangszeit ist keine Gerätezeit. Ein Klick zeigt ausschließlich das gewählte Fenster in der Analyse. CSV exportiert nur dieses Fenster.

Optional lässt sich die Serie über eine lokale Kommandozeile anstoßen, wenn das Dashboard mit '-LocalInterface' läuft:

~~~powershell
pwsh -NoProfile -File .\DS213-Collect.ps1 -Path .\messung.ds213series -Count 5 -PauseMs 800
pwsh -NoProfile -STA -File .\DS213-Analyse.ps1 -SeriesPath .\messung.ds213series
~~~

**Referenz merken** legt die aktuelle A-Vorschau als gestrichelte Vergleichskurve hinter die Live-Kurve. Bei abweichenden Einstellungen oder einer unterbrochenen Messung wird die Referenz ausgeblendet. Sie ist kein Bestandteil einer Rohaufnahme.

Die unabhängige Analyse kann auch direkt gestartet werden:

~~~powershell
pwsh -STA -NoProfile -File .\DS213-Analyse.ps1
pwsh -STA -NoProfile -File .\DS213-Analyse.ps1 -Demo
~~~

Bei aktiviertem lokalen Dashboard-Zugriff kann `DS213-Cli.ps1 -ViaDashboard -Action capture` einen ungekürzten Block als JSON lesen. Dieser Befehl schreibt selbst keine Datei und wird nicht automatisch wiederholt.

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

### Digitalkanäle und Decoder (Laborprofil 0226)

Aufnahmen aus Laborprofil **0226** enthalten A/B (ADC) und C/D (0/1) in einem Fenster mit denselben Sampleindizes. Die Offline-Analyse zeigt C/D als Treppenlinien; CSV enthält zusätzlich `c_logic` und `d_logic`. Aufnahmen aus 0225 bleiben lesbar und erhalten keine erfundenen C/D-Spuren. Das ist blockweise Erfassung, kein kontinuierlicher Logik-Mitschnitt.

I²C und SPI sind **experimentelle Offline-Dekoder**; der Test an einem echten Bus steht aus. Unter **Protokolldecoder** kannst du je Aufnahme I²C (7-Bit-Adresse, ACK/NACK, C/D-Rollen umkehrbar) oder UART 8N1 lesen. UART nutzt C/D direkt oder eine DC-Aufnahme auf A/B mit zwei ADC-Schwellen, die den unteren und oberen Pegel trennen. Im Zwischenbereich bleibt der letzte Zustand erhalten. Die Zahlen sind ADC-Counts, keine Volt.

Gib **Samples/Bit** ein, keine Baudrate. Der Decoder beginnt erst nach mindestens 9,5 Bitzeiten beobachtetem High-Pegel; ohne diese Reserve meldet er „UART: kein sicherer Start“. Ein am Rand abgeschnittenes Byte oder ein fehlerhaftes Stoppbit wird nicht als Datenbyte ausgegeben. Ein lückenloser Datenstrom ohne beobachteten Leerlauf kann deshalb unentschlüsselt bleiben. USB-Teilpakete eines Messblocks werden vollständig zusammengesetzt; zwischen getrennten Messfenstern werden weder Daten noch Protokollzustände verbunden. Absolute Abtastzeit und elektrische Schwellwerte sind nicht kalibriert.

```powershell
pwsh -NoProfile -File .\DS213-Decode.ps1 -Path <aufnahme.ds213rec> -Protocol Uart8N1 -Channel A -SamplesPerBit 15.625 -UartLow 170 -UartHigh 210
```

Die Beispielschwellen müssen zu deiner eigenen Aufnahme passen.

Beim erneuten Öffnen der exklusiven Live-USB-Verbindung verwirft die App eine etwaige Restantwort der früheren Sitzung. Sie wiederholt keine Befehle und verwendet die Restantwort nicht als Messdaten.

### Gezielte UART-Aufnahme mit Vorlauf

In der Windows-Liveansicht mit lokaler Schnittstelle (`DS213-Live.cmd --local`) **UART-Start erfassen** anklicken. Kanal und Samples pro Bit wählen, bei A/B beide ADC-Schwellen eintragen, dann **Speicherort wählen und starten**. Die App wartet höchstens etwa 20 Sekunden; bei **Abbrechen** wird kein Ergebnis gespeichert. Nach einem Treffer öffnet **In Analyse öffnen** den gespeicherten Block. Vorhandene Dateien werden nicht überschrieben.

Bei laufender Windows-Liveansicht sucht `DS213-UartCapture.ps1` nach einem **neuen Messblock**, der vor der fallenden Startflanke mindestens 9,5 Bitzeiten High und danach ein vollständiges 8N1-Byte enthält. Es speichert den unveränderten Messblock und gibt den Sampleindex der Flanke, Vorlauf und erkanntes Byte aus. Ohne Treffer innerhalb der Grenze wird keine Datei gespeichert. Die Geräteeinstellungen bleiben unverändert. Die Vorprüfung misst die tatsächliche Blockgröße und weist zu lange Einstellungen ab; während der Suche werden kürzere Blöcke übersprungen.

```powershell
pwsh -NoProfile -File .\DS213-UartCapture.ps1 -Path <aufnahme.ds213rec> -Channel A -SamplesPerBit 15.625 -Low 170 -High 210 -TimeoutSeconds 20
```

Das ist ein softwareseitiger Triggerfilter für vorhandene Gerätefenster, kein durchgehender Mitschnitt und kein garantierter Hardware-Vortrigger. Die Beispieleingaben für A/B setzen DC-Kopplung voraus und müssen zum aufgezeichneten Signal passen. Bei C/D entfallen `-Low` und `-High`.

### SPI (8 Bit, eine Datenrichtung)

In der Offline-Analyse unter **Protokolldecoder** SPI wählen. C und D sind Takt und Daten, bei Bedarf vertauschbar. CS wird aus der aufgezeichneten Gleichspannungsspur A oder B über zwei einzutragende ADC-Schwellen gebildet. Die obere und untere Schwelle müssen die tatsächlich aufgezeichneten Pegel trennen. Im Bereich zwischen den Schwellen hält der Decoder den letzten stabilen Zustand. Standard ist die untere Schwelle aktiv; für invertierte Pegel kann **Obere Schwelle aktiv** gewählt werden. Die Rohwerte sind keine Voltangaben.

Modus 0–3 und MSB/LSB zuerst sind wählbar ([SPI-Modustabelle](https://onlinedocs.microchip.com/oxy/GUID-A9964E93-D46C-42E6-98D2-4ED783ABB2CE-en-US-2/GUID-0E901CC4-8D8D-458D-8FF5-8898F0C41259.html)). Ein Rahmen zählt nur, wenn beide CS-Flanken und alle vollständigen Bytes in derselben Aufnahme liegen. Gleichzeitige, zu enge oder instabile Takt-/Datenübergänge werden konservativ abgewiesen. Es gibt keinen Busmitschnitt über Aufnahmegrenzen hinweg und keine gleichzeitige MOSI/MISO-Decodierung. Ein echter SPI-Bus wurde noch nicht abgenommen.

```powershell
pwsh -NoProfile -File .\DS213-Decode.ps1 -Path <aufnahme.ds213rec> -Protocol Spi8 -Channel C -SelectChannel A -SpiMode 0 -SelectLow 80 -SelectHigh 165
```

Die Zahlen im Beispiel gelten nur für das synthetische Signal. Passe sie an das aufgezeichnete CS-Signal an.

### Flankentrigger vom PC (Laborprofil 0227)

Im Dashboard **Flankentrigger** öffnen: **CH A/B/C/D** und **Fallend/Steigend** wählen, danach **Trigger setzen**. Die geräteseitige Einstellung wird separat zurückgelesen. **AUTO/NORM/SINGLE** bleiben unverändert; **ROLL** und **HOLD** nehmen keine Änderung an. In AUTO kann das Gerät weiterhin auch ohne passenden Trigger auffrischen. Das Rücklesen bestätigt die Einstellung, nicht das Eintreffen einer Flanke. Der Befehl startet das aktuelle Messfenster neu; ältere Teildaten werden verworfen. Bei USB-Fehlern wird nicht automatisch erneut geschrieben.

```powershell
pwsh -NoProfile -File .\DS213-Cli.ps1 -ViaDashboard -Action trigger -Source 2 -Edge 1
```

Quelle 0–3 entspricht A–D; die Flanke ist 0=fallend oder 1=steigend. Das Beispiel setzt C steigend. Ältere USB-Profile behalten ihre bisherigen Funktionen, zeigen aber diese Steuerung nicht.

## Tests

```powershell
pwsh -NoProfile -File .\tests\Transport.Tests.ps1
pwsh -NoProfile -File .\tests\Worker.Tests.ps1
pwsh -NoProfile -File .\tests\Paired.Tests.ps1
pwsh -NoProfile -File .\tests\Capture.Tests.ps1
pwsh -NoProfile -File .\tests\Series.Tests.ps1
pwsh -NoProfile -File .\tests\Period.Tests.ps1
pwsh -NoProfile -File .\tests\LogicCapture.Tests.ps1
pwsh -NoProfile -File .\tests\LogicDecode.Tests.ps1
pwsh -NoProfile -File .\tests\SpiDecode.Tests.ps1
pwsh -STA -NoProfile -File .\DS213-Analyse.ps1 -SelfTest
pwsh -STA -NoProfile -File .\DS213-Dashboard.ps1 -SelfTest
```

Die Software ist experimentell. Angezeigte Spannungen nicht für sicherheitsrelevante Messungen verwenden. Keine Netzspannung oder unbekannt geerdeten Schaltungen anschließen.

Keine gerätespezifischen Kalibrierdateien, Seriennummern, Lizenzdaten, privaten Firmware-Dateien oder Messmitschnitte in Issues und Pull Requests hochladen.
