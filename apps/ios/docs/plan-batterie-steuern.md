# Plan: Batterie steuern in der App (Web `EnergyBatteryWindow`, core `batteryDetails.ts`, `batteryControl.ts`)

Stand 22.12.2026. Vorlage im Web: `apps/dashboard/src/components/energy/fork/EnergyBatteryWindow.tsx`,
`EnergyBatteryControl.tsx`, `EnergyBatteryTimesPage.tsx`, `apps/dashboard/src/ha/battery.ts`; Regeln in
`packages/core/src/batteryDetails.ts` (E5) und `batteryControl.ts` (E5b).

## Live geprüft (nur lesend)

Am Gerät der Batterie gibt es `select.…_work_mode`, `number.…_charge_limit`, `number.…_discharge_limit`,
`number.…_power_setpoint` und `number.…_battery_power`. Es gibt keinen Zeitplan mit dem Tag `hapulse-batterie`, nur
den Pool-Zeitplan. Welches `number` die Endung `_signed_power_setpoint` hat, ist **ungeprüft** (Registry nicht gelesen).
Die Steuerung (Sollwert) ist live also wahrscheinlich vorhanden. Darum übernimmt schon Teil 1 die Speicherlogik
vollständig, auch wenn er die Steuerung selbst noch nicht anzeigt.

## Teil 1 (ein PR): Betriebsart, Ladegrenze, Reserve

Kit (rein, Prüffälle aus dem Web über `tools/export`):
- `findBatteryDetails` mit Entitäten (heute rechnet `EnergyBattery` nur Werte): `BatteryDetailIds` mit `setpoint`.
- `batteryControls`, `batteryRange`, `batterySlider`, `batteryWrites`.
- E5b-Logik ganz: `batterySetpointControl`, Plan lesen (`parseBatteryPlan`, `batteryPlanState`, `batteryPlanRivals`),
  `batterySteer`, `batteryControlNow`, `batterySaveCalls`, `batterySaved`, `batteryRecheck`, `batteryPlanTimeslots`.
- Prüffälle: zufällige Entitäten (Modus, Grenzen mit min/max/step, Sollwert, Zeitpläne mit/ohne Tag, fremde Slots)
  und Entwürfe → erwartete Aufrufe aus dem Web.

App (Batterie-Fenster):
- Betriebsart als Liste mit Haken. Ein Wechsel fragt nach (`energy.battery.modeConfirm*`), der Hinweis
  `modeChangeNote`, „Plan läuft noch“ mit „Plan ausschalten“ und `rivalsAuto` wie im Web.
- Ladegrenze und Reserve als Schieber mit den Stufen von `batterySlider`. „Nutzbar“ rechnet mit dem Entwurf.
- ✓ speichert: Aufrufe nacheinander, bei einem Fehler Rücknahme (`undo`), „teilweise gespeichert“ oder
  „nicht gespeichert“ mit „Erneut“, nach 2 s ein zweiter Blick (`batteryRecheck`).
- Nicht wegwischen, solange etwas geändert ist (`swipeToClose`).
- Demo: `DemoHA` nimmt `select.select_option` und `number.set_value` für die Batterie an.
- Vor dem PR: unabhängige Prüfung (nur lesend) der Aufrufe.

## Teil 2 (ein PR): Steuerung mit Sollwert und Zeitplan

- Abschnitt „Steuerung“ (`EnergyBatteryControl.tsx`): Ruhen, Laden, Entladen mit Leistung (`batteryPowerStops`) oder
  Zeitplan. Die Zeiten-Seite (`EnergyBatteryTimesPage.tsx`) nutzt `TimePeriods` aus dem Heizplan.
- „Erneut senden“, „Plan aus“, Hinweis bei Abweichung (`batteryPlanMismatch`, mit Wartezeit wie `useLastingSince`).
- `scheduler.add` wartet auf den neuen Plan (`waitForPlan`).
- Demo mit Sollwert und Zeitplan. Danach wieder eine unabhängige Prüfung.

## Offen

- Live-Registry der Sollwert-Entität (welche Endung).
- Wie die App Fehler von Home Assistant zeigt (die Meldung `callService` im Web).
