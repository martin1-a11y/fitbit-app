// Version 2 · Einstellung „Sprache“ (Standard / Deutsch / English): Zusatz zu Pebble (Stand ac1b90f)
// - T("Steps", "Schritte") liefert den Text in der gewählten Sprache. bau/deutsch.py setzt das beim Bau
//   für alle Texte aus bau/deutsch.txt in den Pebble-Code ein.
// - Sprache.wort("High") übersetzt Texte, die Pebble intern als Kennung benutzt oder speichert
//   (Armband-Status, Aktivitäten, Einstufungen). Sie bleiben im Code englisch, nur die Anzeige wechselt.
// - Unsere eigenen Teile (Gym, Widget, Siri-Aktionen) sind immer deutsch.

import SwiftUI

func T(_ englisch: String, _ deutsch: String) -> String { Sprache.istDeutsch ? deutsch : englisch }

enum Sprache: String, CaseIterable, Identifiable {
    case standard, deutsch, englisch
    static let schluessel = "fitbitTimer.sprache"
    var id: String { rawValue }
    var name: String {
        switch self {
        case .standard: return T("Automatic (iPhone)", "Standard (iPhone)")
        case .deutsch: return "Deutsch"
        case .englisch: return "English"
        }
    }
    static var istDeutsch: Bool {
        switch UserDefaults.standard.string(forKey: schluessel).flatMap(Sprache.init(rawValue:)) ?? .standard {
        case .deutsch: return true
        case .englisch: return false
        case .standard: return Locale.preferredLanguages.first?.hasPrefix("de") ?? true
        }
    }
    /// Für Wochentage und Monatsnamen.
    static var locale: Locale { Locale(identifier: istDeutsch ? "de_DE" : "en_GB") }

    static func wort(_ englisch: String) -> String { istDeutsch ? woerter[englisch] ?? englisch : englisch }

    // Die Armband-Meldungen müssen vollständig sein, bau/deutsch.py prüft das.
    private static let woerter: [String: String] = [
        // Einstufungen
        "High": "Hoch", "Balanced": "Mittel", "Low": "Niedrig", "Off": "Aus", "Unknown": "Unbekannt",
        "Resting HR": "Ruhepuls", "Sleep": "Schlaf", "Regularity": "Rhythmus",
        // Aktivitäten und Herkunft (so gespeichert)
        "Run": "Laufen", "Walk": "Gehen", "Ride": "Radfahren", "Strength": "Krafttraining", "Intervals": "Intervalle",
        "Swim": "Schwimmen", "Hike": "Wandern", "Rowing": "Rudern", "Elliptical": "Crosstrainer", "Stairclimber": "Treppensteiger", "Dancing": "Tanzen",
        "Boxing": "Boxen", "Kickboxing": "Kickboxen", "Soccer": "Fußball", "Climbing": "Klettern", "Bouldering": "Bouldern", "Indoor climbing": "Klettern",
        "Table tennis": "Tischtennis", "Martial arts": "Kampfsport", "Stretching": "Dehnen", "Core training": "Rumpftraining", "Circuit training": "Zirkeltraining",
        "Cardio workout": "Cardio", "Aerobic workout": "Cardio", "Skiing": "Skifahren", "Downhill ski": "Skifahren", "Snowboarding": "Snowboarden", "Ice skating": "Eislaufen",
        "Rollerblading": "Inlineskaten", "Skateboarding": "Skateboarden", "Jumping rope": "Seilspringen", "Household chores": "Hausarbeit", "Gardening": "Gartenarbeit", "Other": "Anderes", "Workout": "Training", "Session": "Einheit",
        "Manual": "Von Hand", "Example data": "Beispieldaten",
        // Armband: Status
        "Ready when you are": "Bereit", "Up to date": "Aktuell", "Alarms refreshed": "Wecker aktualisiert",
        "Vibration complete": "Vibration fertig", "Alarms saved": "Wecker gesichert", "Vibration setting saved": "Vibration gesichert",
        "Observation ended": "Mithören beendet", "Test alarm not found": "Test-Wecker nicht gefunden",
        "Unknown diagnostic operation": "Unbekannte Diagnose", "Saved on this iPhone": "Auf dem iPhone gespeichert",
        "Preview mode": "Vorschau", "Preview updated": "Vorschau geändert", "Preview refreshed": "Vorschau aktualisiert",
        "Alarm changed or list full": "Wecker geändert oder Liste voll", "Finishing disconnection": "Trenne noch",
        "Device key needed": "Schlüssel fehlt", "Vibration backup unavailable": "Vibrations-Sicherung fehlt",
        "Finding your Air": "Suche Armband", "System sharing check ended": "Prüfung beendet", "Connection timed out": "Nicht erreichbar",
        "Restoring vibration setting": "Stelle Vibration zurück", "Disconnected": "Getrennt",
        "Bluetooth access needed": "Bluetooth nicht erlaubt", "Bluetooth is off": "Bluetooth ist aus",
        "Verified Air unavailable": "Armband nicht erreichbar", "More than one band found": "Mehrere Armbänder gefunden",
        "Connecting": "Verbinde", "System sharing authorized": "Systemfreigabe erlaubt", "Waiting for system sharing": "Warte auf Systemfreigabe",
        "System sharing not authorized": "Systemfreigabe nicht erlaubt", "Couldn’t connect": "Verbindung fehlgeschlagen",
        "Connection ended": "Verbindung beendet", "Band service unavailable": "Armband antwortet nicht",
        "Unsupported band transport": "Verbindungsart nicht unterstützt", "Couldn’t receive from band": "Kein Empfang vom Armband",
        "Couldn’t start secure connection": "Sichere Verbindung fehlgeschlagen", "Observer unavailable": "Mithören nicht möglich",
        "Securing the connection": "Sichere Verbindung", "Device key unavailable": "Schlüssel nicht lesbar",
        "Receive failed": "Empfang fehlgeschlagen", "Band transport stopped": "Verbindung abgebrochen", "Reading alarms": "Lese Wecker",
        "Checking vibration recovery": "Prüfe Vibration", "Checking vibration support": "Prüfe Vibration", "Reading activity": "Lese Schritte",
        "Couldn’t read alarms": "Wecker nicht lesbar", "Secure connection failed": "Sichere Verbindung fehlgeschlagen",
        "Couldn’t preserve original alarms": "Wecker nicht gesichert", "Saving alarms": "Sichere Wecker", "Couldn’t send change": "Änderung nicht gesendet",
        "Checking band features": "Prüfe Funktionen", "Reading vibration setting": "Lese Vibration", "Vibration control unavailable": "Vibration nicht verfügbar",
        "Reading battery": "Lese Akku", "Vibration test unavailable": "Vibrieren nicht möglich", "Ready for test notification": "Bereit für den Test",
        "Couldn’t preserve vibration setting": "Vibration nicht gesichert", "Vibration setting changed or unavailable": "Vibration wurde geändert",
        "Couldn’t preserve original setting": "Einstellung nicht gesichert", "Saving vibration setting": "Sichere Vibration",
        "Couldn’t send setting": "Einstellung nicht gesendet", "Checking vibration setting": "Prüfe Vibration", "Save needs checking": "Bitte prüfen",
        "Observing band interactions": "Höre mit", "Vibration recovery needed": "Vibration prüfen", "Vibration setting changed": "Vibration wurde geändert",
        "Verifying original setting": "Prüfe Vibration", "Checking saved alarm": "Prüfe Wecker", "Verifying disabled alarm": "Prüfe Wecker",
        "Finishing disabled alarm": "Schalte Wecker aus", "Buzzing your band": "Armband vibriert", "Recovery backup retained": "Sicherung behalten",
        "Vibration setting restored": "Vibration zurückgestellt",
        // Armband: Erklärung darunter
        "Read the alarms already saved on your Air.": "Liest die Wecker vom Armband.",
        "Refresh to read the current band state.": "Zum Aktualisieren nach unten ziehen.",
        "Example data. Bluetooth is never opened.": "Beispieldaten, ohne Bluetooth.",
        "Refresh when your Air is available.": "Aktualisiere, wenn das Armband in der Nähe ist.",
        "Example data only. Nothing was sent to a band.": "Nur Beispieldaten. Es wurde nichts ans Armband geschickt.",
        "Try again in a moment.": "Versuch es gleich noch einmal.",
        "Import the protected key file from this Mac first.": "Importiere zuerst die Schlüsseldatei.",
        "Unlock your iPhone before retrying. The recovery backup has been preserved.": "Entsperre zuerst dein iPhone. Die Sicherung ist noch da.",
        "Keep your band close to your iPhone.": "Halte das Armband nah ans iPhone.",
        "Connection closed. Your band keeps tracking.": "Verbindung getrennt. Das Armband zeichnet weiter auf.",
        "Connection closed.": "Verbindung getrennt.",
        "Allow Bluetooth access in iPhone Settings.": "Erlaube Bluetooth in den iPhone-Einstellungen.",
        "Switch it on in iPhone Settings, then try again.": "Schalte es ein und versuch es noch einmal.",
        "Refresh before checking system sharing.": "Aktualisiere zuerst.",
        "Move other Fitbit devices away before trying again.": "Leg andere Fitbit-Geräte weiter weg und versuch es noch einmal.",
        "Checking the existing paired Air. No vibration command is sent by this app.": "Prüft das gekoppelte Armband. Es wird kein Vibrationsbefehl geschickt.",
        "Open Google Health to check your band, then try again.": "Prüfe das Armband in Google Health und versuch es noch einmal.",
        "Your band is disconnected from this app.": "Das Armband ist von dieser App getrennt.",
        "No settings were changed.": "Es wurde nichts geändert.",
        "Unlock your iPhone and try again.": "Entsperre dein iPhone und versuch es noch einmal.",
        "Try refreshing again with Google Health closed.": "Schließe Google Health und aktualisiere noch einmal.",
        "The latest list is loaded. Review it before saving.": "Die neueste Liste ist geladen. Schau sie dir vor dem Sichern an.",
        "Nothing was changed. Check available iPhone storage.": "Es wurde nichts geändert. Prüfe den freien Speicher.",
        "Nothing was changed.": "Es wurde nichts geändert.",
        "Your band did not advertise this setting. Nothing was changed.": "Dein Armband bietet diese Einstellung nicht an. Es wurde nichts geändert.",
        "Your band did not advertise the required setting.": "Dein Armband bietet die nötige Einstellung nicht an.",
        "The test needs supported Low and High settings, with vibration already on.": "Dafür muss die Vibration auf Niedrig oder Hoch stehen.",
        "Refresh and review the current setting before saving.": "Aktualisiere und prüfe die Einstellung vor dem Sichern.",
        "Refresh to check the band’s current setting.": "Aktualisiere, um die Einstellung zu prüfen.",
        "Read back from your band. This changes intensity, not event patterns.": "Vom Armband bestätigt. Das ändert die Stärke, nicht die Muster.",
        "Read-only event observation ends automatically after two minutes.": "Das Mithören endet nach zwei Minuten von selbst.",
        "Activity wasn’t available. Any previous reading retains its timestamp.": "Schritte waren nicht verfügbar. Der letzte Stand bleibt stehen.",
        "Refresh to inspect the saved setting.": "Aktualisiere, um die Einstellung zu prüfen.",
        "The current value differs from both saved states. The app has preserved the backup and will not overwrite another change.": "Die Einstellung wurde anderswo geändert und wird nicht überschrieben. Die Sicherung ist noch da.",
        "Refresh your alarms to see the band’s current state.": "Aktualisiere die Wecker, um den Stand zu sehen.",
        "Check the new alarm’s enabled state.": "Prüfe, ob der neue Wecker an oder aus ist.",
        "The band returned a different alarm list. Review it before making another change.": "Das Armband meldet eine andere Weckerliste. Schau sie dir vor der nächsten Änderung an.",
        "Read back from your band. Unrelated alarms are unchanged.": "Vom Armband bestätigt. Andere Wecker sind unverändert.",
        "Refresh to check and restore the saved setting.": "Aktualisiere, um die Einstellung zu prüfen und zurückzustellen.",
        "The original setting is backed up on this iPhone.": "Die alte Einstellung ist auf dem iPhone gesichert.",
        "The original setting was verified, but the recovery file could not be cleared.": "Die Einstellung stimmt, nur die Sicherung ließ sich nicht löschen.",
        "Original intensity restored and read back from your Air.": "Die ursprüngliche Stärke ist wieder eingestellt.",
        "Refresh to see the latest band state.": "Aktualisiere, um den neuesten Stand zu sehen.",
        "The request may have reached your band. Refresh before retrying; your prior settings are backed up on this iPhone.": "Die Änderung ist vielleicht angekommen. Aktualisiere, bevor du es noch einmal versuchst. Der alte Stand ist gesichert.",
        "The original setting is backed up. Refresh checks it before any further changes; a conflicting setting is never overwritten.": "Die alte Einstellung ist gesichert. Beim Aktualisieren wird sie geprüft.",
    ]
}

/// Baut die Oberfläche nach einem Wechsel neu auf, sonst blieben alte Texte stehen.
struct SpracheAnwenden: ViewModifier {
    @AppStorage(Sprache.schluessel) private var wahl = Sprache.standard.rawValue
    func body(content: Content) -> some View {
        content.environment(\.locale, Sprache.locale).id(wahl)
    }
}

struct SpracheAuswahl: View {
    @AppStorage(Sprache.schluessel) private var wahl = Sprache.standard.rawValue
    var body: some View {
        Picker(T("Language", "Sprache"), selection: $wahl) {
            ForEach(Sprache.allCases) { Text($0.name).tag($0.rawValue) }
        }
    }
}
// Ende Version 2
