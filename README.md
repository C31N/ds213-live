# DS213 Live

Lokale Windows-Oberfläche und PowerShell-Schnittstelle für das Miniware DS213. Unabhängiges Projekt, nicht vom Hersteller freigegeben.


## Oberfläche starten

Voraussetzung ist Windows mit PowerShell 7 (64 Bit) und WPF. Doppelklick auf `DS213-Live.cmd` startet die lokale Hardwareansicht. Die Schalter `--demo` und `--local` starten die Simulation bzw. die Hardwareansicht mit lokaler Schnittstelle. Ohne Gerät im Projektordner:

```powershell
pwsh -STA -NoProfile -File .\DS213-Dashboard.ps1 -Demo
```

![Demo des Windows-Dashboards mit zwei synthetischen Kurven](docs/dashboard-demo.png)

Wenn PowerShell 7 oder die Dashboard-Datei fehlt, bleibt der interaktive Start mit einer Fehlermeldung stehen. Auch ein Programmabbruch in der Demo oder lokalen Hardwareansicht zeigt den Fehlercode und wartet auf eine Taste. `--self-test` ist für automatisierte Prüfungen gedacht und wartet nicht auf eine Taste.

Die Demo verwendet ausdrücklich gekennzeichnete künstliche Daten. Für Hardware `-Demo` weglassen. Die Anwendung benötigt ein **kompatibles USB-Laborprofil**. Die gewöhnliche Hersteller-Firmware unterstützt diesen Modus nicht. Dieses Repository veröffentlicht weder Firmware-Binärdateien noch einen Ersatz für die Hersteller-Firmware.

Das Dashboard zeigt A/B-Kurven, Start/Stopp, Zeitbasis sowie Kanalbereich und AC/DC-Kopplung. Wenn die Firmware die Funktionen anbietet, zeigt es auch Vavg separat an und kann die vertikale Kurvenposition setzen. Die Kurven selbst sind **ADC-Rohwerte**. Beim schnellen Laborprofil liefert das Gerät beide Kanäle gemeinsam aus demselben Messfenster. Je Kanal werden höchstens 240 gleichmäßig ausgewählte Punkte übertragen; die Rohdatenkurve ist deshalb kein verlustfreier Datenstrom. Ältere Laborprofile übertragen die Kanäle nacheinander.

## Messblock speichern und offline analysieren

Mit privatem USB-Laborprofil **0225** im laufenden Messbetrieb **Messblock sichern…** wählen, einen Dateinamen vergeben und die Aufnahme in der geöffneten Analyse prüfen. Das Gerät friert ein A/B-Fenster für die Übertragung ein. Die App akzeptiert nur vollständige, zusammengehörige Seiten. Speichern sichert alle vom Firmware-Erfassungspfad veröffentlichten Samplepaare, nicht nur die Vorschau. Die Begrenzung auf höchstens 512 Paare ist keine Zusicherung über den gesamten FPGA-Speicher. Bei Überlauf wird kein vollständiger Block vorgetäuscht.

In **Offline-Analyse…** lässt sich eine `.ds213rec`-Datei auch ohne Gerät öffnen. Die zwei Cursor grenzen die Auswahl ein; die Statistik gilt nur für die Stelle zwischen ihnen. CSV enthält je Zeile den Sampleindex und beide unkalibrierten ADC-Codes. Die native Aufnahme enthält zusätzlich den Software-Publikationszähler, den Empfangszeitpunkt am PC und Geräteeinstellungen. Publikationszähler und Empfangszeitpunkt sind keine Hardware-Trigger-ID und keine Abtastzeit. Das Format speichert einzelne Messfenster, keinen lückenlosen Strom. Deshalb gibt es keine angezeigte Volt-, Zeit- oder Frequenzmessung auf Basis dieser Rohdaten. Der Geräte-Mittelwert in Live bleibt separat gekennzeichnet.

Der **Periodenhinweis** prüft jeden Kanal nur zwischen den Cursorn des aktuellen Messfensters. Er nennt entweder eine mögliche Wiederholung in Samples oder den Grund, warum keine Schätzung möglich ist. Mindestens drei regelmäßige Intervalle auf steigenden und fallenden Flanken sind nötig. Ein plausibler Kandidat ist kein Nachweis der Grundfrequenz: Aliasing, regelmäßige Störungen und Oberschwingungen können täuschen. Ohne extern verifizierte Abtastzeit gibt es keine Anzeige in Hertz.

Mit **Vergleich laden…** in der Offline-Analyse lassen sich zwei Dateien öffnen. Bei gleicher Punktzahl, Quelle (Gerät oder Demo) und gleichen gespeicherten Geräteeinstellungen erscheint die zweite Kurve gestrichelt über der ersten. Die Referenz lässt sich mit dem Regler oder den Schritten −1/+1 um ganze Sampleindizes verschieben. Plus bedeutet rechts, beide Referenzkanäle verschieben sich gemeinsam. **Auf 0** setzt die Anzeige zurück; beim Wechsel einer Datei oder eines Messfensters wird ebenfalls auf 0 zurückgesetzt. Die Cursor nennen Hauptindex und ursprünglichen Referenzindex; ohne Überlappung bleibt die Differenz leer. Es wird nichts interpoliert oder an den anderen Rand übernommen. Aufnahme und CSV behalten ihre Originalindizes und Originaldaten. Das ist ein visueller Vergleich, keine Trigger- oder Phasenausrichtung und keine Kalibrierung. Weichen Einstellungen oder Punktzahl ab, zeigt das Programm zwei getrennte Fenster mit eigenen Indizes und nennt die Unterschiede. Weder werden Punkte ergänzt noch wird zwischen Messfenstern eine Zeitachse konstruiert. CSV exportiert weiterhin nur die geöffnete Hauptaufnahme.

### Aufnahmeserie als Filmstreifen

In **Offline-Analyse…** kannst du **10 Blöcke aufnehmen…** wählen, wenn das Live-Dashboard mit lokaler Schnittstelle geöffnet ist. Die Abfragen laufen nacheinander; das aktuelle Ergebnis wird nach jedem Abruf lokal gespeichert. Das Live-Dashboard bleibt Eigentümer der USB-Verbindung. Bei einer unterbrochenen Verbindung oder einem erkannten Zählerrücksprung stoppt die Serie; vorhandene Blöcke bleiben in der Datei. Dieselbe Firmware-Publikation wird nicht als neues Fenster übernommen.

Mit **Filmstreifen öffnen…** kannst du eine Serien-Datei (*.ds213series) oder bis zu 64 einzelne Aufnahmen (*.ds213rec) auswählen. Einzeldateien werden nach Empfangszeit am PC sortiert. Jede Kachel zeigt ein in sich vollständiges übertragenes Fenster; die Anzahl der Samplepaare kann auch bei unveränderter Zeitbasis wechseln. Fehlende Abrufe haben eine eigene Kachel, keine Kurve und keinen CSV-Export. Es gibt keine verbundene Zeitachse. Der Verlauf zwischen den Fenstern ist nicht erfasst; die beim Überfahren angezeigte PC-Empfangszeit ist keine Gerätezeit. Ein Klick zeigt ausschließlich das gewählte Fenster in der Analyse. CSV exportiert nur dieses Fenster. Aufnahme- und Serienimporte weisen doppelte JSON-Feldnamen (auch unterschiedliche Schreibweisen) zurück, anstatt widersprüchliche Messdaten stillschweigend zu überschreiben.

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

WinUSB wird von genau einem Prozess gleichzeitig verwendet. Bei geöffnetem Dashboard: Mit `-LocalInterface` starten und vom CLI `-ViaDashboard` verwenden. Das Dashboard hält den USB-Zugriff und bearbeitet Anfragen in derselben Reihenfolge wie seine Bedienelemente. Ein bereits per Geräte-Rücklesen bestätigter Stellbefehl oder vollständiger Messblock bleibt bestätigt, wenn erst die nachfolgende Statusabfrage scheitert: `Ok=true`, `Frame.State=Error` und `Message` beschreiben den Verbindungsverlust getrennt. Das bedeutet keinen aktuellen Gerätestatus und führt nie zu einer Wiederholung. Ohne erfolgreiche Befehlsbestätigung bleibt `Ok=false`. Die lokale Named Pipe ist standardmäßig aus, nur für denselben Windows-Benutzer freigegeben und lehnt entfernte Clients ab. Kein TCP-/HTTP-Port und kein Cloudserver. Ohne Dashboard kann das CLI direkt auf das DS213 zugreifen. Ein Fehler im Dashboard-Modus führt nicht zu einem direkten USB-Ersatzversuch. Im Standard-Laborprofil erfolgt die Freigabe mit **■ + ●** und läuft nach 60 Sekunden ab. Das separate 0224-Kabelprofil ist eine ausdrücklich gewählte Variante für einen vertrauenswürdigen PC: Der Zugriff beginnt mit der USB-Konfiguration, endet beim Trennen oder Deaktivieren der Verbindung und kann am Gerät mit **■ + ●** gesperrt werden.

Steuerparameter werden sowohl am Eingang der lokalen Schnittstelle als auch unmittelbar vor einem Gerätebefehl geprüft. Es sind nur die dokumentierten ganzzahligen Werte und Schlüsselnamen zulässig; doppelte JSON-Felder und zusätzliche Parameter werden abgewiesen. Die Tastkopfbestätigung muss ein echtes Boolean sein, nicht die Zeichenfolge "false" oder eine Zahl. Ungültige Parameter lösen keinen USB-Stellbefehl aus. Die physische Stellung des Tastkopfs ist weiterhin selbst zu prüfen.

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

Unter **C/D-Protokolldecoder** kannst du je Aufnahme I²C (7-Bit-Adresse, ACK/NACK, C/D-Rollen umkehrbar) oder UART 8N1 (C oder D) lesen. Für UART gib **Samples/Bit** ein, keine Baudrate. Der Decoder setzt sich an USB-Grenzen nicht zurück, weil er erst nach vollständiger Prüfung des Blocks startet. Zwischen Messfenstern werden weder Daten noch Protokollzustände verbunden. Die absolute Abtastzeit und elektrische Schwellwerte sind nicht kalibriert.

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

## Signalstudio: UART und klassisches CAN

**Beim Öffnen einer neuen Aufnahme:** Nur vorhandene und zum Protokoll passende Spuren sind auswählbar. Bei reinen A/B-Aufnahmen wird A statt einer fehlenden C/D-Spur gewählt. Samples/Bit, Abtastrate, Baudrate und ADC-Schwellen werden bewusst geleert; Invertierung und optionale Profile werden zurückgesetzt, UART startet mit 8N1. Damit können Zeitbasis oder Pegelschwellen einer anderen Aufzeichnung nicht unbemerkt in die neue Auswertung gelangen. Bitzeit bei Bedarf schätzen, anschließend den passenden Wert ausdrücklich eintragen. Eine fehlgeschlagene Aufnahme kann keine alte Auswertung exportieren.

Im Dashboard **Signalstudio…** drücken oder direkt `DS213-Live.cmd --signals` starten. Eingabe: eine zusammenhängende native 0226/0227-Mischaufnahme (`.ds213rec`) oder eine Digital-CSV mit exakt `sample_index,c_logic,d_logic` (alternativ der DS213-Mischkopf). Index beginnt bei 0 und steigt lückenlos um eins; C/D sind 0/1. CSV mit bis zu zwei Millionen Samples wird gelesen, nicht aus mehreren Messblöcken erfunden. Der Mischkopf bewahrt die A/B-Rohcounts unverändert neben C/D. Auch der A/B-CSV-Export der Offline-Analyse (`sample_index,a_adc_count,b_adc_count`) kann im Signalstudio für Rohsignalansicht und VCD-Export erneut geöffnet werden. Für A/B-Protokolldekodierung bleibt die native `.ds213rec` mit passenden Einstellungen erforderlich; die CSV erfindet keine C/D-Spuren. CSV/BUF ohne verifizierte native Geräteparameter erlauben nur die C/D-Dekodierung; A/B werden nicht als kalibrierte oder native Logikquelle dargestellt. A/B- und Differenzdekodierung werden nur bei passenden nativen DC-Einstellungen angeboten. Nur wenn die CSV tatsächlich aus einer zusammenhängenden Aufnahme stammt, ist die Zeitbeziehung zulässig.

- **UART:** 5–9 Datenbits, keine/gerade/ungerade Parität, 1/2 Stoppbits, invertierte Pegel, C/D einzeln oder beide zeitlich sortiert. Start- und Endindex, Hexwert, Paritäts- und Rahmenfehler; ein fehlerhaftes/unvollständiges Zeichen wird nicht als gültiges Datum ausgegeben. Im JSON erscheinen beobachtete Zeichenfolgen, getrennt bei einer Pause von 3,5 Bitzeiten. Nach einem Rahmenfehler wertet der Decoder den Rest des Messfensters weiter aus, sobald eine durchgehend ruhende Strecke von mindestens einer vollständigen Zeichenzeit und ein gültiges neues Startbit beobachtet wurden. Ohne diesen Nachweis gibt es keine erfundene Wiederaufnahme. Das sind keine nachgewiesenen Bafang-Anwendungsrahmen.
- **Klassisches CAN 2.0:** Standard-ID (11 Bit) und Extended-ID (29 Bit), RTR, roher DLC 0–15 (klassisch 9–15 = 8 Datenbytes; RTR ohne Nutzdaten), Nutzdaten, Bit-Stuffing, CRC-15, ACK und EOF. Fehlendes ACK, fehlerhafte CRC, Stuff-/Formfehler und unvollständige Frames werden getrennt angezeigt. CAN FD/ungültige reservierte Felder werden nicht als gültige klassische Frames ausgegeben. JSON enthält außerdem beobachtete ID-/Rahmenart-Häufigkeiten und Abstände in Samples.
- **Zeit und Export:** Samples/Bit sind Pflicht, mindestens 8 UART und 4 CAN. Baud/Bitrate lässt sich alternativ nur bei separat bestätigter Abtastrate in Hz eingeben. Zeit bedeutet relative Zeit ab Sample 0, nie die PC-Empfangszeit. Wenn eine positive Abtastrate keine endlichen Zeitwerte erlaubt, wird die Dekodierung abgewiesen. Tabelle ist sortierbar; CSV exportiert Ereignisse erst nach erfolgreicher vollstaendiger CLI-Auswertung, JSON zusätzlich Metadaten/Übersichten. Keine vorhandene Exportdatei wird ohne explizite neue Wahl überschrieben.

Kommandozeile, rein lesend:

~~~powershell
pwsh -NoProfile -File .\DS213-Decode.ps1 -Path aufnahme.ds213rec -Protocol Uart -Channel Both -SamplesPerBit 16 -DataBits 8 -Parity None -StopBits 1 -CsvPath uart.csv
pwsh -NoProfile -File .\DS213-Decode.ps1 -Path signal.csv -Protocol Can -Channel C -SamplesPerBit 8 -CsvPath can.csv
~~~

Die Zahlen sind nur Beispiele, nicht die Bitraten oder Pinbelegung eines bestimmten Bafang-Modells.

**Analoge Rohaufnahmen:** Auch native A/B-Aufnahmen ohne digitale C/D-Spuren können jetzt ausgewertet werden. Für A, B oder A+B zwei ausdrücklich anhand der aufgezeichneten ADC-Rohwerte bestimmte Schaltschwellen eingeben. Hysterese verhindert Pegelflattern; der Beginn muss eindeutig sein. AC-Aufnahmen werden abgelehnt. CAN kann auch auf einer passiv aufgezeichneten A-B-Differenz analysiert werden, wenn beide Spuren dieselben Bereichs-, DC- und Positionseinstellungen haben. Differenzschwellen liegen zwischen -255 und +255 ADC-Counts. Gleiche Einstellungen allein sind kein Kalibriernachweis; die elektrische Eignung eines differenziellen Messaufbaus muss vorab feststehen. Dies ist kein direkter Anschlussvorschlag an einen Motor oder Akku. Ein sicherer passiver CAN-Logikempfänger ist der bevorzugte Weg.

~~~powershell
pwsh -NoProfile -File .\DS213-Decode.ps1 -Path aufnahme.ds213rec -Protocol Uart -Channel A -SamplesPerBit 8 -AnalogLow 110 -AnalogHigh 140
pwsh -NoProfile -File .\DS213-Decode.ps1 -Path aufnahme.ds213rec -Protocol Can -Channel A-B -SamplesPerBit 4 -AnalogLow -30 -AnalogHigh 30
~~~

Die ADC-Schwellen gelten ausschließlich für die synthetischen Testaufnahmen; echte Pegel, Abtastrate und sichere Messverbindung sind noch zu prüfen. Analog-CSV ohne Geräteeinstellungen wird dafür nicht akzeptiert.

**Bitzeit schätzen** liefert auf einer einzelnen Spur mehrere mögliche Sampleabstände samt unterstützenden Flankenintervallen. Zu wenige oder unregelmäßige Übergänge werden entsprechend gemeldet. Die Schätzung setzt keinen Parameter automatisch und ergibt ohne bestätigte Abtastrate keine Baudrate; Mehrdeutigkeiten durch Vielfache bleiben möglich.

**Anzeige filtern:** Spur, gueltig/fehlerhaft, numerische CAN-ID (Hex) und ganze Hex-Datenbytes bzw. ein UART-Zeichen waehlen. `Filtern` anwenden; die Zaehlung zeigt sichtbare/gesamte Ereignisse. `Filter zuruecksetzen` zeigt wieder alle. Ungueltige Eingaben veraendern die vorherige Anzeige nicht. CSV und JSON enthalten immer die vollstaendige Auswertung einschliesslich aller Fehlerereignisse, unabhaengig vom Anzeigefilter.

**Sicherer Export:** CSV- und JSON-Auswertungen werden im Zielordner zuerst vollstaendig geschrieben und danach unter dem gewaehlten Dateinamen veroeffentlicht. Bestehende Dateien werden nicht ueberschrieben. Bei einem normalen Schreib- oder Serialisierungsfehler entsteht keine teilweise Auswertungsdatei; fuer einen erneuten Export einen neuen Namen waehlen.

**Reproduzierbare JSON-Auswertung:** Die Datei enthaelt SHA-256, Dateiname, Groesse und Format der
verwendeten Aufnahme, alle tatsaechlich angewandten Parameter (Pegel, Bitzeit, UART-Rahmen, ADC-Schwellen)
und vorhandene native Aufnahmeeinstellungen. Aenderungen an den Dekodierparametern leeren die alte Ansicht
und sperren den Export, bis erneut ausgewertet wurde. Filter aendern weiterhin nur die Anzeige.

### Bafang UART/CAN passiv untersuchen

Die [Herstellerübersicht UART/CAN](https://www.bafang-e.com/en/media/blog/blog-post/detail/500) unterscheidet beide Kommunikationsarten, enthält aber keine universelle Zuordnung aller modell-/firmwarespezifischen Nutzdaten. Dieses Werkzeug zeigt Rohbytes, CAN-IDs und Protokollfehler; es erfindet keine Bedeutungen wie Drehmoment oder Geschwindigkeit. Maßgeblich sind passende Herstellerdokumentation und echte, freigegebene Mitschnitte. Protokollrahmen basieren auf [Bosch CAN 2.0](https://esd.cs.ucr.edu/webres/can20.pdf) und [Microchip UART](https://developerhelp.microchip.com/xwiki/bin/view/products/mcu-mpu/32bit-mcu/ap-exercises/lab7/step1/).

Nur einen geeigneten, passiven Logikempfang verwenden: CAN-H/CAN-L sind keine TTL-Logikeingänge, daher für C/D einen geeigneten CAN-Empfänger mit sicherem Pegel und passivem RX-Ausgang verwenden; keine zusätzliche Busterminierung, keine Sendefunktion. Beim UART ebenfalls Pegel und Massebezug vorab prüfen; niemals Motor-/Akkuversorgung an Logikeingänge anschließen. Kein aktives Senden, keine Änderung von Motorparametern.

Das private DS213-Laborprofil liefert einzelne begrenzte Fenster (bis zu 512 Samples), so dass insbesondere lange/Extended-CAN-Frames oder höher aufgelöste UART-Folgen abgeschnitten sein können. Bitrate ist ohne verifizierte Abtastrate nicht bestimmbar, Teilrahmen bleiben ausdrücklich unvollständig. Serien werden nicht künstlich aneinandergefügt. Native automatische kontinuierliche Hardware-Aufzeichnung und tatsächlicher Bafang-Mitschnitt sind noch nicht verifiziert. Lange zusammenhängende Digital-CSV kann für die Offline-Analyse importiert werden; sie ist keine Zusicherung über den DS213-Hardwarepuffer.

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

### USB-Vorcheck ohne Gerätezugriff

`DS213-Live.cmd --usb-check` zählt ausschließlich vorhandene Windows-Schnittstellen des bekannten Laborprofils und öffnet kein USB-Gerät. NOT_PRESENT bedeutet, dass kein passender Interface-Eintrag vorhanden ist; INTERFACE_PRESENT_NOT_HANDSHAKEN bestätigt nur die Windows-Erkennung, nicht die Kommunikation oder eine Messung. MULTIPLE_INTERFACES bedeutet, dass keine eindeutige Auswahl möglich ist. Original-Firmware bleibt damit nicht als Live-Gerät nachgewiesen.


### Offline-Gesamtpruefung / complete offline check

Unter Windows: `DS213-Live.cmd --offline-test`. Zehn synthetische Testskripte und das Dashboard im Selbsttest laufen in getrennten PowerShell-Prozessen. Exit 0 nur bei allen erwarteten Erfolgsnachweisen. Kein echter USB-Zugriff; dies ersetzt keine Hardwareabnahme.

On Windows: `DS213-Live.cmd --offline-test` runs the ten synthetic suites and dashboard self-test. Exit 0 requires all expected success markers. It does not open a USB device or establish hardware acceptance.

### Bafang M500/M600: passives CAN-Telemetrieprofil (experimentell)

Im Signalstudio **CAN 2.0** wählen, danach das ausdrücklich optionale Kontrollkästchen **Bafang M500/M600** aktivieren und die Aufnahme neu auswerten. Im Fenster erscheinen die Anzahl zugeordneter Frames und die zuletzt beobachtete Geschwindigkeit/Spannung aus einem passenden Controller-Telegramm. Der vollständige JSON-Export enthält unter `Application.Rows` alle zugeordneten Werte zusammen mit Frameindex, Zeit/Sampleindex und unveränderten Hex-Daten. Der bisherige Frameexport bleibt vollständig; unbekannte oder nicht vollständig CRC-/ACK-geprüfte Frames werden nicht als Bafang-Daten interpretiert. Ohne Profil wird das bisherige Auswertungsformat beibehalten.

CLI-Beispiel für eine bereits vorhandene Digitalaufnahme mit **tatsächlich bestätigten acht Samples pro Bit**: `pwsh -NoProfile -File ./DS213-Decode.ps1 -Path aufnahme.csv -Protocol Can -Channel C -SamplesPerBit 8 -BafangCan`. Die acht Samples/Bit sind kein Bafang-Standardwert, sondern nur ein Beispiel für die von der konkreten Aufnahme abhängige Bitzeit.

Das Community-Profil deckt vier beobachtete 29-Bit-Broadcast-Telegramme ab: Controller-Geschwindigkeit, Strom und Spannung/Temperatur; Batterie/Kadenz und Sensor-Rohsignal; Controller-Zustandsbits; Drehmomentsensor-Rohwerte. Unklare Stromvorzeichen und fehlende Sensorwerte werden nicht erfunden, auffällige Temperaturinterpretationen gekennzeichnet. Die Anwendung nimmt keine Kalibrierung, keine Schaltersicherheit und keine Modellidentifikation vor; sie sendet nichts zum Bus und ändert weder Motorparameter noch Firmware. Nur an einem geeigneten passiven, elektrisch sicheren CAN-Empfängerausgang messen, nicht direkt an CAN-H/CAN-L oder Akkuleitungen mit Logikeingängen.

Quellen: die [ursprünglichen Community-Protokollnotizen](https://github.com/OpenSourceEBike/Bafang_M500_M600/blob/main/CANBUS/readme.md) und zugehörigen öffentlichen Adapter-Aufzeichnungen `Start.txt`, `Test11 (1).txt` und `Test9 (1).txt`. 1.537 ausgewählte Rx-Telemetriezeilen aus diesen drei Aufzeichnungen wurden mit einer unabhängigen Auswertung abgeglichen; die öffentlichen Adapterdaten belegen keine physische DS213-Aufnahme, CRC/ACK am Draht oder Herstellerfreigabe. Die [Herstellerinformationen zu BESST](https://www.bafang-e.com/en/oem-area/service/besst) beschreiben Diagnose, veröffentlichen aber keine verbindliche Frame-Spezifikation hierfür. Andere Bafang-Modelle und die UART-Anwendungsebene sind nicht durch dieses CAN-Profil abgedeckt. Die konkrete Modell-/Display-Kombination und echte Messung bleiben zu bestätigen.

Die CAN-Tabelle und JSON/CSV trennen den rohen 4-Bit-DLC (`Dlc`) von der tatsächlichen Nutzdatenlänge eines strukturell vollständigen Rahmens (`PayloadLength`). CAN FD bleibt ausdrücklich nicht unterstützt. Das experimentelle Bafang-Profil bleibt bei den dokumentierten DLC-Werten konservativ. Strukturgetreue klassische CAN-Rahmen mit bekannter Bafang-ID, DLC 9–15 und acht Nutzbytes erscheinen als separate, ausdrücklich unbestätigte Hypothesen unter `Application.CandidateRows`; rohe DLC und Nutzdatenlänge bleiben erhalten. Sie zählen nicht als interpretierte Telemetrie, werden nicht als zuletzt beobachteter Wert angezeigt und bleiben im vollständigen JSON für weitere Prüfung sichtbar. Andere IDs, widersprüchliche Längen, RTR, CRC-/ACK-Fehler und CAN FD bleiben ohne Anwendungsinterpretation. Grundlage: [Bosch M_CAN User Manual Rev. 3.3.1](https://www.bosch-semiconductors.com/media/ip_modules/pdf_2/m_can/mcan_users_manual_v331.pdf#page=62), [Microchip DS70005340B](https://www.microchip.com/content/dam/mchp/documents/OTH/ProductDocuments/ReferenceManuals/dsPIC33-PIC24-FRM-CAN-Flexible-Data-Rate-%28FD%29-Protocol-Module-DS70005340B.pdf#page=8).


### Legacy UART 8N1 Kompatibilitaet

Sowohl der alte Analyse-Dialog als auch CLI Uart8N1 nutzen dieselbe gepraefte UART-Wiederherstellung wie Signalstudio. Nach fehlerhaftem Stoppbit wird erst bei vollstaendig beobachteter Ruhephase neu synchronisiert; das alte Ausgabeformat Start, Status, Byte bleibt bestehen. Synthetische GUI-, CSV- und CLI-Tests auf beiden C/D-Spuren. Keine Geraetemessung.

### DS213-ECHO CSV direkt einlesen (offline)

Das Signalstudio erkennt jetzt das CSV-Speicherformat der lokalen
DS213-ECHO-Firmware (SaveCsv: 4096 Proben mit vier Spuren, CRLF und optionaler
Nullauffüllung auf 4096-Byte-Sektoren). Grundlage ist der mitgelieferte
Quellstand `Program/PUBLIC/File.c`, Funktion `SaveCsv`, der auf APP V1.27
basiert. Andere Firmwareversionen sind nicht automatisch kompatibel.
Direkt im Signalstudio die gespeicherte CSV auswählen; C/D mit bekanntem
Samples/Bit dekodieren. Die Rohcounts A/B und der ursprüngliche Firmwarekopf
bleiben beim Import erhalten; keine Kalibrierung, Abtastrate oder Zeitwerte
aus dem Zeitbasistext abgeleitet. A/B-Analog- und A-B-Differenzdecoder bleiben
für native Aufnahmen mit bestätigten Geräteeinstellungen reserviert.
Die Originaldatei bleibt unverändert. Beschädigte, abgeschnittene, überzählige
oder inkonsistente Fenster werden vollständig abgelehnt. Kein Live-USB,
keine physische Bafang-Aufnahme, keine Firmwareänderung.

### DS213-ECHO Signalbuffer (BUF) direkt einlesen (offline)

Dateien `SGNALxxx.BUF` aus dem vorhandenen Firmware-Quellstand
`SaveBuf` (File.c): exakt 16.896 Byte, 4096 Interleaved-Proben
A/B/C/D, 28 Byte rohe Einstellungen und 484 Byte Nullauffuellung.
Signalstudio und Decode-CLI lesen die C/D-Spuren direkt fuer UART und CAN.
A/B-Rohcounts, SHA-256 und Einstellungsbytes bleiben erhalten; Zeitbasis,
Spannung und Herkunft werden nicht aus dem unversionierten Format abgeleitet.
Dateien anderer Firmwareversionen koennen abweichen; ein bestandener
Strukturtest bestaetigt nicht die Geraeteherkunft. Keine Analogdekodierung
ohne nachgewiesene native Einstellungen, kein USB-Zugriff, kein Schreiben.

In der Offline-Analyse zeigt der Referenzvergleich bei einer Mischaufnahme zusätzlich die C/D-Logikwerte am Haupt- und am jeweils verschobenen Referenzindex mit `gleich` oder `abweichend`. Bei fehlender Überlappung bleibt die Differenz leer; ein einzelner gemeinsamer Punkt wird auch auf C/D markiert. Unpassende Formate oder Einstellungen erscheinen weiterhin getrennt. Es wird keine digitale Spur aus A/B abgeleitet und keine absolute Zeitkalibrierung behauptet.

### Rohsignal-Vorschau im Signalstudio

Nach dem Laden einer Aufnahme **Signal ansehen** anklicken. Die Vorschau zeigt alle vorhandenen A/B-Rohcounts und C/D-Logikspuren getrennt, auch bei ECHO-CSV und ECHO-BUF. Sie ist rein lesend; die ADC-Spuren werden weder als Spannung noch ohne native DC-Metadaten als UART/CAN-Logik ausgelegt. Bei grossen Aufnahmen werden Minima und Maxima jeder Spalte statt Mittelwerten angezeigt, damit auch einzelne Impulse sichtbar bleiben. Die genaue Position innerhalb einer verdichteten Spalte ist nicht rekonstruiert. Mit **Sample von / bis** (beide inklusive) kann bis zur Einzelprobe vergroessert werden; mit **Markiertes Ereignis** wird der Bereich des im Decoder markierten Rahmens angezeigt. **Ganzes Signal** setzt den Bereich zurueck. Kein Zeitmassstab ohne verifizierte Abtastrate, keine Aenderung der Originaldaten oder des Dekoders.
## Rohsignal als VCD (Value Change Dump)

Signalstudio kann die vollständige geladene Aufnahme mit allen tatsächlich vorhandenen Kanälen exportieren, unabhängig von Protokoll, Filter und Zoom. C/D bleiben beobachtete 0/1-Pegel; A/B werden als 8-Bit-Rohcounts exportiert, **nicht als Volt oder abgeleitete Logik**. Es werden nur Änderungen gespeichert, der letzte Samplezeitpunkt bleibt auch bei konstantem Ende erhalten. Die Zeitachse ist relativ ab Sample 0, auf 1 Pikosekunde gerundet. VCD setzt eine **ausdrücklich verifizierte Abtastrate in Hz** voraus; ohne sie bleiben die bisherigen Rohdaten/CSV-Sampleindizes nutzbar und VCD ist gesperrt. Keine Rate aus Dateiname, ECHO-Beschriftung, Baudrate oder Zeitstempel erraten. Die VCD-Schaltfläche prüft zusätzlich die gesamte Fensterdauer im 64-Bit-Pikosekundenbereich. Bei einer nicht darstellbaren Zeitachse bleibt der Export gesperrt; der Hinweis erklärt die Ursache.

Im Signalstudio: Aufnahme öffnen, verifizierte Abtastrate eingeben, **Rohsignal als VCD** anklicken. Datei in einem VCD-kompatiblen Waveform-Viewer öffnen. Alternativ lokal: `pwsh -File DS213-ExportVcd.ps1 -Path aufnahme.ds213rec -VcdPath aufnahme.vcd -SampleRateHz 8000` (8000 ist nur ein Eingabebeispiel, keine DS213-Konfiguration). Die Quelle wird nicht verändert. Existierende Zieldateien werden nicht überschrieben; Fertigstellung über eine temporäre Datei im Zielordner. Der Export enthält Herkunfts-SHA256 und die eingegebene Rate, keine echte Hardwarekalibrierung.

Eine vollständig übertragene und bereits validierte Messaufnahme bleibt erhalten,
wenn erst die anschließende USB-Statusabfrage fehlschlägt. Die Oberfläche
kennzeichnet die verlorene Verbindung unabhängig vom erfolgreichen Messblock.
Abgelaufene Aufträge werden nicht als erfolgreiche Aufnahme behandelt oder
automatisch wiederholt; unvollständige/leere Blöcke werden verworfen.

## Bafang-Auswertung: lückenlose Zuordnung

Der experimentelle passive CAN-Filter übernimmt nur korrekt typisierte, bestätigte Decoder-Frames. Boolesche Flags, DLC, tatsächliche Länge, Kennung, Sampleindex und vorhandene Zeitangabe werden ohne stilles Runden oder String-Umwandlung geprüft. `TotalFrameCount` entspricht `DecodedCount + CandidateCount + UnclassifiedFrameCount`; der bisherige `OtherFrameCount` enthält weiterhin Kandidaten und nicht zugeordnete Frames zusammen. Hoch-DLC bleibt ausdrücklich hypothetisch. Keine echte Hardwarekalibrierung, keine Sendefunktion, kein Hersteller-Nachweis.

## I2C-Adressauswertung

Der bisherige CLI-Name `I2c7` bleibt zur Kompatibilitaet erhalten. Die passive Auswertung unterscheidet 7-Bit-Adressen, 10-Bit-Praefixe, vollstaendige Adressen und wiederholte Lese-STARTs. `Byte` ist weiterhin das beobachtete Rohbyte; `AddressBits`, `Address` und `Direction` sind separate Informationen. Ein 10-Bit-Lese-Praefix ohne vorher beobachtete und quittierte Schreibadresse bleibt unbekannt. NACK, fehlende Adressbytes und unklare Flanken werden nicht als erfolgreiche Adressierung behandelt. Quelle: NXP UM10204 Rev. 7, Abschnitt 3.1.11, https://www.nxp.com/docs/en/user-guide/UM10204.pdf. Nur offline geprueft, keine echte Busmessung.

### CAN summary evidence

The observed ID groups and historical sample intervals include tentative headers (including CRC, missing-ACK and other errors). JSON separately reports fully valid observed frame extents and intervals with `ConfirmedFirstSample`, `ConfirmedLastSample`, `ConfirmedMinIntervalSamples` and `ConfirmedMaxIntervalSamples`. These fields are null without sufficient observations, and are not a proven transmitter period: missing or unconfirmed frames may exist between them. The original `MinIntervalSamples` and `MaxIntervalSamples` remain observed-header statistics for compatibility. Counts distinguish `Valid`, `Unconfirmed`, `NoAck`, `CrcError`, and `OtherUnconfirmed`. Every raw decoded event remains in the full report.

### UART: Rauschen am Ende der Aufnahme

Kurze Impulse werden auch am Fensterende verworfen, wenn die Mitte des moeglichen Startbits nachweislich wieder im Ruhepegel liegt. Ein spaeterer echter Start kann weiterhin als unvollstaendiges Zeichen erscheinen. Liegt die Startbitmitte ausserhalb der Aufnahme, bleiben die unvollstaendigen Beobachtungen als Partial markiert. Geprueft mit normalen/invertierten Pegeln, gebrochener Bitzeit sowie aktuellem und aelterem CLI-Decoder; keine Hardwaremessung.

### CLI: explizite Dekodieroptionen

Die CLI weist explizite Optionen ab, die das gewaehlte Protokoll oder den gewaehlten Kanal nicht auswertet. Beispielsweise unterstuetzt Uart8N1 nur Samples/Bit (feste 8N1-Konfiguration); fuer Invertierung, Baudrate oder Abtastrate Uart verwenden. CAN verwendet keine UART-Paritaet oder UART-Segmentluecke, und C/D verwenden keine ADC-Schwellen. Ungueltige Optionskombinationen erzeugen weder JSON-Auswertung noch CSV-Datei. PowerShell-Standardoptionen bleiben erlaubt.

### I2C-Aufnahmeende

Bei abgeschnittenen Aufnahmen mit mindestens einem vollstaendig beobachteten Bit eines noch nicht quittierten Bytes wird `Partial` mit dem ersten Bitindex und danach `Open` ausgegeben; unbekannte Byte-/ACK-Werte bleiben leer. Ein fehlendes zweites 10-Bit-Adressbyte bleibt separat `Address10Incomplete`. Keine Rekonstruktion unvollstaendiger Daten.

### Optionale Bitzeit-Analyse (nicht-destruktiv)

Nur wenn die isolierte Einzelsample-Analyse keine Kandidaten liefert, kann eine separate Flankencluster-Hypothese erscheinen. Kurze Gruppen direkt benachbarter Flanken (2 bis 5 Flanken) werden paarweise aufgehoben; bei ungerader Zahl bleibt die mittlere Flanke. Laengere Wechselketten bleiben unveraendert. Mindestens acht Intervalle und hoechstens 65% zusammengefasste Flanken sind Voraussetzung; die separate Suche beginnt bei 8 Samples/Bit und unterliegt unveraendert den Qualitaetsregeln. Bestehende Kandidaten werden nie ersetzt. Auch dieses Ergebnis ist nur eine Hypothese, ohne automatische Uebernahme oder Protokollnachweis.

Die bisherige Schätzung und Decodierung bleiben unverändert. Im Signalstudio kann vor „Bitzeit schätzen“ die optionale Hypothese gewählt werden. Sie zeigt getrennt die Rohgitter-Qualität und Kandidaten auf einer Analysekopie, in der nur isolierte Einzelsample-Pulse ausgelassen werden. Alternierende Einzelbit-Folgen bleiben erhalten. Die Ausgabe ist keine Protokollerkennung und übernimmt niemals eine Bitzeit automatisch. Rohaufnahmen, VCD und sämtliche Frame-Ergebnisse bleiben unverändert.

CLI für UART oder CAN: `DS213-Decode.ps1 ... -TimingAdvisory`. Nur bei diesem expliziten Schalter ergänzt der bestehende Bericht eine separate Eigenschaft `TimingAdvisory` je ausgewählter Spur, ohne die bisherigen Felder oder `Format=ds213.protocol-report.v1` zu ändern. Sie enthält exakte Zehntelsample-Kandidaten, beobachtete und passende Intervalle, Anzahl Einbit-Intervalle, ordinalen Restfehler und eine getrennte Qualitätsbewertung. `periodic_only` ist keine UART-/CAN-Bestätigung; `ambiguous`, `weak_or_mixed` und `insufficient_or_noise` sind keine Empfehlung. Auch `timing_hypothesis_supported` bleibt eine vorläufige Bitzeit-Hypothese. Grenzen: maximal 512 repräsentative Flankenabstände, 4 bzw. 8 bis 512 Samples/Bit, explizite Qualitäts-/Sicherheitskennzeichen und keine Live-Hardwareannahmen. Die Kalibrierung ist synthetisch; reale Geräteaufnahme und tatsächliche UART/CAN-Rahmenprüfung bleiben separat erforderlich.

### Optionaler Sinus-Hinweis A/B (Messlabor)

Im Analysefenster einer gespeicherten Aufnahme: Sinus-Hinweis A/B. Er betrachtet nur den ganzen gespeicherten ADC-Messblock (16 bis 512 Codes je Kanal), nicht den Zoom oder die Referenz. Unter 96 Samples, bei konstantem Trainingsabschnitt, geringe Amplitude, haeufige Randcodes oder nicht gestuetzte Einzelton-Vorhersage bleibt die Periodenschaetzung leer. Nur bei gestuetzter Hypothese erscheinen Zyklen/Block und Samples/Zyklus. Erste 65 Prozent angepasst, letzte 35 Prozent unveraendert vorhergesagt. Der groesste lokale Modellrest ueber vier aufeinanderfolgende Samples wird zusaetzlich angezeigt; ueber 50 Prozent bleibt die Sinus-Hypothese ungestuetzt und die Periodenschaetzung leer. Andere Signalformen sind nicht automatisch fehlerhaft; Randcodes 0/255 beweisen keine physische Begrenzung. Keine Hz-, Spannungs-, Protokoll- oder Hardwareaussage. Bestehende Periodenhinweise, Rohdaten, CSV und Decoder bleiben unveraendert. Testgrundlage: synthetische GPU/CPU-Referenz V2, keine Messkalibrierung.

Relative Datei- und Exportpfade werden in der aktuellen PowerShell-Dateisystemposition aufgeloest, auch bei `Set-Location` und FileSystem-PSDrives. Andere Provider werden abgewiesen. Die Demo-Aufnahme zeigt den tatsaechlich geschriebenen absoluten Zielpfad; vorhandene Dateien bleiben geschuetzt.
