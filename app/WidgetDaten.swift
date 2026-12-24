// Version 1 · Gemeinsame Daten von App und Home-Bildschirm-Widget (wird in BEIDE eingebaut).
// Ein Widget darf nicht in den Speicher der App schauen. Darum legt die App eine kleine Kopie ihrer
// Werte in einen gemeinsamen Ordner (App Group), und das Widget liest nur diese Kopie.
// Haken, die im Widget gesetzt werden, landen dort als „Klick“-Datei; die App übernimmt sie beim Öffnen.

import Foundation

struct WidgetWert: Codable, Equatable {
    var wert: Double
    /// Zeitpunkt bzw. Tag, zu dem der Wert gehört.
    var am: Date
}

struct WidgetHabit: Codable, Equatable, Identifiable {
    var id: UUID
    var name: String
    var farbe: Int
    /// Erledigte Tage als „JJJJ-MM-TT“ (nur die letzten Wochen).
    var tage: Set<String>
}

struct WidgetDaten: Codable, Equatable {
    var ziel = 10000
    /// Vom Armband, Stand des letzten Abrufs.
    var schritte: WidgetWert?
    var akku: Int?
    /// Aus Apple Health: letzter abgeschlossener Tag bzw. letzte Nacht.
    var schritteTag: WidgetWert?
    var schlaf: WidgetWert?
    var ruhepuls: WidgetWert?
    var hrv: WidgetWert?
    var bereitschaft: WidgetWert?
    var habits: [WidgetHabit] = []
}

struct WidgetKlick {
    let datei: URL
    let habit: UUID
    let tag: String
    let erledigt: Bool
}

enum WidgetAblage {
    static let gruppe = "group.de.fitbittimer.app"

    /// AltStore hängt beim Signieren die Team-Kennung an die Gruppe an und schreibt den echten
    /// Namen unter „ALTAppGroups“ in die Info.plist (von App und Widget).
    private static var ordner: URL? {
        let echte = Bundle.main.object(forInfoDictionaryKey: "ALTAppGroups") as? [String] ?? []
        let name = echte.first { $0.hasPrefix(gruppe) } ?? gruppe
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: name)
    }
    private static var datei: URL? { ordner?.appendingPathComponent("widget-daten.json") }
    private static var klickOrdner: URL? { ordner?.appendingPathComponent("widget-klicks", isDirectory: true) }

    /// false, wenn der gemeinsame Ordner fehlt oder das Schreiben scheitert.
    static func sichern(_ daten: WidgetDaten) -> Bool {
        guard let datei, let inhalt = try? JSONEncoder().encode(daten) else { return false }
        do {
            try inhalt.write(to: datei, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            return true
        } catch { return false }
    }

    /// Kopie der App plus Haken, die die App noch nicht übernommen hat.
    static func laden() -> WidgetDaten? {
        guard let datei, let inhalt = try? Data(contentsOf: datei),
              var daten = try? JSONDecoder().decode(WidgetDaten.self, from: inhalt) else { return nil }
        for klick in klicks() {
            guard let i = daten.habits.firstIndex(where: { $0.id == klick.habit }) else { continue }
            if klick.erledigt { daten.habits[i].tage.insert(klick.tag) } else { daten.habits[i].tage.remove(klick.tag) }
        }
        return daten
    }

    /// Je Habit und Tag eine Datei – der letzte Tipp gewinnt.
    static func klickMerken(habit: UUID, tag: String, erledigt: Bool) throws {
        guard let klickOrdner else { throw CocoaError(.fileNoSuchFile) }
        try FileManager.default.createDirectory(at: klickOrdner, withIntermediateDirectories: true)
        try Data((erledigt ? "1" : "0").utf8)
            .write(to: klickOrdner.appendingPathComponent("\(habit.uuidString)_\(tag)"), options: .atomic)
    }

    static func klicks() -> [WidgetKlick] {
        guard let klickOrdner,
              let dateien = try? FileManager.default.contentsOfDirectory(at: klickOrdner, includingPropertiesForKeys: nil) else { return [] }
        return dateien.compactMap { url -> WidgetKlick? in
            let teile = url.lastPathComponent.split(separator: "_").map(String.init)
            guard teile.count == 2, let id = UUID(uuidString: teile[0]), let inhalt = try? Data(contentsOf: url) else { return nil }
            return WidgetKlick(datei: url, habit: id, tag: teile[1], erledigt: inhalt == Data("1".utf8))
        }
    }

    /// „JJJJ-MM-TT“ in Ortszeit, gleich wie HabitDatum.schluessel in GymHabits.swift.
    static func tagSchluessel(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
}
// Ende Version 1
