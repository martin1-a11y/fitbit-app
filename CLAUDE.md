# Hinweise für Claude

## Änderungen veröffentlichen
Der Nutzer erlaubt ausdrücklich und dauerhaft: Jede fertige Code-Änderung **ohne Rückfrage** per
Pull Request nach `main` bringen und den PR sofort mergen (Squash). Erst auf `main` baut GitHub Actions
die App (`.github/workflows/bauen.yml`) und trägt sie in `altstore.json` ein – dann erscheint in
AltStore das Update.

Ablauf: auf dem Arbeits-Branch committen → pushen → PR nach `main` → mergen → kurz sagen, dass das
Update in ca. 5 Minuten in AltStore unter „My Apps“ erscheint.

## Sprache
Antworten, Commit-Nachrichten und Code-Kommentare auf Deutsch.

## Regeln
- Vor jedem Hochladen prüfen: keine Mailadresse des Nutzers in Dateien oder Commits (`git log --format='%ae %ce'`), keine echten Gesundheitswerte aus
  seinen Screenshots, auch nicht in Testdateien und Bildern. Gelöschtes bleibt bei GitHub über Direktlinks abrufbar.
- Build-Nummer = Laufnummer + 100, weil dieses Repo im Dezember 2026 ohne alten Verlauf neu angelegt wurde.
- Das Repo ist **öffentlich** (AltStore braucht das): keine Schlüssel, keine persönlichen Daten.
- Kein Mac/Xcode vorhanden: Swift übersetzt nur GitHub Actions (PR = Probebau). Fehler aus den Actions-Logs lesen und nachbessern.
- `altstore.json` bleibt im Hauptordner (feste Adresse in AltStore) und wird nur vom Bauauftrag geschrieben.
- Dateien mit Versionsnummer: in Zeile 1 und am Dateiende hochzählen.
- Pebble bleibt auf dem festen Stand `ac1b90f`; `bau/einbauen.sh` ändert dort Dateien per perl. Bei einem neueren Stand alle Stellen prüfen.
- Kennungen nicht ändern, sonst sind die Daten auf dem iPhone weg: App `de.fitbittimer.app`, App Group `group.de.fitbittimer.app`,
  UserDefaults `fitbitTimer.*` und `gymHabits.*`.

## Aufbau
- `app/FitbitTimer.swift`: Siri-Aktionen. Einmaliger Wecker auf dem Armband (jetzt + N min), weil iOS wartende Kurzbefehle bei
  gesperrtem iPhone abbricht. Nur selbst angelegte Wecker anfassen. Abgelaufene werden beim nächsten Start
  wiederverwendet, sonst von `aufraeumen` gelöscht. `WeckerLoescher` löscht mehrere in einer Verbindung (Umbau an Pebbles `BandConnection` in `einbauen.sh`). Kein eigenes `AppShortcutsProvider` (Pebble hat eins).
- `app/GoogleHealth.swift`: holt Schlaf, Puls, Ruhepuls, HRV und Schritte direkt von der Google Health API (Hauptweg, Quelle `google`).
  Client-ID gibt der Nutzer in der App ein, sie steht nie im Repo. Holt auch im Hintergrund, wenn iOS die App weckt (`imHintergrund`), ohne das Armband zu verbinden.
- `app/LivePuls.swift`: Live-Puls in der Puls-Kachel und auf ihrer Seite, nicht unter „Trends“ (Wunsch des Nutzers). Braucht „Herzfrequenz teilen“ in Google Health.
- `app/Gewicht.swift`: Gewicht zum Selbsteintragen (`fitbitTimer.gewicht`, je Tag ein Wert in kg), Kachel in `Startseite.swift`. Der Akku steht zusätzlich oben rechts auf „Heute“.
- `app/Training.swift`: Trainings von Google (`exercise`) werden Einheiten (Pebbles `WorkoutEntry`, Quelle „Google Health“), getrennt von Gym und Habits (Wunsch des
  Nutzers). Rohdaten in `Verlaufsdaten.trainings`; der Vergleich damit bewahrt, was der Nutzer ändert oder löscht. Gehen nur auf Wunsch. Dazu die Seite je
  Training (`TrainingSeite`) mit Puls alle 10 Sekunden (Skala und Linien wie in Google Health) und Zonen, auch für selbst gestartete Einheiten. Bei denen gelten die eigenen Zeiten, Kalorien und Strecke kommen von Google (`ergaenzung`).
- Schlafdauer und Schlafmitte je Tag (`FitnessMath.sleepWindows`, in `einbauen.sh` ersetzt): ganze Schlafblöcke zählen zu dem Tag, an dem sie enden. Pebble schnitt um 12 Uhr ab,
  der Rest danach stand dann als Nacht von morgen auf „Heute“.
- `app/KurzbefehlHealth.swift` (Ersatzweg): nimmt Werte aus Apple Health vom Kurzbefehl „Health zu Pebble“ entgegen.
- `app/Tagesverlauf.swift`: Schlafphasen und Pulskurve je Tag (eigene Datei `tagesverlauf.json`, 90 Tage), Akkustand (optional, neue Felder dort
  immer optional, sonst wird die alte Datei verworfen) und die Tagesansichten unter Trends. Das Armband liefert je Abruf nur einen Pulswert, die Kurve kommt von Google oder per Kurzbefehl
  (mit Google kommt er deshalb nicht in die Kurve, er sähe wie ein Ausschlag aus)
  (dort nie gruppieren, iOS addiert die Werte; höchstens 1700 Messungen je Lauf, sonst bricht die Kurzbefehle-App ab). „Unruhe“ aus Google Health gibt es in Apple Health nicht.
- `app/Startseite.swift`: „Heute“ aus Kacheln (flach/klein/breit; flach = halb so hoch wie klein, zwei übereinander, nicht hochkant: Wunsch des Nutzers), die der Nutzer selbst verschiebt, hinzufügt und entfernt; ersetzt Pebbles
  `TodayScreen`. Gespeichert in `fitbitTimer.startseite`, die Namen in `enum Kachel` deshalb nicht umbenennen. Jede Kachel öffnet eine eigene Seite,
  nicht den Reiter „Trends“. „Anpassen“ bleibt klein und ganz unten (Wunsch des Nutzers).
- `app/GymHabits.swift`: Tab „Gym“ und Chip „Habits“. Haken im Gym verfallen nach 4 Stunden.
  Übungslisten für „Liste einfügen“ so liefern: eine Übung je Zeile, `Übung | Gewicht`.
- `app/Sprache.swift`, `bau/deutsch.txt`, `bau/deutsch.py`: Pebbles Texte auf Deutsch, umschaltbar. Neue Texte als `T("englisch", "deutsch")`.
  Texte, die Pebble vergleicht oder speichert (`band.status`, Aktivitäten, „High/Low“), bleiben im Code englisch und laufen bei der Anzeige über `Sprache.wort`.
- `app/TrendsDiagramm.swift`: ersetzt Pebbles Diagramme unter Trends, wird wie `TrendsKopf.swift` nicht als eigene Datei gebaut.
- `app/TrendsKopf.swift`: ersetzt in Pebbles `TrendsScreen.swift` alles vor `MetricTrendView`, wird nicht als eigene Datei gebaut.
- `app/WidgetDaten.swift` steckt in App und Widget, `app/WidgetAbgleich.swift` nur in der App.

## Was am Fitbit Air geht und was nicht (Recherche November 2026)
- **Schlaf, Ruhepuls, HRV** liest Pebble nicht vom Armband, sondern aus Apple Health. Mit HealthKit geht das nicht: AltStore lässt mit kostenloser
  Apple-ID die HealthKit-Berechtigung weg. Früher Umweg per Kurzbefehl, seit der Google-Anbindung nur noch Ersatz → `app/KurzbefehlHealth.swift` (Aktion „Health-Daten übernehmen“,
  Anleitung im README). War im November auf Wunsch entfernt, seit Dezember 2026 auf Wunsch wieder drin. Installieren über einen Mac will der Nutzer nicht.
- **Schlafqualität** (Trends → Schlaf, `Schlafnacht`): „Vollständiges Aufwachen“ und „Unterbrechungen“ sind nach Googles Definition berechnet
  (wach über 5 Minuten). Googles „Fester Schlaf“ sind Phasen mit niedrigem, gleichmäßigem Puls, der Wert kommt nicht über die Schnittstelle. Geschätzt
  als fester Anteil (59 %) von Tief + REM, abgeglichen an nur zwei Nächten. Schickt der Nutzer weitere Google-Screenshots, den Anteil nachstellen
  (Werte selbst nicht ins Repo). Zielbereiche von „Fester Schlaf“ und „Unruhe“ wachsen mit der Schlafdauer.
- Kleine Änderungen (Texte, Abstände, Reihenfolge) nur probebauen und hochladen, Bedientests im Simulator nur bei neuen Funktionen und Umbauten.
- Namen der Schlafphasen links im Diagramm nur in der großen Kachel auf „Heute“, nicht auf den Seiten (Wunsch des Nutzers).
- **Direkt von Google Health** über die [Google Health API](https://developers.google.com/health) (seit Dezember 2026, läuft beim Nutzer):
  eigenes Google-Cloud-Projekt des Nutzers, bis 100 Nutzer ohne Prüfung. Im Status „Testing“ verfällt die Anmeldung nach 7 Tagen, veröffentlicht nicht.
  Liefert Schlafphasen samt `shortAwakenings`, Puls, Ruhepuls, HRV (RMSSD, nicht SDNN) und Schritte, aber weder „fester Schlaf“ noch Score.
  OAuth-Client vom Typ „iOS“ (PKCE, kein Geheimnis). Schlaf: höchstens 25 je Seite und nur nach `end_time` filterbar. Puls: `rollUp` mit 300 s, höchstens 14 Tage je Anfrage.
- **Nur eine sichere Verbindung gleichzeitig:** immer kurz verbinden und trennen, sonst synchronisiert Google Health nicht.
- **Höchstens 8 Wecker** auf dem Armband, die normalen zählen mit.
- **Vibrieren** geht nur per Wecker (festes Muster) oder durch Umstellen der Stärke (`POST /settings`, 2 = schwach, 3 = stark: je ein
  Impuls, Abstand ab ca. 1 s). Eigene Muster gehen nicht: kein bekannter Befehl (auch `hapticPattern` nicht), Firmware nicht auslesbar.
- Für dieses Buzzen reicht laut [ThoreKoritzius/fitbit-air](https://github.com/ThoreKoritzius/fitbit-air) die Bootstrap-Verbindung
  **ohne Geräte-Schlüssel**. Ob das auch für Wecker gilt, ist ungeprüft.
- **Mitteilungen anderer Apps** (WhatsApp usw.) gehen nicht: iOS gibt sie keiner App. Kurzbefehl-Automationen gibt es nur für
  Nachrichten, E-Mail und Ähnliches → dann Aktion „Buzz Band“.
- **Doppeltippen** wird nicht ans iPhone gemeldet, die **LED** ist nicht steuerbar.
- Protokoll und Befehle: `docs/PROTOCOL.md` und `docs/RESEARCH.md` im Pebble-Repo.
