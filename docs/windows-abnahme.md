# Abnahme auf einem frischen Windows-PC

Dieses Paket ist die Windows-Oberfläche, keine Firmware und kein Treiberpaket. Ein DS213 mit unveränderter Hersteller-Firmware kann damit nur die Demo auf dem PC nutzen. Für echte USB-Messwerte muss am DS213 bereits ein passendes Live-Laborprofil aktiv und als WinUSB-Gerät nutzbar sein. Für den Test keine Treibersignaturen abschalten und keine unbekannte Firmware aufspielen.

1. Das ZIP in einen normalen Benutzerordner entpacken (nicht direkt im ZIP starten). PowerShell 7.6 oder neuer (x64) und Windows-Desktop/WPF sind Voraussetzungen. In einer noch nicht vorbereiteten Installation die Beschaffung der Laufzeit und des passenden WinUSB-Geräts als eigenen Prüfschritt protokollieren.
2. Demo starten; Kurven müssen als Demo erkennbar sein. Ohne Gerät darf die Liveansicht keine Messwerte vortäuschen.
3. Das vorgesehene DS213 direkt über USB-Datenkabel anschließen. Als normaler Benutzer die Liveansicht starten. Echtstatus, Kurven und Messblock prüfen. In der Variante mit lokaler Schnittstelle zusätzlich den UART-Dialog prüfen.
4. Eine Aufnahme außerhalb des Programmordners speichern, App schließen, Datei erneut öffnen. Die gespeicherten Samples müssen unverändert erscheinen. Mindestens drei Wiederverbindungen prüfen, darunter App-Neustart und Ab- und Wiederanstecken. Im UART-Dialog bekannte passend/zu große Werte kontrollieren; bei Abbruch und ohne Treffer darf keine Datei entstehen.
5. Windows-Version, PowerShell-Version, USB-Profil, benötigte Treiber-/Admin-Schritte und Ergebnis festhalten. Eine Demo-Abnahme ersetzt keinen WinUSB-Test mit echter Hardware.

Freigabestand: I²C/SPI nur experimentelle Offline-Analyse; kein lückenloser Mitschnitt und keine kalibrierte Spannungs- oder Zeitmessung aus den Rohwerten.