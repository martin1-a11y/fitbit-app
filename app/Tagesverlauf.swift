// Version 9 · Tagesansicht für Schlaf (Phasen der Nacht) und Puls (Kurve über den Tag): Zusatz zu Pebble (Stand ac1b90f)
//
// Pebble speichert je Tag nur eine Zahl. Hier liegt der Verlauf in einer eigenen Datei „tagesverlauf.json“, damit an
// Pebbles Daten nichts kaputtgehen kann. Woher die Werte kommen:
// - Alles außer Akku: Google Health (GoogleHealth.swift), oder ersatzweise:
// - Schlafphasen: Kurzbefehl „Health zu Pebble“ (Feld „Schlaf“, Art der Messung), siehe KurzbefehlHealth.swift
// - Puls: Kurzbefehl (Feld „Puls“), dazu die Einzelwerte vom Armband bei jedem Aktualisieren
// - Akku: jeder Stand, den das Armband meldet
// Angezeigt unter Trends → Schlaf → Tag, Trends → Puls und in den Kacheln auf „Heute“ (Startseite.swift).

import Charts
import Combine
import SwiftUI

// MARK: - Daten

enum Schlafphase: String, Codable, CaseIterable, Identifiable {
    case wach, rem, leicht, tief
    /// Geschlafen, aber ohne Angabe der Phase.
    case schlaf
    var id: String { rawValue }

    /// Text aus dem Kurzbefehl („Kern“, „Core“, „REM“ …). nil bei „Im Bett“, das ist kein Schlaf.
    init?(art: String) {
        let a = art.lowercased()
        func hat(_ teile: String...) -> Bool { teile.contains { a.contains($0) } }
        if hat("bett", "bed") { return nil }
        if hat("wach", "awake") { self = .wach }
        else if hat("rem") { self = .rem }
        else if hat("tief", "deep") { self = .tief }
        else if hat("kern", "core", "leicht", "light") { self = .leicht }
        else { self = .schlaf }
    }
    var name: String {
        switch self {
        case .wach: return T("Awake", "Wach")
        case .rem: return "REM"
        case .leicht: return T("Light", "Leicht")
        case .tief: return T("Deep", "Tief")
        case .schlaf: return T("Asleep", "Schlaf")
        }
    }
    /// Typischer Anteil an der Nacht in Prozent, wie ihn Google Health anzeigt.
    var typisch: ClosedRange<Double>? {
        switch self {
        case .wach: return 5...15
        case .rem, .tief: return 15...25
        case .leicht: return 40...60
        case .schlaf: return nil
        }
    }
    /// Einstufung eines Anteils in Prozent. `gut` ist nil, wenn es weder gut noch schlecht ist.
    func einstufung(_ prozent: Double) -> (text: String, gut: Bool?)? {
        guard let typisch else { return nil }
        if typisch.contains(prozent) { return (T("Typical", "Normal"), true) }
        let hoch = prozent > typisch.upperBound
        let text = hoch ? T("Higher than usual", "Höher als üblich") : T("Lower than usual", "Niedriger als üblich")
        switch self {
        case .wach: return (text, !hoch)
        case .rem, .tief: return (text, hoch)
        case .leicht, .schlaf: return (text, nil)
        }
    }
    /// Zeile im Diagramm, unten = tief.
    var zeile: Double {
        switch self {
        case .wach: return 3
        case .rem: return 2
        case .leicht, .schlaf: return 1
        case .tief: return 0
        }
    }
    var farbe: Color {
        switch self {
        case .wach: return .adaptive(0xD9603A, 0xFF9468)
        case .rem: return .adaptive(0x35A3D1, 0x86D3F7)
        case .leicht, .schlaf: return .adaptive(0x3D76D6, 0x5C93F2)
        case .tief: return .adaptive(0x4B3AAB, 0x8168E0)
        }
    }
}

extension Schlafphase {
    static var unruheFarbe: Color { .adaptive(0xC4850A, 0xF6BC4E) }
}

struct Schlafabschnitt: Codable, Equatable, Identifiable {
    let start: Date
    let ende: Date
    let phase: Schlafphase
    var id: Date { start }
    var dauer: TimeInterval { ende.timeIntervalSince(start) }
}

/// Eine Nacht vom Zubettgehen bis zum Aufstehen.
struct Schlafnacht {
    let abschnitte: [Schlafabschnitt]
    let start: Date
    let ende: Date
    /// Kurze Wachmomente, die Google getrennt von den Phasen liefert. nil = die Quelle kennt sie nicht (Apple Health).
    var kurz: [Schlafabschnitt]? = nil
    var imBett: TimeInterval { ende.timeIntervalSince(start) }
    /// Überlappungen zählen nur einmal, „Wach“ gar nicht.
    var geschlafen: TimeInterval {
        FitnessMath.mergedDuration(abschnitte.filter { $0.phase != .wach }.map { DateInterval(start: $0.start, end: $0.ende) })
    }
    func dauer(_ phase: Schlafphase) -> TimeInterval { abschnitte.filter { $0.phase == phase }.map(\.dauer).reduce(0, +) }

    /// Wachzeiten über 5 Minuten zwischen Einschlafen und letztem Aufwachen, auch Lücken zwischen zwei Schlafblöcken. So zählt
    /// Google Health „Vollständiges Aufwachen“ (Anzahl) und „Unterbrechungen“ (Summe). Kürzeres ist dort „Unruhe“.
    var unterbrechungen: [TimeInterval] {
        var bisher: Date?, liste: [TimeInterval] = []
        for a in abschnitte.filter({ $0.phase != .wach }).sorted(by: { $0.start < $1.start }) {
            if let b = bisher, a.start.timeIntervalSince(b) > 300 { liste.append(a.start.timeIntervalSince(b)) }
            bisher = max(bisher ?? a.ende, a.ende)
        }
        return liste
    }
    /// „Unruhe“: alle Wachmomente bis 5 Minuten zwischen Einschlafen und letztem Aufwachen.
    var unruhe: TimeInterval? {
        guard let kurz else { return nil }
        let geschlafen = abschnitte.filter { $0.phase != .wach }
        guard let von = geschlafen.map(\.start).min(), let bis = geschlafen.map(\.ende).max() else { return nil }
        let wach = (kurz + abschnitte.filter { $0.phase == .wach && $0.dauer <= 300 }).filter { $0.start >= von && $0.ende <= bis }
        return FitnessMath.mergedDuration(wach.map { DateInterval(start: $0.start, end: $0.ende) })
    }
    /// Googles „fester Schlaf“, geschätzt. Google zählt Phasen mit niedrigem, gleichmäßigem Puls und gibt den Wert nicht weiter.
    /// In den zwei verglichenen Nächten waren das 57 und 60 % von Tief + REM, daher der feste Anteil und das „ca.“ auf der Karte.
    var festGeschaetzt: TimeInterval { (dauer(.tief) + dauer(.rem)) * 0.59 }
    /// Zielwerte, abgemessen an der Google-Health-App (siehe `qualitaet`): fester Schlaf mindestens, Unruhe höchstens.
    var festZiel: TimeInterval { max(geschlafen, 60) * 0.257 }
    var unruheZiel: TimeInterval { max(geschlafen, 60) * 0.0433 }
    static let bisFestZiel: TimeInterval = 26 * 60
    var mitPhasen: Bool { dauer(.schlaf) == 0 }
    var bisTiefOderRem: TimeInterval? {
        abschnitte.filter { $0.phase == .tief || $0.phase == .rem }.map(\.start).min()?.timeIntervalSince(start)
    }
}

struct Pulspunkt: Identifiable {
    let zeit: Date
    let bpm: Int
    /// Neue Nummer nach jeder größeren Lücke, damit die Linie dort abreißt.
    let stueck: Int
    var id: Date { zeit }
}

struct Verlaufsdaten: Codable {
    static let raster: TimeInterval = 300
    /// Je Quelle, nach Beginn sortiert.
    var schlaf: [String: [Schlafabschnitt]] = [:]
    /// Mittelwert je 5 Minuten, Schlüssel = Sekunden seit 1970 / 300.
    var puls: [Int: Int] = [:]
    /// Akkustand in Prozent, Schlüssel wie beim Puls. Optional, damit ältere Dateien ohne dieses Feld lesbar bleiben.
    var akku: [Int: Int]?
    /// Kurze Wachmomente je Quelle (nur Google Health), optional wie oben.
    var kurzWach: [String: [Schlafabschnitt]]?
    /// Trainings, wie Google sie liefert (Training.swift), optional wie oben. nil = noch nie geholt.
    var trainings: [GoogleTraining]?

    // MARK: Lesen

    /// Nächte je Quelle. Blöcke mit weniger als 90 Minuten Abstand gehören zusammen, sie zählen zu dem Tag, an dem sie
    /// enden. Der längste Block eines Tages ist die Nacht, ein Mittagsschlaf verdrängt sie also nicht.
    func naechte(quelle: String?) -> [Date: Schlafnacht] {
        let name = quelle.flatMap { schlaf[$0] == nil ? nil : $0 } ?? schlaf.max { $0.value.count < $1.value.count }?.key
        let gewaehlt = name.flatMap { schlaf[$0] } ?? []
        let kurz = name.flatMap { kurzWach?[$0] }
        var bloecke: [[Schlafabschnitt]] = []
        var bisher = Date.distantPast
        for a in gewaehlt {
            if a.start.timeIntervalSince(bisher) < 90 * 60, !bloecke.isEmpty { bloecke[bloecke.count - 1].append(a) } else { bloecke.append([a]) }
            bisher = max(bisher, a.ende)
        }
        var ergebnis: [Date: Schlafnacht] = [:]
        for block in bloecke {
            guard let start = block.first?.start, let ende = block.map(\.ende).max() else { continue }
            let nacht = Schlafnacht(abschnitte: block, start: start, ende: ende, kurz: kurz?.filter { $0.start >= start && $0.ende <= ende })
            let tag = Calendar.current.startOfDay(for: ende)
            if nacht.geschlafen > 0, nacht.geschlafen > ergebnis[tag]?.geschlafen ?? 0 { ergebnis[tag] = nacht }
        }
        return ergebnis
    }

    func pulspunkte(_ tag: Date) -> [Pulspunkt] {
        let ende = Calendar.current.date(byAdding: .day, value: 1, to: tag)!
        var liste: [Pulspunkt] = [], stueck = 0
        for k in Int(tag.timeIntervalSince1970 / Self.raster)..<Int(ende.timeIntervalSince1970 / Self.raster) {
            guard let bpm = puls[k] else { continue }
            let zeit = Date(timeIntervalSince1970: (Double(k) + 0.5) * Self.raster)
            if let letzter = liste.last, zeit.timeIntervalSince(letzter.zeit) > 20 * 60 { stueck += 1 }
            liste.append(Pulspunkt(zeit: zeit, bpm: bpm, stueck: stueck))
        }
        return liste
    }
    var ersterPuls: Date? { puls.keys.min().map { Date(timeIntervalSince1970: Double($0) * Self.raster) } }

    // MARK: Schreiben

    /// Ersetzt den gelieferten Zeitraum. Die älteste Nacht kann vom Suchzeitraum angeschnitten sein:
    /// Liegt für sie schon etwas vor, bleibt das stehen.
    mutating func uebernehmen(schlaf neu: [Schlafabschnitt], quelle: String) {
        var sauber: [Schlafabschnitt] = []
        for a in neu.sorted(by: { ($0.start, $0.ende) < ($1.start, $1.ende) }) where a != sauber.last { sauber.append(a) }
        guard let erster = sauber.first?.start else { return }
        var alt = schlaf[quelle] ?? []
        var ab = erster
        // Wo gehört die erste gelieferte Messung zu einer schon gespeicherten, früher begonnenen Nacht?
        if let i = alt.lastIndex(where: { $0.start < erster }), erster.timeIntervalSince(alt[i].ende) < 90 * 60 {
            var ende = alt[i].ende
            for a in alt[i...] where a.start.timeIntervalSince(ende) < 90 * 60 { ende = max(ende, a.ende) }
            ab = max(erster, ende)
        }
        alt.removeAll { $0.start >= ab }
        schlaf[quelle] = alt + sauber.filter { $0.start >= ab }
    }

    /// Ersetzt alles, was ab `ab` endet (Google liefert immer ganze Nächte).
    mutating func ersetzen(schlaf neu: [Schlafabschnitt], kurz: [Schlafabschnitt], quelle: String, ab: Date) {
        // Eine Nacht, die vor `ab` beginnt, kommt vollständig neu: auch ihre Abschnitte vor `ab` ersetzen
        let grenze = min(ab, neu.map(\.start).min() ?? ab)
        schlaf[quelle] = ((schlaf[quelle] ?? []).filter { $0.ende <= grenze } + neu).sorted { $0.start < $1.start }
        var alle = kurzWach ?? [:]
        alle[quelle] = ((alle[quelle] ?? []).filter { $0.ende <= grenze } + kurz).sorted { $0.start < $1.start }
        kurzWach = alle
    }

    /// Einzelne Messungen, je 5 Minuten gemittelt.
    mutating func uebernehmen(puls neu: [(zeit: Date, bpm: Double)]) {
        for (k, werte) in Dictionary(grouping: neu, by: { Int($0.zeit.timeIntervalSince1970 / Self.raster) }) {
            puls[k] = Int((werte.map(\.bpm).reduce(0, +) / Double(werte.count)).rounded())
        }
    }

    mutating func aufraeumen(tage: Int = 90) {
        let grenze = Date().addingTimeInterval(-Double(tage) * 86400)
        for q in Array(schlaf.keys) {
            schlaf[q]?.removeAll { $0.ende < grenze }
            if schlaf[q]?.isEmpty == true { schlaf[q] = nil }
        }
        trainings = trainings?.filter { $0.ende >= grenze.addingTimeInterval(-640 * 86400) }  // wenig Platz, deshalb zwei Jahre
        kurzWach = kurzWach?.mapValues { $0.filter { $0.ende >= grenze } }
        puls = puls.filter { Double($0.key) * Self.raster >= grenze.timeIntervalSince1970 }
        akku = akku?.filter { Double($0.key) * Self.raster >= grenze.timeIntervalSince1970 }
    }
}

final class Tagesverlauf: ObservableObject {
    static let shared = Tagesverlauf()
    @Published private(set) var daten = Verlaufsdaten()
    private var gesperrt = false
    private var abos: [AnyCancellable] = []
    private let datei: URL

    private init() {
        datei = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("tagesverlauf.json")
        guard FileManager.default.fileExists(atPath: datei.path) else { return }
        // Nicht lesbar (z. B. iPhone nach Neustart noch gesperrt): dann auch nicht überschreiben.
        guard let inhalt = try? Data(contentsOf: datei) else { gesperrt = true; return }
        daten = (try? JSONDecoder().decode(Verlaufsdaten.self, from: inhalt)) ?? Verlaufsdaten()
    }

    /// Merkt sich Puls und Akkustand, die das Armband beim Aktualisieren meldet (aufgerufen beim App-Start).
    func starten() {
        guard abos.isEmpty else { return }
        Services.shared.band.$activity.compactMap { $0 }.receive(on: DispatchQueue.main).sink { [weak self] messung in
            guard let self, !Services.shared.band.preview, messung.reliableHeartRate, let bpm = messung.heartRate else { return }
            // Mit Google nicht: Ein Momentwert sähe zwischen den 5-Minuten-Mittelwerten wie ein Ausschlag aus.
            guard !MainActor.assumeIsolated({ GoogleHealth.shared.verbunden }) else { return }
            // Nur Lücken füllen: Der Kurzbefehl liefert für dieselben 5 Minuten den genaueren Mittelwert.
            let k = Int(messung.readAt.timeIntervalSince1970 / Verlaufsdaten.raster)
            if self.daten.puls[k] == nil { self.aendern { $0.puls[k] = bpm } }
        }.store(in: &abos)
        Services.shared.band.$deviceInfo.compactMap { $0 }.sink { [weak self] info in
            guard let self, !Services.shared.band.preview, let prozent = info.batteryPercent else { return }
            let k = Int(info.readAt.timeIntervalSince1970 / Verlaufsdaten.raster)
            if self.daten.akku?[k] == nil { self.aendern { $0.akku = ($0.akku ?? [:]).merging([k: prozent]) { _, neu in neu } } }
        }.store(in: &abos)
    }

    @discardableResult func aendern(_ was: (inout Verlaufsdaten) -> Void) -> Bool {
        guard !gesperrt else { return false }
        var neu = daten
        was(&neu)
        neu.aufraeumen()
        do {
            try FileManager.default.createDirectory(at: datei.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(neu).write(to: datei, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            daten = neu
            return true
        } catch { return false }
    }

    /// Beispieldaten für den Vorschau-Modus.
    static let beispiel: Verlaufsdaten = {
        var d = Verlaufsdaten(), liste: [Schlafabschnitt] = []
        let kalender = Calendar.current, heute = kalender.startOfDay(for: Date())
        let muster: [(Schlafphase, Double)] = [(.wach, 17), (.leicht, 12), (.tief, 8), (.leicht, 6), (.tief, 26), (.leicht, 12), (.rem, 24), (.leicht, 36), (.wach, 8), (.tief, 26),
                                               (.leicht, 7), (.rem, 37), (.leicht, 31), (.tief, 4), (.leicht, 21), (.rem, 42), (.leicht, 43), (.rem, 9), (.leicht, 50), (.rem, 16), (.leicht, 10)]
        for tag in 0..<10 where tag != 4 {
            let morgen = kalender.date(byAdding: .day, value: -tag, to: heute)!
            let beginn = 216 - (tag * 17) % 120  // Minuten nach Mitternacht
            var zeit = morgen.addingTimeInterval(TimeInterval(beginn * 60))
            for (i, m) in muster.enumerated() {
                let faktor: Double = 1 + 0.25 * sin(Double(i * 3 + tag * 5))
                let ende = zeit.addingTimeInterval(m.1 * 60 * faktor)
                liste.append(Schlafabschnitt(start: zeit, ende: ende, phase: m.0)); zeit = ende
            }
        }
        d.schlaf["example"] = liste.sorted { $0.start < $1.start }
        d.kurzWach = ["example": liste.enumerated().filter { $0.offset % 3 == 1 && $0.element.dauer > 600 }.map { _, a in
            Schlafabschnitt(start: a.start.addingTimeInterval(a.dauer / 2), ende: a.start.addingTimeInterval(a.dauer / 2 + 90), phase: .wach)
        }]
        let jetzt = Int(Date().timeIntervalSince1970 / Verlaufsdaten.raster)
        for k in (jetzt - 10 * 288)...jetzt where k % 700 > 14 {
            let x = Double(k), stunde = Double((k + 12) % 288) / 12
            var bpm: Double = stunde > 10 ? 70 : 54
            if stunde > 17, stunde < 18 { bpm += 55 }
            bpm += 5 * sin(x / 3)
            bpm += 4 * sin(x / 1.7)
            d.puls[k] = Int(bpm)
        }
        // Akku: vor fünf Tagen geladen, seitdem gut fünf Prozent am Tag
        var akku: [Int: Int] = [:]
        for schritt in 0...60 {
            let zurueck = 60 - schritt
            akku[jetzt - zurueck * 36] = zurueck <= 40 ? 98 - (40 - zurueck) * 22 / 40 : 60 - (60 - zurueck)
        }
        d.akku = akku
        return d
    }()
}

// MARK: - Kleinkram

func datumText(_ datum: Date, _ stil: Date.FormatStyle) -> String { datum.formatted(stil.locale(Sprache.locale)) }
func uhrzeit(_ datum: Date) -> String {
    let c = Calendar.current.dateComponents([.hour, .minute], from: datum)
    return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
}
func dauerText(_ sekunden: TimeInterval) -> String {
    let minuten = Int((sekunden / 60).rounded())
    return minuten < 60 ? "\(minuten) min" : "\(minuten / 60) h \(minuten % 60) min"
}
func tagName(_ tag: Date) -> String {
    if Calendar.current.isDateInToday(tag) { return T("Today", "Heute") }
    if Calendar.current.isDateInYesterday(tag) { return T("Yesterday", "Gestern") }
    return datumText(tag, .dateTime.weekday(.abbreviated).day().month(.abbreviated))
}
func tagVor(_ tage: Int) -> Date {
    Calendar.current.date(byAdding: .day, value: -tage, to: Calendar.current.startOfDay(for: Date()))!
}
func tageSeit(_ datum: Date?) -> Int {
    guard let datum else { return 0 }
    return max(0, Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: datum), to: tagVor(0)).day ?? 0)
}

/// Pfeile mit Datum, darunter je Tag eine Seite zum Wischen (die älteste links).
struct TagesSeiten<Inhalt: View>: View {
    let aeltester: Int
    let hoehe: CGFloat
    @Binding var seite: Int?
    @ViewBuilder let inhalt: (Date) -> Inhalt

    var body: some View {
        let zurueck = min(max(seite ?? 0, 0), aeltester)
        VStack(spacing: 0) {
            HStack {
                pfeil("chevron.left", T("Earlier", "Früher"), aktiv: zurueck < aeltester) { seite = zurueck + 1 }
                Spacer()
                Text(tagName(tagVor(zurueck))).font(.footnote.weight(.medium)).monospacedDigit().foregroundStyle(Tone.ink)
                Spacer()
                pfeil("chevron.right", T("Later", "Später"), aktiv: zurueck > 0) { seite = zurueck - 1 }
            }
            .padding(.top, 14)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 0) {
                    ForEach(Array((0...aeltester).reversed()), id: \.self) { nummer in
                        inhalt(tagVor(nummer)).frame(height: hoehe - 12).padding(.top, 12).containerRelativeFrame(.horizontal)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollPosition(id: $seite)
            .defaultScrollAnchor(.trailing)
            .frame(height: hoehe)
        }
    }
    private func pfeil(_ symbol: String, _ name: String, aktiv: Bool, _ aktion: @escaping () -> Void) -> some View {
        Button { withAnimation(.snappy) { aktion() } } label: {
            Image(systemName: symbol).font(.footnote.weight(.semibold)).foregroundStyle(aktiv ? Tone.moss : Tone.ink3.opacity(0.5))
                .frame(width: 36, height: 32).background(Tone.sunken, in: Capsule())
        }
        .buttonStyle(PressStyle()).disabled(!aktiv).accessibilityLabel(name)
    }
}

/// Große Zahl mit Zeile darunter. Immer gleich hoch, damit beim Ziehen nichts springt.
private struct Kopfzeile: View {
    let zahl: String
    var einheit = ""
    let darunter: String
    var hervorgehoben = false
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(zahl).font(.figure(48)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                Text(einheit).font(.subheadline).foregroundStyle(Tone.ink2)
            }
            Text(darunter).font(.footnote.weight(hervorgehoben ? .semibold : .regular)).monospacedDigit()
                .foregroundStyle(hervorgehoben ? Tone.moss : Tone.ink2).lineLimit(1).minimumScaleFactor(0.8)
        }
        .padding(.top, 6)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Schlaf

/// Phasen einer Nacht als Treppe: oben wach, unten tief.
struct Schlafdiagramm: View {
    let nacht: Schlafnacht
    var gewaehlt: Schlafabschnitt?
    var beschriftet = true
    /// Namen der Zeilen links. Nur in der großen Kachel auf „Heute“, auf den Seiten wird es damit zu eng (Wunsch des Nutzers).
    var namen = false

    /// Mit Google-Daten liegt zwischen „Wach“ und „REM“ eine eigene Zeile „Unruhe“, wie in Google Health.
    private var mitUnruhe: Bool { nacht.kurz != nil }
    private func zeile(_ phase: Schlafphase) -> Double { phase == .wach && mitUnruhe ? 4 : phase.zeile }
    private var zeilen: [(wert: Double, name: String)] {
        [Schlafphase.wach, .rem, .leicht, .tief].map { (zeile($0), $0.name) } + (mitUnruhe ? [(3, T("Restless", "Unruhe"))] : [])
    }

    private struct Stufe: Identifiable { let zeit: Date; let von: Double; let bis: Double; var id: Date { zeit } }
    private var stufen: [Stufe] {
        zip(nacht.abschnitte, nacht.abschnitte.dropFirst()).compactMap { a, b in
            guard zeile(a.phase) != zeile(b.phase), b.start.timeIntervalSince(a.ende) < 300 else { return nil }
            return Stufe(zeit: b.start, von: min(zeile(a.phase), zeile(b.phase)), bis: max(zeile(a.phase), zeile(b.phase)))
        }
    }
    /// Volle Stunden, nicht zu nah am Rand.
    private var stunden: [Date] {
        let schritt = nacht.imBett > 5 * 3600 ? 2 : 1
        let erste = Calendar.current.dateInterval(of: .hour, for: nacht.start)?.start ?? nacht.start
        return (0..<30).map { erste.addingTimeInterval(Double($0) * 3600) }.filter {
            Calendar.current.component(.hour, from: $0) % schritt == 0 && $0.timeIntervalSince(nacht.start) > 600 && nacht.ende.timeIntervalSince($0) > 1500
        }
    }

    var body: some View {
        Chart {
            ForEach(stufen) { s in
                RuleMark(x: .value("Zeit", s.zeit), yStart: .value("Von", s.von), yEnd: .value("Bis", s.bis))
                    .foregroundStyle(Tone.ink3.opacity(0.7)).lineStyle(StrokeStyle(lineWidth: 1))
            }
            ForEach(nacht.abschnitte) { a in
                RectangleMark(xStart: .value("Beginn", a.start), xEnd: .value("Ende", a.ende),
                              yStart: .value("Unten", zeile(a.phase) - 0.3), yEnd: .value("Oben", zeile(a.phase) + 0.3))
                    .cornerRadius(beschriftet ? 4 : 2)
                    .foregroundStyle(a.phase.farbe.opacity(gewaehlt == nil || gewaehlt == a ? 1 : 0.35))
            }
            // Kurze Wachmomente liegen über den Phasen: Striche in der Zeile „Unruhe“
            ForEach(nacht.kurz ?? []) { a in
                RuleMark(x: .value("Zeit", a.start.addingTimeInterval(a.dauer / 2)), yStart: .value("Unten", 2.7), yEnd: .value("Oben", 3.3))
                    .lineStyle(StrokeStyle(lineWidth: beschriftet ? 2 : 1.5, lineCap: .round))
                    .foregroundStyle(Schlafphase.unruheFarbe.opacity(gewaehlt == nil ? 1 : 0.35))
            }
        }
        .chartXScale(domain: nacht.start...nacht.ende)
        .chartYScale(domain: -0.5...(mitUnruhe ? 4.5 : 3.5))
        .chartYAxis {
            if beschriftet {
                AxisMarks(position: .leading, values: zeilen.map { $0.wert - 0.5 }.filter { $0 > 0 }) { _ in AxisGridLine().foregroundStyle(Tone.hairline) }
            }
            if namen {
                AxisMarks(position: .leading, values: zeilen.map(\.wert)) { wert in
                    AxisValueLabel(collisionResolution: .disabled) {
                        if let v = wert.as(Double.self), let p = zeilen.first(where: { $0.wert == v }) {
                            Text(p.name).font(.caption2).foregroundStyle(Tone.ink2)
                        }
                    }
                }
            }
        }
        .chartXAxis {
            if beschriftet {
                AxisMarks(values: stunden) { wert in
                    AxisGridLine().foregroundStyle(Tone.hairline)
                    AxisValueLabel(anchor: .top, collisionResolution: .disabled) {
                        if let d = wert.as(Date.self) { Text(uhrzeit(d)).font(.caption2).foregroundStyle(Tone.ink2) }
                    }
                }
            }
        }
        .accessibilityLabel(T("Sleep stages of the night", "Schlafphasen der Nacht"))
    }
}

/// Trends → Schlaf → Tag. `wahl` ist die Umschaltung Tag / Woche / …
struct SchlafTagAnsicht<Wahl: View>: View {
    @EnvironmentObject private var library: AppStore
    @ObservedObject private var verlauf = Tagesverlauf.shared
    private let wahl: Wahl
    @State private var seite: Int? = 0
    @State private var gewaehlt: Schlafabschnitt?

    init(@ViewBuilder wahl: () -> Wahl) { self.wahl = wahl() }

    var body: some View {
        let naechte = library.schlafnaechte(verlauf.daten)
        let aeltester = tageSeit(naechte.keys.min())
        let nacht = naechte[tagVor(min(max(seite ?? 0, 0), aeltester))]
        Card {
            Eyebrow(T("Sleep", "Schlaf"))
            if let g = gewaehlt {
                Kopfzeile(zahl: dauerText(g.dauer), darunter: "\(g.phase.name) · \(uhrzeit(g.start)) – \(uhrzeit(g.ende))", hervorgehoben: true)
            } else if let nacht {
                Kopfzeile(zahl: dauerText(nacht.geschlafen),
                          darunter: "\(uhrzeit(nacht.start)) – \(uhrzeit(nacht.ende)) · " + T("\(dauerText(nacht.imBett)) in bed", "\(dauerText(nacht.imBett)) im Bett"))
            } else {
                Kopfzeile(zahl: "—", darunter: T("No data for this night", "Keine Daten für diese Nacht"))
            }
            if naechte.isEmpty {
                Text(T("The stages come from Google Health: Band → Google Health.", "Die Schlafphasen kommen aus Google Health: Armband → Google Health."))
                    .font(.subheadline).foregroundStyle(Tone.ink2).frame(maxWidth: .infinity, minHeight: 160)
            } else {
                TagesSeiten(aeltester: aeltester, hoehe: 262, seite: $seite) { tag in
                    if let n = naechte[tag] {
                        Schlafdiagramm(nacht: n, gewaehlt: gewaehlt)
                            .tagWaehlen { gewaehlt = $0.flatMap { abschnitt(n, $0) } } antippen: { zeit in
                                let a = abschnitt(n, zeit)
                                gewaehlt = gewaehlt == a ? nil : a
                            }
                    } else {
                        Text(T("No sleep recorded", "Kein Schlaf aufgezeichnet")).font(.subheadline).foregroundStyle(Tone.ink3)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .sensoryFeedback(.selection, trigger: gewaehlt)
            }
            wahl.padding(.top, 14)
        }
        .onChange(of: seite) { _, _ in gewaehlt = nil }
        if let nacht {
            if nacht.dauer(.schlaf) == 0 { qualitaet(nacht) }  // ohne Phasen nicht zu bestimmen
            phasen(nacht)
        }
    }

    private func abschnitt(_ nacht: Schlafnacht, _ zeit: Date) -> Schlafabschnitt? {
        nacht.abschnitte.min { abstand($0, zeit) < abstand($1, zeit) }
    }
    private func abstand(_ a: Schlafabschnitt, _ zeit: Date) -> TimeInterval { max(a.start.timeIntervalSince(zeit), zeit.timeIntervalSince(a.ende), 0) }

    /// Google nennt die Zielbereiche nirgends (sie hängen auch von Alter und Schlafdauer ab). Skala und gestrichelte Bereiche sind
    /// an den Balken der Google-Health-App abgemessen, also ungefähr. Bei „Fester Schlaf“ und „Unruhe“ wachsen sie dort mit der
    /// Schlafdauer (in beiden verglichenen Nächten dieselben Anteile), bei „Unterbrechungen“ ist die Minutenzahl angenommen.
    private func qualitaet(_ nacht: Schlafnacht) -> some View {
        let wach = nacht.unterbrechungen
        let wachSumme: TimeInterval = wach.reduce(0, +)
        let schlaf: Double = max(nacht.geschlafen / 60, 1)
        let fest: Double = nacht.festGeschaetzt / 60, festZiel: Double = nacht.festZiel / 60
        let unruheZiel: Double = nacht.unruheZiel / 60
        return Card {
            Eyebrow(T("Sleep quality", "Schlafqualität"))
            VStack(spacing: 14) {
                if let bis = nacht.bisTiefOderRem {
                    balken(T("Time to sound sleep", "Zeit bis zum festen Schlaf"), T("approx. ", "ca. ") + dauerText(bis), bis / 60, ziel: 0...26, skala: 100, gut: bis / 60 <= 26)
                }
                balken(T("Sound sleep", "Fester Schlaf"), T("approx. ", "ca. ") + dauerText(nacht.festGeschaetzt), fest, ziel: festZiel...(festZiel * 2), skala: festZiel * 2, gut: fest >= festZiel, sonst: T("Low", "Niedrig"))
                if let unruhe = nacht.unruhe {
                    balken(T("Restlessness", "Unruhe"), dauerText(unruhe), unruhe / 60, ziel: 0...unruheZiel, skala: schlaf * 0.144, gut: unruhe / 60 <= unruheZiel)
                }
                balken(T("Interruptions", "Unterbrechungen"), dauerText(wachSumme), wachSumme / 60, ziel: 0...30, skala: 60, gut: wachSumme / 60 <= 30)
                balken(T("Full awakenings", "Vollständiges Aufwachen"), "\(wach.count)×", Double(wach.count), ziel: 0...2, skala: 10, gut: wach.count < 2)
            }
            .padding(.top, 14)
            Text(T("Dashed: approximate target range from Google Health. Google doesn’t share its value for sound sleep, so it is estimated here and can differ by some minutes.",
                   "Gestrichelt: ungefährer Zielbereich aus Google Health. Den Wert für festen Schlaf gibt Google nicht weiter, er ist hier geschätzt und kann abweichen.")
                 + (nacht.unruhe == nil ? T(" Apple Health does not contain restlessness.", " „Unruhe“ gibt es in Apple Health nicht.") : ""))
                .font(.caption).foregroundStyle(Tone.ink2).padding(.top, 14)
        }
    }
    /// Im Ziel grün, sonst gelb wie bei Google. Ohne bekannten Zielbereich keine Marke, nur die Farbe. Werte über der Skala füllen den Balken ganz.
    private func balken(_ name: String, _ text: String, _ wert: Double, ziel: ClosedRange<Double>?, skala: Double, gut: Bool, sonst: String = T("High", "Hoch")) -> some View {
        let anteil: Double = max(0, min(wert / skala, 1))
        let farbe: Color = gut ? Tone.moss : Schlafphase.unruheFarbe
        // Zielbereich in Prozent des Balkens
        let gestrichelt: ClosedRange<Double>? = ziel.map { z in
            let von: Double = z.lowerBound * 100 / skala, bis: Double = z.upperBound * 100 / skala
            return von...bis
        }
        return VStack(spacing: 8) {
            HStack(spacing: 8) {
                Text(name).font(.subheadline.weight(.medium)).lineLimit(1).minimumScaleFactor(0.8)
                Text(text).font(.subheadline).monospacedDigit().foregroundStyle(Tone.ink2).lineLimit(1).fixedSize()
                Spacer(minLength: 4)
                if ziel != nil { marke(gut ? T("On target", "Im Ziel") : sonst, farbe: farbe) }
            }
            GeometryReader { flaeche in
                ZStack(alignment: .leading) {
                    Capsule().fill(Tone.sunken)
                    Capsule().fill(farbe).frame(width: max(6, flaeche.size.width * CGFloat(anteil)))
                    if let gestrichelt { bereich(gestrichelt, breite: flaeche.size.width) }
                }
            }
            .frame(height: 12)
        }
        .accessibilityElement(children: .combine)
    }

    private func phasen(_ nacht: Schlafnacht) -> some View {
        let gesamt = max(Schlafphase.allCases.map(nacht.dauer).reduce(0, +), 1)
        let mitPhasen = nacht.dauer(.schlaf) == 0  // ohne vollständige Phasen wären die Anteile falsch
        return Card {
            Eyebrow(T("Stages", "Phasen"))
            VStack(spacing: 14) {
                ForEach(Schlafphase.allCases.filter { nacht.dauer($0) > 0 }) { phase in
                    let anteil = nacht.dauer(phase) / gesamt
                    let stufe = mitPhasen ? phase.einstufung((anteil * 100).rounded()) : nil
                    VStack(spacing: 8) {
                        HStack(spacing: 8) {
                            Text(phase.name).font(.subheadline.weight(.medium))
                            Text("\(Int((anteil * 100).rounded())) % · \(dauerText(nacht.dauer(phase)))").font(.subheadline).monospacedDigit().foregroundStyle(Tone.ink2)
                            Spacer(minLength: 4)
                            if let stufe { marke(stufe.text, gut: stufe.gut) }
                        }
                        GeometryReader { flaeche in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Tone.sunken)
                                Capsule().fill(phase.farbe).frame(width: max(6, flaeche.size.width * CGFloat(anteil)))
                                if mitPhasen, let typisch = phase.typisch { bereich(typisch, breite: flaeche.size.width) }
                            }
                        }
                        .frame(height: 12)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(.top, 14)
            if mitPhasen {
                Text(T("Dashed: typical range, as shown in Google Health.", "Gestrichelt: typischer Bereich, wie in Google Health.")).font(.caption).foregroundStyle(Tone.ink2).padding(.top, 14)
            }
        }
    }
    private func bereich(_ typisch: ClosedRange<Double>, breite: CGFloat) -> some View {
        let links = breite * CGFloat(typisch.lowerBound / 100)
        let weite = breite * CGFloat((typisch.upperBound - typisch.lowerBound) / 100)
        return Capsule().stroke(Tone.ink, style: StrokeStyle(lineWidth: 1, dash: [3, 3])).frame(width: weite, height: 16).offset(x: links)
    }
    private func marke(_ text: String, gut: Bool?) -> some View {
        marke(text, farbe: gut == true ? Tone.moss : gut == false ? Tone.signal : Tone.ink2)
    }
    private func marke(_ text: String, farbe: Color) -> some View {
        Text(text).font(.caption2.weight(.semibold)).foregroundStyle(farbe).lineLimit(1).fixedSize()
            .padding(.horizontal, 9).padding(.vertical, 4).background(farbe.opacity(0.15), in: Capsule())
    }
}

extension AppStore {
    /// Einheiten, die an diesem Tag laufen, nach Beginn.
    func trainings(am tag: Date) -> [WorkoutEntry] {
        let ende = Calendar.current.date(byAdding: .day, value: 1, to: tag)!
        return data.workouts.filter { $0.date < ende && $0.ende > tag }.sorted { $0.date < $1.date }
    }
    /// Nächte der Quelle, die auch sonst für den Schlaf gilt.
    func schlafnaechte(_ daten: Verlaufsdaten) -> [Date: Schlafnacht] {
        (preview ? Tagesverlauf.beispiel : daten).naechte(quelle: points(.sleepHours).last?.sourceID)
    }
}

// MARK: - Puls

struct Pulsdiagramm: View {
    let tag: Date
    let punkte: [Pulspunkt]
    let nacht: Schlafnacht?
    var trainings: [WorkoutEntry] = []
    let gewaehlt: Pulspunkt?

    private var ende: Date { Calendar.current.date(byAdding: .day, value: 1, to: tag)! }
    /// Feste Einteilung 30–180 wie bei Google Health, damit sich Tage vergleichen lassen. Nur Werte außerhalb erweitern sie.
    private var stufen: [Int] {
        let tief = punkte.map(\.bpm).min() ?? 30
        let hoch = punkte.map(\.bpm).max() ?? 180
        return Array(stride(from: tief < 30 ? 0 : 30, through: hoch > 210 ? 240 : hoch > 180 ? 210 : 180, by: 30))
    }
    /// Einzelwerte ohne Nachbarn ergeben keine Linie und werden als Punkt gezeigt.
    private var einzelne: [Pulspunkt] {
        Dictionary(grouping: punkte, by: \.stueck).values.filter { $0.count == 1 }.flatMap { $0 }
    }

    var body: some View {
        Chart {
            if let nacht, nacht.ende > tag {
                RectangleMark(xStart: .value("Beginn", max(nacht.start, tag)), xEnd: .value("Ende", min(nacht.ende, ende)))
                    .foregroundStyle(Schlafphase.leicht.farbe.opacity(0.12))
                    .annotation(position: .overlay, alignment: .top) {
                        Image(systemName: "moon.fill").font(.caption2).foregroundStyle(Schlafphase.leicht.farbe).padding(.top, 5)
                    }
            }
            ForEach(trainings) { t in
                RectangleMark(xStart: .value("Beginn", max(t.date, tag)), xEnd: .value("Ende", min(t.ende, ende)))
                    .foregroundStyle(Tone.moss.opacity(0.16))
                    .annotation(position: .overlay, alignment: .top) {
                        Image(systemName: Trainingsart.symbol(t.activity)).font(.caption2).foregroundStyle(Tone.moss).fixedSize().padding(.top, 4)
                    }
            }
            ForEach(punkte) { p in
                LineMark(x: .value("Zeit", p.zeit), y: .value("bpm", p.bpm), series: .value("Stück", p.stueck))
                    .foregroundStyle(Tone.heart).lineStyle(StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
            }
            ForEach(einzelne) { p in
                PointMark(x: .value("Zeit", p.zeit), y: .value("bpm", p.bpm)).foregroundStyle(Tone.heart).symbolSize(26)
            }
            if let gewaehlt {
                RuleMark(x: .value("Zeit", gewaehlt.zeit)).foregroundStyle(Tone.ink3).lineStyle(StrokeStyle(lineWidth: 1))
                PointMark(x: .value("Zeit", gewaehlt.zeit), y: .value("bpm", gewaehlt.bpm)).foregroundStyle(Tone.heart).symbolSize(90)
            }
        }
        .chartXScale(domain: tag...ende)
        .chartYScale(domain: stufen.first!...stufen.last!)
        .chartYAxis {
            AxisMarks(position: .trailing, values: stufen) { _ in
                AxisGridLine().foregroundStyle(Tone.hairline)
                AxisValueLabel().font(.caption2).foregroundStyle(Tone.ink2)
            }
        }
        .chartXAxis {
            AxisMarks(values: [0, 6, 12, 18].compactMap { Calendar.current.date(bySettingHour: $0, minute: 0, second: 0, of: tag) }) { wert in
                AxisGridLine().foregroundStyle(Tone.hairline)
                AxisValueLabel(anchor: .topLeading, collisionResolution: .disabled) {
                    if let d = wert.as(Date.self) { Text(uhrzeit(d)).font(.caption2).foregroundStyle(Tone.ink2) }
                }
            }
        }
        .accessibilityLabel(T("Heart rate over the day", "Puls über den Tag"))
    }
}

/// Trends → Puls: Kurve eines Tages, zum Blättern.
struct PulsTagAnsicht: View {
    private var herkunft: String {
        guard google.verbunden, let stand = google.stand else {
            return T("Averages over 5 minutes. The full curve comes from Google Health (Band → Google Health). Without it there is one dot per band sync.",
                     "Mittelwerte über 5 Minuten. Die ganze Kurve kommt aus Google Health (Armband → Google Health). Ohne gibt es nur einen Punkt je Aktualisierung des Armbands.")
        }
        let wann = Format.relative(stand)
        return T("Averages over 5 minutes. Source: Google Health (\(wann))", "Mittelwerte über 5 Minuten. Quelle: Google Health (\(wann))")
    }
    @EnvironmentObject private var library: AppStore
    @ObservedObject private var verlauf = Tagesverlauf.shared
    @ObservedObject private var google = GoogleHealth.shared
    @State private var seite: Int? = 0
    @State private var gewaehlt: Pulspunkt?

    var body: some View {
        let daten = library.preview ? Tagesverlauf.beispiel : verlauf.daten
        let naechte = library.schlafnaechte(verlauf.daten)
        let aeltester = tageSeit(daten.ersterPuls)
        let tag = tagVor(min(max(seite ?? 0, 0), aeltester))
        let punkte = daten.pulspunkte(tag)
        Card {
            Eyebrow(T("Heart rate", "Puls"))
            if let g = gewaehlt {
                Kopfzeile(zahl: "\(g.bpm)", einheit: "bpm", darunter: uhrzeit(g.zeit) + T("", " Uhr"), hervorgehoben: true)
            } else if let tief = punkte.map(\.bpm).min(), let hoch = punkte.map(\.bpm).max() {
                Kopfzeile(zahl: tief == hoch ? "\(tief)" : "\(tief)–\(hoch)", einheit: "bpm", darunter: zusatz(tag, punkte))
            } else {
                Kopfzeile(zahl: "—", darunter: T("No data for this day", "Keine Daten für diesen Tag"))
            }
            if !daten.puls.isEmpty {
                TagesSeiten(aeltester: aeltester, hoehe: 250, seite: $seite) { t in
                    let p = daten.pulspunkte(t)
                    Pulsdiagramm(tag: t, punkte: p, nacht: naechte[t], trainings: library.trainings(am: t), gewaehlt: t == tag ? gewaehlt : nil)
                        .tagWaehlen { gewaehlt = $0.flatMap { naechster(p, $0) } } antippen: { zeit in
                            let n = naechster(p, zeit)
                            gewaehlt = gewaehlt?.zeit == n?.zeit ? nil : n
                        }
                }
                .sensoryFeedback(.selection, trigger: gewaehlt?.zeit)
            }
            let trainings = library.trainings(am: tag)
            if !trainings.isEmpty {
                VStack(spacing: 8) {
                    ForEach(trainings) { t in TrainingsZeile(einheit: t, hervorgehoben: gewaehlt.map { $0.zeit >= t.date && $0.zeit <= t.ende } ?? false) }
                }
                .padding(.top, 14)
            }
            Text(herkunft)
                .font(.caption).foregroundStyle(Tone.ink2).padding(.top, 14)
        }
        .onChange(of: seite) { _, _ in gewaehlt = nil }
    }

    private func zusatz(_ tag: Date, _ punkte: [Pulspunkt]) -> String {
        let schnitt = punkte.map(\.bpm).reduce(0, +) / max(punkte.count, 1)
        var text = T("Average \(schnitt)", "Durchschnitt \(schnitt)")
        if let ruhe = library.points(.restingPulse).first(where: { Calendar.current.isDate($0.date, inSameDayAs: tag) }) {
            text += T(" · Resting \(Int(ruhe.value.rounded()))", " · Ruhepuls \(Int(ruhe.value.rounded()))")
        }
        return text
    }
    private func naechster(_ punkte: [Pulspunkt], _ zeit: Date) -> Pulspunkt? {
        punkte.min { abs($0.zeit.timeIntervalSince(zeit)) < abs($1.zeit.timeIntervalSince(zeit)) }
    }
}
// Ende Version 9
