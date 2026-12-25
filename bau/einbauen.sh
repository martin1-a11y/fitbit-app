#!/bin/sh
# Version 17 · Baut unsere Zusätze in Pebble ein (wird von GitHub Actions aufgerufen, siehe
# .github/workflows/bauen.yml). Aufruf:  sh bau/einbauen.sh <Pebble-Ordner>
# Pebble muss auf dem festen Stand ac1b90f stehen – die Änderungen unten passen genau dazu.
set -eu
HIER="$(cd "$(dirname "$0")/.." && pwd)"
cd "$1"

halt() { echo "FEHLER: $1" >&2; exit 1; }

# 0. Deutsche Texte (muss zuerst laufen, passt zum unveränderten Pebble), umschaltbar unter Armband → Sprache
python3 "$HIER/bau/deutsch.py" . || halt "Übersetzen fehlgeschlagen."
cp "$HIER/app/Sprache.swift" App/UI/Sprache.swift

# 1. Fitbit-Timer (Siri-Aktionen) und Gym/Habits als eigene Dateien dazulegen
cp "$HIER/app/FitbitTimer.swift" App/FitbitTimer.swift
cp "$HIER/app/KurzbefehlHealth.swift" App/KurzbefehlHealth.swift
cp "$HIER/app/GoogleHealth.swift" App/GoogleHealth.swift
cp "$HIER/app/LivePuls.swift" App/LivePuls.swift
cp "$HIER/app/Gewicht.swift" App/UI/Gewicht.swift
cp "$HIER/app/Training.swift" App/UI/Training.swift
cp "$HIER/app/GymHabits.swift" App/UI/GymHabits.swift
cp "$HIER/app/Darstellung.swift" App/UI/Darstellung.swift
cp "$HIER/app/Tagesverlauf.swift" App/UI/Tagesverlauf.swift
cp "$HIER/app/Startseite.swift" App/UI/Startseite.swift

# 1b. „Heute“ kommt aus Startseite.swift (Kacheln zum Anpassen). Pebbles Bildschirm und die Karten, die wir ersetzen,
#     fliegen raus, die übrigen Karten werden für unsere Datei sichtbar gemacht.
perl -0pi -e 's/struct TodayScreen: View \{.*?(?=\/\/\/ Connection state at a glance)//s or die "TodayScreen: kein Treffer\n";
  s/private struct HeartTile: View \{.*?(?=private struct SignalsCard)//s or die "HeartTile: kein Treffer\n";
  s/private struct NextAlarmCard: View \{.*?(?=struct KeyNeededCard)//s or die "NextAlarmCard: kein Treffer\n";
  (s/private (struct (?:StepsCard|SignalsCard|TrainingCard): View)/$1/g) == 3 or die "Karten: kein Treffer\n"' App/UI/TodayScreen.swift

# 2. Tab „Gym“ in die Leiste unten, Chip „Habits“ unter Trends
perl -0pi -e 's/(\.tag\(2\)\n)/$1            GymScreen().tabItem { Label("Gym", systemImage: "dumbbell") }.tag(4)\n/' App/UI/PebbleApp.swift
# Trends: TrendTopic/TrendsScreen/TopicBar komplett durch TrendsKopf.swift ersetzen
# (Chip „Habits“, Reihenfolge per Halten + Ziehen, Wischen zwischen den Trends)
KOPF="$HIER/app/TrendsKopf.swift" perl -0pi -e 'BEGIN { local $/; open my $f, "<", $ENV{KOPF} or die; $k = <$f>; close $f } s/private enum TrendTopic.*?(?=private struct MetricTrendView)/$k/s or die "kein Treffer\n"' App/UI/TrendsScreen.swift
grep -q 'fitbitTimer.trendReihenfolge' App/UI/TrendsScreen.swift || halt "Trends-Leiste ließ sich nicht einbauen."
[ "$(grep -c 'private enum TrendTopic' App/UI/TrendsScreen.swift)" -eq 1 ] || halt "TrendTopic doppelt."

# Diagramme: 7 Tage / 4 / 12 Wochen, mit dem Finger drüberziehen (TrendsDiagramm.swift)
DIAGRAMM="$HIER/app/TrendsDiagramm.swift" perl -0pi -e 'BEGIN { local $/; open my $f, "<", $ENV{DIAGRAMM} or die; $d = <$f>; close $f }
  s/private struct MetricTrendView.*?(?=private struct SourceCard)/$d/s or die "Diagramm: kein Treffer\n";
  s/private struct WeeklyLoadCard: View \{\n    \@EnvironmentObject private var library: AppStore\n    private struct Week:.*?(?=\/\/\/ Acute:chronic)//s or die "Wochenbelastung: kein Treffer\n";
  s/if let today = states\.last, (library\.data\.workouts\.contains\(where: \{ \$0\.load != nil \}\)) \{\n.*?HStack\(spacing: 14\) \{ legend[^\n]*\n/if $1 {\n                TrainingsDiagramm(staende: recent).padding(.top, 8)\n/s or die "Training: kein Treffer\n";
  s/    private func stat\(.*?\n    \}\n    private func legend\(.*?\n    \}\n//s or die "Training-Reste: kein Treffer\n"' App/UI/TrendsScreen.swift

# 2b. Einstellungen „Darstellung“ (System/Hell/Dunkel) und „Sprache“: Schema an RootView, Auswahl im Band-Reiter
perl -0pi -e 's/(RootView\(tab: \$tab\)\n)(\s*)/$1$2.modifier(SpracheAnwenden())\n$2.modifier(DarstellungAnwenden())\n$2/' App/UI/PebbleApp.swift
grep -q 'DarstellungAnwenden' App/UI/PebbleApp.swift || halt "Darstellung ließ sich nicht an RootView hängen."
perl -0pi -e 's/(\n(\s*)NavigationLink \{ MethodsScreen\(\) \} label:)/\n$2DarstellungAuswahl()\n$2SpracheAuswahl()$1/' App/UI/BandScreen.swift
grep -q 'DarstellungAuswahl' App/UI/BandScreen.swift || halt "Darstellungs-Auswahl ließ sich nicht einbauen."

# 2b1. Kachel „Schritte“: auch die Schritte von Google zeigen
perl -0pi -e 's/guard let reading = band\.activity, Calendar\.current\.isDateInToday\(reading\.readAt\) else \{ return nil \}\n\s*return reading\.steps/library.schritteHeute(band.activity)/ or die "StepsCard: kein Treffer\n"' App/UI/TodayScreen.swift

# 2b1a. Schlaf nicht um 12 Uhr mittags zerschneiden: Wer länger schläft, hätte den Rest sonst schon als Nacht von morgen.
#       Blöcke mit weniger als 90 Minuten Abstand gehören zusammen und zählen ganz zu dem Tag, an dem sie enden
#       (wie `naechte` in Tagesverlauf.swift).
SCHLAF='    /// Whole sleep blocks (gaps under 90 minutes joined), keyed by the day they end on.
    static func sleepWindows(_ intervals: [DateInterval], calendar: Calendar = .current) -> [Date: [DateInterval]] {
        var blocks: [[DateInterval]] = []
        for interval in merged(intervals) {
            if let last = blocks.last?.last, interval.start.timeIntervalSince(last.end) < 90 * 60 { blocks[blocks.count - 1].append(interval) }
            else { blocks.append([interval]) }
        }
        return Dictionary(blocks.map { (calendar.startOfDay(for: $0.last!.end), $0) }, uniquingKeysWith: +)
    }
' perl -0pi -e 's/    \/\/\/ Groups asleep intervals into noon-to-noon windows.*?(?=    static func sleepByMorning)/$ENV{SCHLAF}/s or die "sleepWindows: kein Treffer\n"' App/Fitness.swift

# 2b2. „Google Health“ als erste Zeile unter Armband → Verbindungen
perl -0pi -e 's/(\n(\s*)NavigationLink \{ HealthView\(\) \} label:)/\n$2GoogleHealthZeile()$1/ or die "GoogleHealthZeile: kein Treffer\n"' App/UI/BandScreen.swift

# 2c. Weniger Leerraum oben: großer Titel in der Symbolleisten-Zeile (Heute, Trends und Gym haben es in ihren eigenen
#     Dateien). Unterseiten ohne eigene Angabe würden das erben, deshalb dort ausdrücklich setzen.
titel() { # Datei, englischer Titel, Art
  TITEL="$2" ART="$3" perl -0pi -e 's/(\.navigationTitle\(T\("\Q$ENV{TITEL}\E", "[^"]*"\)\))\n/$1.toolbarTitleDisplayMode(.$ENV{ART})\n/ or die "Titel $ENV{TITEL}: kein Treffer\n"' "$1"
}
titel App/UI/AlarmsScreen.swift "Alarms" inlineLarge
titel App/UI/BandScreen.swift "Band" inlineLarge
titel App/UI/BandScreen.swift "Patterns" large
titel App/UI/BandScreen.swift "Shortcuts & Siri" large
# „Einheiten“ bleibt wie bisher: groß unter Trends, klein über die Kachel auf „Heute“ (TrainingDetail in TrendsKopf.swift)
perl -0pi -e 's/(struct TrainingTrendView: View \{\n)/$1    var einheitenTitel: ToolbarTitleDisplayMode = .large\n/ or die "TrainingTrendView: kein Treffer\n";
  s/NavigationLink \{ SessionsList\(\) \}/NavigationLink { SessionsList().toolbarTitleDisplayMode(einheitenTitel) }/ or die "SessionsList: kein Treffer\n"' App/UI/TrendsScreen.swift

# Trainings (Training.swift): „Einheiten“ kommt von dort (nach Wochen), im Eintragen-Blatt lässt sich auch das Ende genau stellen
perl -0pi -e 's/struct SessionsList: View \{.*?\n\}\n//s or die "Einheiten: kein Treffer\n"' App/UI/TrendsScreen.swift
perl -0pi -e 's/(\n(\s*)DatePicker\(T\("Started", "Beginn"\), selection: \$entry\.date\))/$1\n$2DatePicker(T("Ended", "Ende"), selection: Binding(get: { entry.ende }, set: { entry.minutes = min(1440, max(1, (\$0.timeIntervalSince(entry.date) \/ 60).rounded())) }), in: entry.date.addingTimeInterval(60)...entry.date.addingTimeInterval(86400))/ or die "Ende: kein Treffer\n"' App/UI/SessionScreen.swift

# Zeilen wie „Einheiten“ reagierten nur auf Text und Pfeil, nicht auf die leere Mitte: ganze Fläche antippbar machen
perl -0pi -e 's/(struct PressStyle: ButtonStyle \{.*?configuration\.label\n)/$1            .contentShape(Rectangle())\n/s or die "PressStyle: kein Treffer\n"' App/UI/Theme.swift

# Dazu ein wenig Luft über dem Titel (luftOben in Darstellung.swift)
perl -0pi -e '(s/(Screen\(\))(\.tabItem)/$1.luftOben()$2/g) == 5 or die "luftOben: kein Treffer\n";
  s/TodayScreen\(\)\.luftOben\(\)/TodayScreen().luftOben(32)/ or die "luftOben Heute: kein Treffer\n"' App/UI/PebbleApp.swift

# Wecker (WeckerLoescher in FitbitTimer.swift):
# - `closing` meldete sein Ende nicht, dadurch blieb die Weckerliste ausgegraut. Zur Sicherheit nach 6 s von selbst frei.
# - mehrere Wecker in einer Verbindung löschen
# - ein einmaliger Wecker, den das Armband nach dem Klingeln ausschaltet, gilt nicht als „geändert“
perl -0pi -e 's/    private var closing: CBPeripheral\?\n/    \@Published private var closing: CBPeripheral?\n    private var weitere: [BandAlarm] = []\n/ or die "closing: kein Treffer\n";
  s/(\{ closing = band; central\?\.cancelPeripheralConnection\(band\)) \}/$1; DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self, weak band] in if let self, let band, self.closing === band { self.closing = nil } } }/ or die "closing-Frist: kein Treffer\n";
  s/(    func delete\(_ alarm: BandAlarm\) [^\n]*\n)/$1    func deleteAll(_ alarms: [BandAlarm]) {\n        guard let erster = alarms.first, !active else { return }\n        weitere = Array(alarms.dropFirst())\n        begin(.change(.delete(erster)))\n        if !active { weitere = [] }\n    }\n/ or die "deleteAll: kein Treffer\n";
  s/(            if case let \.change\(change\) = purpose \{\n)(                guard change\.validate)/$1                var change = change\n                while !change.validate(before: result), !weitere.isEmpty { change = .delete(weitere.removeFirst()); purpose = .change(change) }\n$2/ or die "Löschliste Anfang: kein Treffer\n";
  s/(            )(writeVerified = true; record\("alarm_edit_verified"\))/$1while !weitere.isEmpty {\n                let naechster = weitere.removeFirst(), change = AlarmChange.delete(naechster)\n                guard change.validate(before: result) else { continue }\n                self.beforeWrite = result; purpose = .change(change); phase = .writing; status = "Saving alarms"\n                guard let transport, air_transport_delete_alarm(transport, UInt32(naechster.id)) == 0 else { finish("Save needs checking", "Refresh your alarms to see the band’s current state."); return }\n                record("alarm_change_sent"); work(); return\n            }\n$1$2/ or die "Löschliste: kein Treffer\n";
  s/(        systemSharingReady = false\n)(        pulseReady = false\n        active = false;)/$1        weitere = []\n$2/ or die "Löschliste Ende: kein Treffer\n"' App/BandConnection.swift
perl -0pi -e 's/return before\.alarms\.contains \{ \$0\.id == original\.id && \$0\.configuration == original\.configuration \}/return before.alarms.contains { \$0.id == original.id \&\& (\$0.configuration == original.configuration || !\$0.recurring \&\& !original.recurring \&\& \$0.hour == original.hour \&\& \$0.minute == original.minute) }/ or die "validate: kein Treffer\n"' App/Alarms.swift
# Weckerliste: einmalige ohne Rückfrage löschen, mehrere hintereinander, ohne auf das Armband zu warten
perl -0pi -e 's/(    \@State private var deleting: BandAlarm\?\n)/$1    \@ObservedObject private var loescher = WeckerLoescher.shared\n/ or die "loescher: kein Treffer\n";
  s/ForEach\(list\.alarms\) \{ alarm in/ForEach(list.alarms.filter { !loescher.weg.contains(\$0.id) }) { alarm in/ or die "Weckerliste: kein Treffer\n";
  s/\{ deleting = alarm \}\.disabled\(band\.busy\)/{\n                                if alarm.recurring { deleting = alarm } else { Task { await loescher.loeschen([alarm]) } }\n                            }/ or die "Wischen: kein Treffer\n";
  s/if let deleting \{ band\.delete\(deleting\) \}; deleting = nil/if let deleting { Task { await loescher.loeschen([deleting]) } }; deleting = nil/ or die "Rückfrage: kein Treffer\n";
  s/if let alarm \{ band\.delete\(alarm\) \}; dismiss\(\)/if let alarm { Task { await WeckerLoescher.shared.loeschen([alarm]) } }; dismiss()/ or die "Bearbeiten: kein Treffer\n"' App/UI/AlarmsScreen.swift

# Hintergrundaktualisierung: Pebble nutzt sie nur für Schritt-Mitteilungen, wir holen dabei auch die Werte von Google
perl -0pi -e 's/BGTaskScheduler\.shared\.cancelAllTaskRequests\(\); return/GoogleHealth.hintergrundPlanen(); return/ or die "Hintergrund planen: kein Treffer\n"' App/AlertCenter.swift
perl -0pi -e 's/services\.alerts\.runCheck \{ ok in task\.setTaskCompleted\(success: ok\) \}/services.alerts.scheduleNextCheck()\n            services.alerts.runCheck { ok in\n                Task { \@MainActor in\n                    let google = await GoogleHealth.shared.imHintergrund()\n                    task.setTaskCompleted(success: ok || google)\n                }\n            }/ or die "Hintergrund holen: kein Treffer\n"' App/UI/PebbleApp.swift

# 3. Eigene App-Kennung (die von Pebble gehört dem Entwickler). AltStore hängt beim
#    Installieren noch die Kennung deiner Apple-ID an.
perl -pi -e 's/PRODUCT_BUNDLE_IDENTIFIER "com\.medpar\.air\.companion"/PRODUCT_BUNDLE_IDENTIFIER "de.fitbittimer.app"/' App/CMakeLists.txt
grep -q 'de.fitbittimer.app' App/CMakeLists.txt || halt "App-Kennung ließ sich nicht setzen."

# 4. Home-Bildschirm-Widget: eigenes Ziel im Xcode-Projekt, gemeinsamer Ordner (App Group) mit der App
mkdir -p App/Widget
cp "$HIER/app/WidgetDaten.swift" "$HIER/app/WidgetAbgleich.swift" App/
cp "$HIER/widget/PebbleWidget.swift" "$HIER/widget/PebbleWidget.entitlements" App/Widget/
cp "$HIER/widget/PebbleWidget-Info.plist" App/Widget/Info.plist
cat "$HIER/widget/PebbleWidget.cmake" >> App/CMakeLists.txt
perl -0pi -e 's/(        services = Services\.shared\n)(    \})/$1        WidgetAbgleich.shared.starten()\n        Tagesverlauf.shared.starten()\n        GoogleHealth.shared.starten()\n$2/' App/UI/PebbleApp.swift
[ "$(grep -c 'WidgetAbgleich.shared.starten()' App/UI/PebbleApp.swift)" -eq 1 ] || halt "Widget-Abgleich ließ sich nicht einbauen."
perl -0pi -e 's#(</dict></plist>)#<key>com.apple.security.application-groups</key><array><string>group.de.fitbittimer.app</string></array>$1#' App/Pebble.entitlements
grep -q 'group.de.fitbittimer.app' App/Pebble.entitlements || halt "App Group ließ sich nicht eintragen."

echo "Zusätze eingebaut."
# Ende Version 17
