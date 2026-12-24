# Fitbit-App

Die App **Pebble** ([github.com/medpar/pebble](https://github.com/medpar/pebble), MIT) fürs Fitbit Air, erweitert um:
Fitbit-Timer per Siri, Tab „Gym“, Habit-Tracker, Home-Bildschirm-Widgets und Hell/Dunkel-Einstellung.
GitHub baut die App, installiert wird sie mit **AltStore**.

## Installieren und aktualisieren
In AltStore: **Sources → + →** diese Adresse einfügen:

```
https://raw.githubusercontent.com/martin1-a11y/fitbit-app/main/altstore.json
```

Danach steht die App unter **Browse**; neue Versionen erscheinen unter **My Apps** als **Update**.
Gym- und Habit-Daten sowie die Armband-Schlüssel bleiben bei Updates erhalten. Wer die App löscht oder die Apple-ID wechselt, verliert sie.

**Alle 7 Tage neu signieren** macht AltStore selbst, wenn AltServer am Windows-PC läuft und PC + iPhone im selben WLAN sind
(iTunes: „Mit diesem iPhone über WLAN synchronisieren“). Notfalls AltStore → My Apps → **Refresh All**.

Fehler **„AltServer could not find this device“ (2003)**:
- iPhone: Einstellungen → WLAN → (i) beim Heim-WLAN → **Private WLAN-Adresse: Aus** (das war die Ursache).
- Windows-Firewall (`wf.msc` → Eingehende Regeln): „Dienst Bonjour“ und AltServer brauchen das Profil **Privat**.
- Test: Taucht das iPhone ohne Kabel in iTunes auf, klappt auch AltStore.

## Fitbit-Timer mit Siri
Kurzbefehle → + → „Fitbit-Timer starten“ → Minuten: **Jedes Mal fragen** → Name **Fitbit Timer**.
Dann: „Hey Siri, Fitbit Timer“ → „20“. Das Armband zählt selbst, das iPhone darf weg oder aus sein.
Beenden: **doppelt aufs Armband tippen**, sonst meldet es sich nach 9 Minuten noch einmal.

## Schlaf, Puls, Ruhepuls, HRV und Schritte direkt von Google Health
Pebble liest vom Armband nur Schritte, Puls und Akku. Alles andere holt die App selbst über die Google Health API, bei jedem Öffnen und
beim Runterziehen auf „Heute“. Dafür braucht es einmal ein eigenes, kostenloses Google-Cloud-Projekt. **Armband → Google Health** zeigt die
Schritte mit Links:
1. [Projekt anlegen](https://console.cloud.google.com/projectcreate), Name egal.
2. [Google Health API](https://console.cloud.google.com/apis/library/health.googleapis.com) **aktivieren**.
3. [Zustimmungsbildschirm](https://console.cloud.google.com/auth/overview) einrichten: Zielgruppe **Extern**.
4. [Zielgruppe](https://console.cloud.google.com/auth/audience) → **App veröffentlichen**. Sonst läuft die Anmeldung alle 7 Tage ab.
   Knopf grau? Unter [Branding](https://console.cloud.google.com/auth/branding) Startseite (dieses Repo), Datenschutz (`DATENSCHUTZ.md`) und
   die autorisierte Domain `github.com` eintragen.
5. [Client erstellen](https://console.cloud.google.com/auth/clients): Typ **iOS**, Bundle-ID `de.fitbittimer.app`. Client-ID in der App einfügen.
6. **Mit Google anmelden**, mit dem Konto aus der Google-Health-App. Die Warnung „nicht überprüft“ meint das eigene Projekt:
   **Erweitert** → weiter, dann **alle Häkchen** setzen.

Der erste Abruf holt 90 Tage, danach nur die letzten Tage. Neue Werte vom Armband hat Google erst, wenn die Google-Health-App abgeglichen hat.
Die Client-ID gehört nicht in dieses öffentliche Repo. Die Anmeldung liegt im Schlüsselbund des iPhones.

## Ersatzweg: Apple Health (Kurzbefehl „Health zu Pebble“)
Nur nötig ohne Google-Anbindung. Apple Health darf die App mit AltStore nicht selbst lesen. Die Kurzbefehle-App darf es und gibt die Werte weiter. Namen der Aktionen können je nach iOS leicht abweichen.

**Kurzbefehl anlegen** (Kurzbefehle → +, Name „Health zu Pebble“). Mit dem Schlaf anfangen:
1. **Health-Messungen suchen**: Typ **Schlaf**, Startdatum **in den letzten 30 Tagen**, Limit aus.
2. **Mit jedem wiederholen** über die Health-Messungen. Darin eine Aktion **Text**: `Startdatum;Enddatum;Wert;Quelle`.
   Jeder Teil ist die Variable „Wiederholungsobjekt“: antippen und die Eigenschaft wählen, dazwischen ein `;`.
   Bei beiden Daten als Datumsformat **ISO 8601** wählen und **Zeit einschließen**.
3. Nach dem Ende der Wiederholung: **Text kombinieren** (Wiederholungsergebnisse, Trenner „Neue Zeilen“).
4. Ganz am Ende: **Health-Daten übernehmen** (Pebble), den kombinierten Text bei „Schlaf“ einsetzen.

Klappt das, die Schritte 1–3 für **Ruheherzfrequenz** und **Herzfrequenzvariabilität** wiederholen (vor Schritt 4). Text dort: `Startdatum;Wert;Quelle`.

**Pulskurve** (für Trends → Puls): zwei eigene Kurzbefehle, **ohne Wiederholung**. Einer für heute:
1. Aktion **Zahl**: `1700`. Ohne Begrenzung bricht die Kurzbefehle-App ab (ein ganzer Tag, rund 2.800 Messungen, war schon zu viel).
2. **Health-Messungen suchen**: Typ **Herzfrequenz**, Startdatum **ist heute**, **Gruppieren nach: Ohne** (sonst zählt iOS die Werte zusammen),
   Sortieren nach **Startdatum**, **Neueste zuerst**, **Beschränken** an. Dort lange auf **+** drücken und die Variable **Zahl** wählen.
3. Eine Aktion **Text** mit drei Zeilen: `Health-Messungen` (Eigenschaft **Startdatum**, ISO 8601 mit Zeit), dann `---`, dann `Health-Messungen`
   (Eigenschaft **Wert**). Der Kurzbefehl setzt dort alle Messungen untereinander ein.
4. **Health-Daten übernehmen**: diesen Text ins Feld **Puls** einsetzen.

Den zweiten für **gestern** durch Duplizieren anlegen, er füllt den Abend nach: ganz oben **Datum anpassen** (1 Tag vom aktuellen Datum subtrahieren),
Startdatum **ist am** → lange drücken → **Angepasstes Datum**. Beide in die Automation unten aufnehmen.
Einen älteren Tag ganz holen: Startdatum **ist am** mit diesem Tag, einmal mit **Neueste zuerst** und einmal mit **Älteste zuerst** starten.

Die **Schlafphasen** stecken schon im Schlaf-Text oben (`Wert`), dafür ist nichts zu ändern.

Schritte braucht es nicht, die liest Pebble vom Armband. Wer frühere Tage will: genauso, Typ **Schritte**, dazu **Gruppieren nach: Tag**.
Die Antwort nennt, wie viele Tage übernommen wurden, und zeigt eine Beispielzeile, falls etwas nicht lesbar war.

**Automatisch:** nach dem ersten Lauf „30 Tage“ auf **7 Tage** stellen (schneller, ältere Tage bleiben gespeichert). Dann Automation → + → **App** →
Pebble, **Wird geöffnet**, **Sofort ausführen**, diesen Kurzbefehl. Nicht nach Uhrzeit: bei gesperrtem iPhone sind die Health-Daten gesperrt.

## „Heute“ selbst zusammenstellen
Ganz nach unten scrollen → **Anpassen**. Kurz halten und ziehen verschiebt eine Kachel, die Ecke unten rechts macht sie flach, klein oder breit
(ziehen oder antippen), **Minus** entfernt sie, **Hinzufügen** zeigt alles, was noch nicht auf der Seite ist. Zum Schluss **Fertig**.
Habits lassen sich in jeder Größe direkt abhaken (bis 8, darüber auf der Seite dahinter). Die Kachel **Fitbit-Timer** startet den Timer ohne Siri, die Zeit wählst du direkt darin. Abgelaufene Timer-Wecker löscht die App selbst.

Antippen öffnet zu jeder Kachel eine eigene Seite. **Puls** zeigt den Live-Wert,
solange die Seite offen ist, wenn in Google Health beim Armband **Herzfrequenz teilen** an ist. **Gewicht** trägst du mit dem Plus auf der
Kachel ein. Der Akku steht auch oben rechts, Antippen zeigt den Verlauf. Die Akkukurve wächst erst mit jedem Lesen des Armbands, frühere Werte gibt es nicht.

## Trends und Sprache
- **Trends:** Woche (Montag bis Sonntag), 4 oder 12 Wochen, blättern mit den Pfeilen oder durch Wischen über das Diagramm. Finger kurz halten und
  dann ziehen zeigt jeden Tag, Antippen hält ihn fest. Zum nächsten Trend wischt man neben dem Diagramm.
- **Tag:** Trends → Schlaf → **Tag** zeigt die Schlafphasen der Nacht, Trends → **Puls** die Kurve über den Tag. Antippen oder halten und ziehen
  zeigt den einzelnen Abschnitt bzw. Wert. Gespeichert werden 90 Tage.
- **Trainings:** Was Google Health erkennt oder was du dort einträgst, steht in der Pulskurve und unter **Training → Einheiten**. Antippen zeigt
  Dauer, Kalorien, Puls je Minute und die Zeit je Zone. Zeiten kannst du anpassen, das bleibt auch nach dem nächsten Abruf so. Bei selbst
  gestarteten Einheiten gelten deine Zeiten, Kalorien und Strecke kommen von Google dazu, darunter
  steht, von wann bis wann Google gemessen hat. Gehen ist
  zuerst aus: **Armband → Google Health → Auch Gehen übernehmen**.
- **Schlafqualität** (unter der Nacht): Unterbrechungen und vollständiges Aufwachen zählen wie bei Google Health ab 5 Minuten wach. Den Wert
  „Fester Schlaf“ gibt Google nicht weiter, er ist aus Tief + REM geschätzt („ca.“), „Unruhe“ gibt es nur mit Google Health direkt.
- **Sprache:** unter **Armband → Sprache** (Standard / Deutsch / English). Gym, Widgets und Siri-Aktionen sind immer deutsch.

## Armband-Schlüssel
Pebble braucht die zwei Geräte-Schlüssel des Armbands (Import unter **Armband → Geräteschlüssel**). Sie liegen nur im geschützten
Speicher des iPhones und sind **in keinem Backup**: Schlüsseldatei an einem sicheren Ort aufheben – **nie in dieses öffentliche Repo**.
Koppelt man das Armband mit einem anderen Handy neu, bekommt es möglicherweise neue Schlüssel; dann passen die alten nicht mehr.

## Ordner
| Ordner | Inhalt |
|---|---|
| `app/` | unsere Zusätze zur App (Swift) |
| `widget/` | Widgets „Heute“ und „Habits“ |
| `bau/` | `einbauen.sh` setzt alles in Pebble ein, `deutsch.py` + `deutsch.txt` die deutschen Texte, `quelle.py` schreibt `altstore.json` |
| `altstore.json` | Katalog für AltStore – entsteht automatisch, muss genau hier liegen |

Bauen von Hand: Reiter **Actions → App bauen → Run workflow**. Es bleiben immer nur die letzten 3 Versionen unter **Releases**.
