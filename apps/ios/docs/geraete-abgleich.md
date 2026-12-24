# Seite „Geräte“: Web gegen App (22.12.2026)

**Seit F115 (24.12.2026) folgt das Web der App.** Was unten als Unterschied steht, war der Stand davor; was heute noch
anders ist, steht in `docs/GLEICHSTAND.md` → „Geräte“.

Vorlage: `apps/dashboard/src/pages/Devices.tsx`, `components/devices/*`, Regeln `packages/core/src/devices.ts` und
`systemMonitor.ts`, Web-Stand F98. Aufbau und Bedienung nach Apple Home (Einstellungen eines Geräts) und Apple Dateien
(Ansicht im Menü), Aussehen aus HAPulse.

| Web | App |
|---|---|
| Tafel: Zustand des Hauses, Integrationen, Geräte, Entitäten, Räume | gleich |
| Suche in Name, Raum, Hersteller, Modell, Integration, Entitäten | gleich, Suchfeld von iOS |
| Filter Raum und Integration, Liste oder Raster | gleich, zusammen in einem Menü oben rechts |
| Gerätekarte: Symbol, Name, Raum, Anzahl | Zeile oder Kachel; der Raum steht einmal als Überschrift |
| Gerätefenster: Raum, Integration, Hersteller, Modell, vier Gruppen mit Anzahl | gleich |
| Bedienung je Zeile (Schalter, Schloss, Thermostat, Zahl, Auswahl, Rollladen, Garage, Medien, Sauger, Taste, Szene, Skript) | gleich |
| Entriegeln und Garage öffnen fragen nach | gleich, danach Face ID wie überall in der App |
| Favorit, Entität ausblenden, alle ausblenden (nur Admins) | gleich, im Gerätefenster über „⋯“ → „Bearbeiten“ |
| Bearbeiten-Modus der Seite zeigt ausgeblendete Geräte blass | gleich, im Menü oben rechts als „Ausgeblendete zeigen“; der Eintrag steht dort nur, wenn es welche gibt |
| Laden, leeres Haus, keine Treffer | gleich, dazu „Filter zurücksetzen“ |

Was bewusst anders ist:

- **Je Raum eine Liste** statt einer Karte je Gerät; auf dem iPad in Spalten.
- **Geräte ohne Raum auf einer Unterseite**: oft sind das die meisten (Netzwerk, Erweiterungen). Suche und Filter
  finden sie von der Hauptseite aus.
- **Integration unter dem Namen**: gleichnamige Geräte lassen sich sonst nicht unterscheiden.
- **„Nicht verfügbar“** statt der Anzahl, wenn nichts vom Gerät antwortet. Im Fenster zeigt eine Entität, die nicht
  antwortet, dieses Wort statt einer Bedienung, die nichts bewirken kann.
- **Symbol nach dem Hauptteil** des Geräts (Web: häufigster Typ), **Farbe nach Zustand und Art** wie sonst in der App
  (Web: jedes aktive Gerät gelb).
- **Name ohne den Gerätenamen davor**, der steht schon im Kopf.
- **Tipp auf den Namen** öffnet das Detail mit Verlauf (im Web nicht).
- **Schloss als Knopf** „Entriegeln“/„Verriegeln“ wie im Fenster der Schlösser (Web: Schalter).
- **Schnelles Tippen auf − und +** zählt weiter, bevor Home Assistant antwortet (Web: rechnet vom alten Wert).
- **Listen oder Kacheln** merkt sich das Gerät, wie im Web der Browser.
- **Beim Bearbeiten nur Stern und Auge** in der Zeile, die Bedienung ist so lange weg (Web: beides nebeneinander).
- **Ausblenden ändert bei gemeinsamen Einstellungen nur die eine Entität** in der Liste, die Home Assistant gerade hat. Was ein anderer Admin
  inzwischen ausgeblendet hat, bleibt so (das Web schreibt seine ganze Liste).
- **Ein ganz ausgeblendetes Gerät** öffnet gleich im Bearbeiten-Modus, sonst wäre das Fenster leer; „Fertig“ schließt es.
