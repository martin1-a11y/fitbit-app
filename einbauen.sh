#!/bin/sh
# Version 4 · Baut unsere Zusätze in Pebble ein (wird von GitHub Actions aufgerufen, siehe
# .github/workflows/bauen.yml). Aufruf:  sh einbauen.sh <Pebble-Ordner>
# Pebble muss auf dem festen Stand ac1b90f stehen – die Änderungen unten passen genau dazu.
set -eu
HIER="$(cd "$(dirname "$0")" && pwd)"
cd "$1"

halt() { echo "FEHLER: $1" >&2; exit 1; }

# 1. Fitbit-Timer (Siri-Aktionen) und Gym/Habits als eigene Dateien dazulegen
cp "$HIER/FitbitTimer.swift" App/FitbitTimer.swift
cp "$HIER/GymHabits.swift" App/UI/GymHabits.swift
cp "$HIER/Darstellung.swift" App/UI/Darstellung.swift

# 2. Tab „Gym“ in die Leiste unten, Chip „Habits“ unter Trends
perl -0pi -e 's/(\.tag\(2\)\n)/$1            GymScreen().tabItem { Label("Gym", systemImage: "dumbbell") }.tag(4)\n/' App/UI/PebbleApp.swift
# Trends: TrendTopic/TrendsScreen/TopicBar komplett durch TrendsKopf.swift ersetzen
# (Chip „Habits“, Reihenfolge per Halten + Ziehen, Wischen zwischen den Trends)
KOPF="$HIER/TrendsKopf.swift" perl -0pi -e 'BEGIN { local $/; open my $f, "<", $ENV{KOPF} or die; $k = <$f>; close $f } s/private enum TrendTopic.*?(?=private struct MetricTrendView)/$k/s or die "kein Treffer\n"' App/UI/TrendsScreen.swift
grep -q 'fitbitTimer.trendReihenfolge' App/UI/TrendsScreen.swift || halt "Trends-Leiste ließ sich nicht einbauen."
[ "$(grep -c 'private enum TrendTopic' App/UI/TrendsScreen.swift)" -eq 1 ] || halt "TrendTopic doppelt."

# 2b. Einstellung „Darstellung“ (System/Hell/Dunkel): Schema an RootView, Auswahl im Band-Reiter
perl -0pi -e 's/(RootView\(tab: \$tab\)\n)(\s*)/$1$2.modifier(DarstellungAnwenden())\n$2/' App/UI/PebbleApp.swift
grep -q 'DarstellungAnwenden' App/UI/PebbleApp.swift || halt "Darstellung ließ sich nicht an RootView hängen."
perl -0pi -e 's/(\n(\s*)NavigationLink \{ MethodsScreen\(\) \} label: \{ Text\("Methods & sources"\) \})/\n$2DarstellungAuswahl()$1/' App/UI/BandScreen.swift
grep -q 'DarstellungAuswahl' App/UI/BandScreen.swift || halt "Darstellungs-Auswahl ließ sich nicht einbauen."

# 3. Eigene App-Kennung (die von Pebble gehört dem Entwickler). AltStore hängt beim
#    Installieren noch die Kennung deiner Apple-ID an.
perl -pi -e 's/PRODUCT_BUNDLE_IDENTIFIER "com\.medpar\.air\.companion"/PRODUCT_BUNDLE_IDENTIFIER "de.fitbittimer.app"/' App/CMakeLists.txt
grep -q 'de.fitbittimer.app' App/CMakeLists.txt || halt "App-Kennung ließ sich nicht setzen."

# 4. Home-Bildschirm-Widget: eigenes Ziel im Xcode-Projekt, gemeinsamer Ordner (App Group) mit der App
mkdir -p App/Widget
cp "$HIER/WidgetDaten.swift" "$HIER/WidgetAbgleich.swift" App/
cp "$HIER/PebbleWidget.swift" "$HIER/PebbleWidget.entitlements" App/Widget/
cp "$HIER/PebbleWidget-Info.plist" App/Widget/Info.plist
cat "$HIER/PebbleWidget.cmake" >> App/CMakeLists.txt
perl -0pi -e 's/(        services = Services\.shared\n)(    \})/$1        WidgetAbgleich.shared.starten()\n$2/' App/UI/PebbleApp.swift
[ "$(grep -c 'WidgetAbgleich.shared.starten()' App/UI/PebbleApp.swift)" -eq 1 ] || halt "Widget-Abgleich ließ sich nicht einbauen."
perl -0pi -e 's#(</dict></plist>)#<key>com.apple.security.application-groups</key><array><string>group.de.fitbittimer.app</string></array>$1#' App/Pebble.entitlements
grep -q 'group.de.fitbittimer.app' App/Pebble.entitlements || halt "App Group ließ sich nicht eintragen."

echo "Zusätze eingebaut."
# Ende Version 4
