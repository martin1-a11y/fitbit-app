// Version 3 · Trainings von Google Health und die Seite zu einem Training: Zusatz zu Pebble (Stand ac1b90f)
//
// Google erkennt Trainings selbst oder man trägt sie dort ein. Beides landet hier unter „Einheiten“ (WorkoutEntry), getrennt von Gym und Habits.
// - Googles Rohdaten liegen in Verlaufsdaten.trainings, die Einheit selbst in Pebbles Daten. Der Vergleich beider zeigt, was der Nutzer
//   geändert oder gelöscht hat. Das bleibt bei jedem neuen Abruf so.
// - Selbst gestartete Einheiten gewinnen: Hat Google dasselbe Training erkannt, entsteht keine zweite Einheit, Kalorien und Strecke kommen von Google dazu.
// - Gehen wird nur auf Wunsch übernommen (Armband → Google Health).

import Charts
import CryptoKit
import SwiftUI

// MARK: - Daten

struct GoogleTraining: Codable, Equatable {
    let id: String
    var start: Date
    var ende: Date
    /// Googles Art, z. B. STRENGTH_TRAINING
    var art: String
    var kcal: Double?
    var schnitt: Int?
    var meter: Double?
    var schritte: Int?
    var zonenminuten: Int?
    /// Sekunden in Leicht, Mittel, Intensiv, Höchstleistung
    var zonen: [Double]?
    /// Daraus ist eine Einheit entstanden. Fehlt sie später, hat der Nutzer sie gelöscht.
    var uebernommen = false

    /// Immer dieselbe Kennung für dasselbe Training, damit nichts doppelt ankommt.
    var uuid: UUID {
        let h = Array(SHA256.hash(data: Data(("google-training:" + id).utf8)))
        return UUID(uuid: (h[0], h[1], h[2], h[3], h[4], h[5], h[6], h[7], h[8], h[9], h[10], h[11], h[12], h[13], h[14], h[15]))
    }
    var minuten: Double { max(1, (ende.timeIntervalSince(start) / 60).rounded()) }
    var einheit: WorkoutEntry {
        WorkoutEntry(id: uuid, date: start, activity: Trainingsart.name(art), minutes: minuten, effort: nil, note: "", source: "Google Health", averageHeartRate: schnitt)
    }
    /// Googles Trainings während einer selbst gestarteten Einheit, nach Beginn sortiert. Überschneiden sich zwei, zählt nur das längere.
    static func erkannt(_ e: WorkoutEntry, _ alle: [GoogleTraining]) -> [GoogleTraining] {
        guard e.source == "Manual" else { return [] }
        var teile: [GoogleTraining] = []
        for g in alle.filter({ e.gleich($0.start, $0.ende) }).sorted(by: { $0.gemeinsam(e) > $1.gemeinsam(e) })
        where !teile.contains(where: { $0.start < g.ende && g.start < $0.ende }) { teile.append(g) }
        return teile.sorted { $0.start < $1.start }
    }
    private func gemeinsam(_ e: WorkoutEntry) -> Double { max(0, min(e.ende, ende).timeIntervalSince(max(e.date, start))) }

    /// Kalorien, Strecke usw. daraus zusammengezählt. Durchschnitt und Zonen fehlen
    /// absichtlich, die rechnet die Seite aus dem Puls der eigenen Zeit. nil = Google deckt höchstens die Hälfte der Einheit ab.
    static func ergaenzung(_ e: WorkoutEntry, _ alle: [GoogleTraining]) -> GoogleTraining? {
        let teile = erkannt(e, alle)
        guard var summe = teile.first, teile.map { $0.gemeinsam(e) }.reduce(0, +) > 0.5 * e.minutes * 60 else { return nil }
        for g in teile.dropFirst() {
            func plus<Z: AdditiveArithmetic>(_ a: Z?, _ b: Z?) -> Z? { a == nil && b == nil ? nil : (a ?? .zero) + (b ?? .zero) }
            summe.kcal = plus(summe.kcal, g.kcal); summe.meter = plus(summe.meter, g.meter)
            summe.schritte = plus(summe.schritte, g.schritte); summe.zonenminuten = plus(summe.zonenminuten, g.zonenminuten)
            summe.ende += g.ende.timeIntervalSince(g.start)  // nur die Dauer zählt
        }
        summe.schnitt = nil; summe.zonen = nil
        return summe
    }
    func unveraendert(_ e: WorkoutEntry) -> Bool { abs(e.date.timeIntervalSince(start)) < 1 && abs(e.minutes - minuten) < 0.01 && e.activity == Trainingsart.name(art) }
}

extension WorkoutEntry {
    var ende: Date { date.addingTimeInterval(minutes * 60) }
    /// Dasselbe Training: überschneidet sich zu mehr als der Hälfte des kürzeren.
    func gleich(_ start: Date, _ bis: Date) -> Bool {
        let gemeinsam = min(ende, bis).timeIntervalSince(max(date, start))
        return gemeinsam > 0.5 * min(minutes * 60, bis.timeIntervalSince(start))
    }
}

enum Trainingsart {
    /// So heißt die Einheit in Pebbles Daten (englisch, die Anzeige übersetzt Sprache.wort).
    static func name(_ art: String) -> String {
        switch art {
        case "RUNNING", "TREADMILL", "TRAIL_RUN", "TRACK_RUN", "INCLINE_RUN", "STROLLER_RUN", "ULTRA_RUNNING": return "Run"
        case "WALKING", "POWER_WALKING", "TREADMILL_WALK", "INCLINE_WALK", "STROLLER_WALK", "DOG_WALKING", "WALK_WITH_WEIGHTS": return "Walk"
        case "BIKING", "OUTDOOR_BIKE", "MOUNTAIN_BIKE", "STATIONARY_BIKE", "ELECTRIC_BIKE", "SPINNING", "GRAVEL_BIKING", "TRACK_CYCLING": return "Ride"
        case "STRENGTH_TRAINING", "FUNCTIONAL_STRENGTH_TRAINING", "WEIGHTLIFTING", "WEIGHTS", "WEIGHT_MACHINES", "FREE_WEIGHTS", "POWERLIFTING", "BODY_WEIGHT", "CALISTHENICS": return "Strength"
        case "HIIT", "INTERVAL_WORKOUT", "TABATA_WORKOUT", "CROSSFIT": return "Intervals"
        case "SWIMMING", "SWIMMING_POOL", "SWIMMING_OPEN_WATER": return "Swim"
        case "HIKING": return "Hike"
        case "WORKOUT", "SPORT", "ACTIVITY", "EXERCISE_CLASS", "EXERCISE_TYPE_UNSPECIFIED": return "Workout"
        case "OTHER": return "Other"
        case "ROWING_MACHINE": return "Rowing"
        case "SOCCER", "FUTSAL": return "Soccer"
        case _ where art.hasPrefix("YOGA"): return "Yoga"
        default:
            let text = art.replacingOccurrences(of: "_", with: " ").lowercased()
            return text.prefix(1).uppercased() + text.dropFirst()
        }
    }
    static func symbol(_ name: String) -> String {
        switch name {
        case "Run": return "figure.run"
        case "Walk": return "figure.walk"
        case "Ride": return "figure.outdoor.cycle"
        case "Strength": return "figure.strengthtraining.traditional"
        case "Intervals": return "figure.highintensity.intervaltraining"
        case "Swim": return "figure.pool.swim"
        case "Yoga": return "figure.yoga"
        case "Hike": return "figure.hiking"
        case "Rowing": return "figure.rower"
        case "Elliptical": return "figure.elliptical"
        case "Stairclimber": return "figure.stairs"
        case "Dancing": return "figure.dance"
        case "Boxing": return "figure.boxing"
        case "Soccer": return "figure.soccer"
        case "Basketball": return "figure.basketball"
        case "Tennis": return "figure.tennis"
        case "Climbing", "Bouldering", "Indoor climbing": return "figure.climbing"
        default: return "figure.mixed.cardio"
        }
    }
}

// MARK: - Abgleich

enum Trainingsabgleich {
    static let gehenSchluessel = "fitbitTimer.gehenUebernehmen"
    static var gehen: Bool { UserDefaults.standard.bool(forKey: gehenSchluessel) }

    /// `neu` ist alles, was Google ab `ab` kennt.
    static func abgleichen(neu: [GoogleTraining], bekannt: [GoogleTraining], einheiten: inout [WorkoutEntry], ab: Date, gehen: Bool) -> [GoogleTraining] {
        let frueher = Dictionary(bekannt.map { ($0.id, $0) }, uniquingKeysWith: { $1 })
        let kennungen = Set(neu.map(\.id))
        func entbehrlich(_ e: WorkoutEntry, _ g: GoogleTraining) -> Bool { g.unveraendert(e) && e.effort == nil && e.note.isEmpty }
        // Bei Google gelöscht: hier auch weg, außer der Nutzer hat etwas daran geändert
        for alt in bekannt where alt.start >= ab && !kennungen.contains(alt.id) {
            einheiten.removeAll { $0.id == alt.uuid && entbehrlich($0, alt) }
        }
        var ergebnis = bekannt.filter { $0.start < ab && !kennungen.contains($0.id) }
        for var g in neu {
            let kennung = g.uuid, alt = frueher[g.id]
            let unerwuenscht = (!gehen && Trainingsart.name(g.art) == "Walk") || einheiten.contains { $0.source == "Manual" && $0.gleich(g.start, g.ende) }
            g.uebernommen = true
            if let i = einheiten.firstIndex(where: { $0.id == kennung }) {
                if unerwuenscht, entbehrlich(einheiten[i], alt ?? g) {
                    einheiten.remove(at: i); g.uebernommen = false
                } else if let alt, alt.unveraendert(einheiten[i]) {
                    // Nur bei Google geändert: folgen, eigene Bewertung und Notiz behalten
                    let frisch = g.einheit
                    einheiten[i].date = frisch.date; einheiten[i].minutes = frisch.minutes
                    einheiten[i].activity = frisch.activity; einheiten[i].averageHeartRate = frisch.averageHeartRate
                }
            } else if alt?.uebernommen != true {
                if unerwuenscht || !g.einheit.valid { g.uebernommen = false } else { einheiten.append(g.einheit) }
            }
            ergebnis.append(g)
        }
        return ergebnis.sorted { $0.start < $1.start }
    }

    /// Nach dem Umschalten von „Gehen“ die schon bekannten Trainings neu einsortieren.
    static func neuEinsortieren() {
        let library = Services.shared.library, alle = Tagesverlauf.shared.daten.trainings ?? []
        guard !library.preview, !alle.isEmpty else { return }
        var danach = alle
        if library.change({ danach = abgleichen(neu: alle, bekannt: alle, einheiten: &$0.workouts, ab: .distantPast, gehen: gehen) }) {
            Tagesverlauf.shared.aendern { $0.trainings = danach }
        }
    }
}

// MARK: - Genauer Puls eines Trainings

struct Trainingspuls {
    struct Punkt: Identifiable { let zeit: Date; let bpm: Double; let hoch: Double; let stueck: Int; var id: Date { zeit } }
    var punkte: [Punkt] = []
    /// Beginn von Mittel, Intensiv und Höchstleistung in bpm, von Google je Tag berechnet
    var grenzen: [Double]?

    var schnitt: Int? { punkte.isEmpty ? nil : Int((punkte.map(\.bpm).reduce(0, +) / Double(punkte.count)).rounded()) }
    var hoechster: Int? { punkte.map(\.hoch).max().map { Int($0.rounded()) } }
    /// Sekunden je Zone. Es zählt der Schnitt jeder Minute, einzelne Ausschläge machen also noch keine Zone.
    var zonen: [Double]? {
        guard let grenzen, let beginn = punkte.first?.zeit else { return nil }
        var sekunden = [Double](repeating: 0, count: 4)
        for minute in Dictionary(grouping: punkte, by: { Int($0.zeit.timeIntervalSince(beginn) / 60) }).values {
            let bpm = minute.map(\.bpm).reduce(0, +) / Double(minute.count)
            sekunden[grenzen.filter { bpm >= $0 }.count] += 60
        }
        return sekunden
    }
}

enum Zone {
    static var namen: [String] { [T("Light", "Leicht"), T("Moderate", "Mittel"), T("Vigorous", "Intensiv"), T("Peak", "Höchstleistung")] }
    static let farben: [Color] = [.adaptive(0x2B86C5, 0x62C2F5), .adaptive(0x2E8B45, 0x7BCF80), .adaptive(0xC4850A, 0xF6BC4E), .adaptive(0xC93A2B, 0xF2685A)]
}

// MARK: - Ansichten

/// Zeile unter der Pulskurve: führt zum Training.
struct TrainingsZeile: View {
    let einheit: WorkoutEntry
    var hervorgehoben = false
    var body: some View {
        NavigationLink { TrainingSeite(id: einheit.id) } label: {
            HStack(spacing: 12) {
                Image(systemName: Trainingsart.symbol(einheit.activity)).font(.body).foregroundStyle(Tone.moss).frame(width: 28)
                VStack(alignment: .leading, spacing: 1) {
                    Text(Sprache.wort(einheit.activity)).font(.subheadline.weight(.semibold)).foregroundStyle(Tone.ink)
                    Text("\(uhrzeit(einheit.date))–\(uhrzeit(einheit.ende)) · \(dauerText(einheit.minutes * 60))").font(.caption).monospacedDigit().foregroundStyle(Tone.ink2)
                }
                Spacer(minLength: 4)
                Text(T("View", "Ansehen")).font(.caption.weight(.semibold)).foregroundStyle(Tone.moss)
                Image(systemName: "chevron.right").font(.caption2.weight(.semibold)).foregroundStyle(Tone.ink3)
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
            .background(hervorgehoben ? Tone.mossSoft : Tone.sunken, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(T("View session: ", "Training ansehen: ") + Sprache.wort(einheit.activity) + ", " + dauerText(einheit.minutes * 60))
    }
}

/// Training → Einheiten, ersetzt Pebbles Liste: nach Wochen gegliedert, links der Tag.
struct SessionsList: View {
    @EnvironmentObject private var library: AppStore

    private struct Woche: Identifiable {
        let start: Date
        /// Neueste zuerst. `neuerTag` = erste Einheit dieses Tages, nur dort steht das Datum.
        let zeilen: [(einheit: WorkoutEntry, neuerTag: Bool)]
        var id: Date { start }
        var titel: String {
            let diese = HabitDatum.wochenAnfang(Date())
            if start == diese { return T("This week", "Diese Woche") }
            if start == HabitDatum.plus(-7, diese) { return T("Last week", "Letzte Woche") }
            let ende = HabitDatum.plus(6, start)
            let jahr = !Calendar.current.isDate(ende, equalTo: Date(), toGranularity: .year)
            let tag = Date.FormatStyle.dateTime.day().month(.abbreviated)
            return datumText(start, tag) + " – " + datumText(ende, jahr ? tag.year() : tag)
        }
        var summe: String { "\(zeilen.count)× · " + dauerText(zeilen.map(\.einheit.minutes).reduce(0, +) * 60) }
    }
    private var wochen: [Woche] {
        Dictionary(grouping: library.data.workouts) { HabitDatum.wochenAnfang($0.date) }.map { start, liste in
            var letzter: Date?
            return Woche(start: start, zeilen: liste.sorted { $0.date > $1.date }.map { e in
                let tag = Calendar.current.startOfDay(for: e.date)
                defer { letzter = tag }
                return (e, tag != letzter)
            })
        }
        .sorted { $0.start > $1.start }
    }

    var body: some View {
        List {
            ForEach(wochen) { woche in
                Section {
                    ForEach(woche.zeilen, id: \.einheit.id) { z in
                        NavigationLink { TrainingSeite(id: z.einheit.id) } label: { zeile(z.einheit, z.neuerTag) }
                            .swipeActions { Button(T("Delete", "Löschen"), role: .destructive) { library.change { $0.workouts.removeAll { $0.id == z.einheit.id } } } }
                    }
                    .listRowBackground(Tone.surface)
                } header: {
                    HStack {
                        Text(woche.titel).font(.subheadline.weight(.semibold)).foregroundStyle(Tone.ink)
                        Spacer()
                        Text(woche.summe).font(.caption).monospacedDigit().foregroundStyle(Tone.ink2)
                    }
                    .textCase(nil)
                }
            }
        }
        .surfaceRows()
        .overlay {
            if library.data.workouts.isEmpty {
                ContentUnavailableView(T("No sessions", "Keine Einheiten"), systemImage: "figure.run",
                                       description: Text(T("Start or log a session from Today.", "Starte oder trag eine Einheit unter „Heute“ ein.")))
            }
        }
        .navigationTitle(T("Sessions", "Einheiten"))
    }

    private func zeile(_ e: WorkoutEntry, _ neuerTag: Bool) -> some View {
        HStack(spacing: 12) {
            VStack(spacing: 0) {
                if neuerTag {
                    Text(datumText(e.date, .dateTime.weekday(.abbreviated))).font(.caption2.weight(.medium)).foregroundStyle(Calendar.current.isDateInToday(e.date) ? Tone.moss : Tone.ink2)
                    Text(datumText(e.date, .dateTime.day())).font(.figure(22)).monospacedDigit().foregroundStyle(Tone.ink)
                }
            }
            .frame(width: 32)
            Image(systemName: Trainingsart.symbol(e.activity)).font(.footnote).foregroundStyle(Tone.moss).frame(width: 34, height: 34).background(Tone.mossSoft, in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(Sprache.wort(e.activity)).font(.body.weight(.medium)).foregroundStyle(Tone.ink)
                Text("\(uhrzeit(e.date))–\(uhrzeit(e.ende)) · \(dauerText(e.minutes * 60))").font(.caption).monospacedDigit().foregroundStyle(Tone.ink2)
            }
            .lineLimit(1).minimumScaleFactor(0.8)
            Spacer(minLength: 4)
            if let last = e.load { Text("\(Int(last))").font(.figure(20)).monospacedDigit().foregroundStyle(Tone.ink) }
            else { Text(T("Rate", "Bewerten")).font(.caption.weight(.semibold)).foregroundStyle(Tone.moss) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(tagName(e.date) + ", " + Sprache.wort(e.activity) + ", " + dauerText(e.minutes * 60))
    }
}

struct TrainingSeite: View {
    let id: UUID
    @EnvironmentObject private var library: AppStore
    @ObservedObject private var verlauf = Tagesverlauf.shared
    @Environment(\.dismiss) private var dismiss
    @State private var puls: Trainingspuls?
    @State private var laedt = true
    @State private var bearbeiten = false
    @State private var loeschen = false
    @State private var gewaehlt: Trainingspuls.Punkt?

    private struct Wert: Identifiable { let name, zahl, einheit: String; var id: String { name } }

    var body: some View {
        ScrollView {
            if let e = library.data.workouts.first(where: { $0.id == id }) {
                let g = google(e)
                VStack(alignment: .leading, spacing: 12) {
                    kopf(e, g)
                    pulskarte(e)
                    zonenkarte(e, g)
                    anstrengung(e)
                    Button(T("Delete session", "Einheit löschen"), role: .destructive) { loeschen = true }
                        .font(.footnote).frame(maxWidth: .infinity).padding(.top, 8)
                }
                .padding(.horizontal, 16).padding(.top, 6).padding(.bottom, 28)
                .task(id: "\(e.date.timeIntervalSince1970)-\(e.minutes)") { await laden(e) }
                .navigationTitle(Sprache.wort(e.activity))
            }
        }
        .screenBackground()
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button(T("Edit", "Bearbeiten")) { bearbeiten = true } } }
        .sheet(isPresented: $bearbeiten) { if let e = library.data.workouts.first(where: { $0.id == id }) { LogWorkoutSheet(existing: e) } }
        .confirmationDialog(T("Delete this session?", "Diese Einheit löschen?"), isPresented: $loeschen, titleVisibility: .visible) {
            Button(T("Delete", "Löschen"), role: .destructive) { dismiss(); library.change { $0.workouts.removeAll { $0.id == id } } }
        } message: {
            if library.data.workouts.first(where: { $0.id == id })?.source == "Google Health" { Text(T("It stays in Google Health.", "In Google Health bleibt sie erhalten.")) }
        }
    }

    /// Googles Angaben gelten nur, solange die Zeiten nicht angepasst wurden.
    private func google(_ e: WorkoutEntry) -> GoogleTraining? {
        guard !library.preview else { return nil }
        let alle = verlauf.daten.trainings ?? []
        if let eigenes = alle.first(where: { $0.uuid == e.id }) { return abs(e.date.timeIntervalSince(eigenes.start)) < 1 && abs(e.minutes - eigenes.minuten) < 0.01 ? eigenes : nil }
        // Selbst gestartet und bei Google erkannt: fast gleiche Zeiten ganz übernehmen, sonst Kalorien, Strecke usw. dazunehmen
        return alle.first { abs($0.start.timeIntervalSince(e.date)) < 300 && abs($0.ende.timeIntervalSince(e.ende)) < 300 } ?? GoogleTraining.ergaenzung(e, alle)
    }

    /// Von wann bis wann Google gemessen hat, wenn das nicht sowieso die Zeiten der Einheit sind.
    private func googleZeiten(_ e: WorkoutEntry, _ g: GoogleTraining?) -> String? {
        guard !library.preview else { return nil }
        let alle = verlauf.daten.trainings ?? []
        let teile: [GoogleTraining]
        if let eigenes = alle.first(where: { $0.uuid == e.id }) { teile = g == nil ? [eigenes] : [] } else { teile = GoogleTraining.erkannt(e, alle) }
        guard !teile.isEmpty else { return nil }
        let zeiten = teile.map { "\(uhrzeit($0.start))–\(uhrzeit($0.ende))" }.joined(separator: ", ")
        return g == nil ? T("Google detected \(zeiten). Its calories don’t match your times and are left out.", "Google hat \(zeiten) erkannt. Die Kalorien passen nicht zu deinen Zeiten und fehlen deshalb.")
            : T("Google measured \(zeiten). Calories and distance are for that time.", "Google hat \(zeiten) gemessen. Kalorien und Strecke gelten für diese Zeit.")
    }

    // MARK: Kopf

    private func kopf(_ e: WorkoutEntry, _ g: GoogleTraining?) -> some View {
        Card {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(dauerText(e.minutes * 60)).font(.figure(44)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                    Text("\(tagName(Calendar.current.startOfDay(for: e.date))), \(uhrzeit(e.date))–\(uhrzeit(e.ende)) · \(Sprache.wort(e.source))").font(.footnote).foregroundStyle(Tone.ink2)
                }
                Spacer(minLength: 8)
                Image(systemName: Trainingsart.symbol(e.activity)).font(.title2).foregroundStyle(Tone.moss)
                    .frame(width: 48, height: 48).background(Tone.mossSoft, in: Circle()).accessibilityHidden(true)
            }
            let alle = werte(e, g)
            if !alle.isEmpty {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8, alignment: .leading), count: alle.count == 4 ? 2 : 3), alignment: .leading, spacing: 14) {
                    ForEach(alle) { w in
                        VStack(alignment: .leading, spacing: 1) {
                            Text(w.name).font(.caption).foregroundStyle(Tone.ink2).lineLimit(1).minimumScaleFactor(0.8)
                            HStack(alignment: .firstTextBaseline, spacing: 3) {
                                Text(w.zahl).font(.figure(24)).monospacedDigit()
                                Text(w.einheit).font(.caption2).foregroundStyle(Tone.ink2)
                            }
                            .lineLimit(1).minimumScaleFactor(0.7)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                .padding(.top, 16)
            }
            if let text = googleZeiten(e, g) { Text(text).font(.footnote).foregroundStyle(Tone.ink2).fixedSize(horizontal: false, vertical: true).padding(.top, 12) }
        }
    }
    private func werte(_ e: WorkoutEntry, _ g: GoogleTraining?) -> [Wert] {
        var liste: [Wert] = []
        if let s = g?.schnitt ?? puls?.schnitt ?? e.averageHeartRate { liste.append(Wert(name: T("Avg pulse", "Ø Puls"), zahl: "\(s)", einheit: "bpm")) }
        if let h = puls?.hoechster { liste.append(Wert(name: T("Max pulse", "Max. Puls"), zahl: "\(h)", einheit: "bpm")) }
        if let k = g?.kcal, k >= 1 { liste.append(Wert(name: T("Calories", "Kalorien"), zahl: "\(Int(k.rounded()))", einheit: "kcal")) }
        if let z = g?.zonenminuten, z > 0 { liste.append(Wert(name: T("Zone minutes", "Zonenminuten"), zahl: "\(z)", einheit: "min")) }
        // Beim Krafttraining sagen Strecke und Schritte nichts aus
        if ["Run", "Walk", "Ride", "Hike"].contains(e.activity) {
            if let m = g?.meter, m >= 100 {
                liste.append(Wert(name: T("Distance", "Strecke"), zahl: (m / 1000).formatted(.number.precision(.fractionLength(2)).locale(Sprache.locale)), einheit: "km"))
                if e.activity != "Ride" {
                    // Strecke und Dauer aus derselben Messung, sonst stimmt das Tempo nicht
                    let tempo = Int(((g?.minuten ?? e.minutes) * 60 / (m / 1000)).rounded())
                    liste.append(Wert(name: T("Pace", "Tempo"), zahl: String(format: "%d:%02d", tempo / 60, tempo % 60), einheit: "/km"))
                }
            }
            if e.activity != "Ride", (g?.meter ?? 0) < 100, let s = g?.schritte, s > 0 { liste.append(Wert(name: T("Steps", "Schritte"), zahl: s.formatted(.number.locale(Sprache.locale)), einheit: "")) }
        }
        return liste
    }

    // MARK: Puls

    private func pulskarte(_ e: WorkoutEntry) -> some View {
        Card {
            HStack {
                Eyebrow(T("Heart rate", "Puls"))
                Spacer()
                if let gewaehlt { Text("\(Int(gewaehlt.bpm.rounded())) bpm · \(uhrzeit(gewaehlt.zeit))").font(.footnote.weight(.semibold)).monospacedDigit().foregroundStyle(Tone.moss) }
            }
            if let puls, !puls.punkte.isEmpty {
                TrainingspulsDiagramm(von: e.date, bis: e.ende, puls: puls, gewaehlt: gewaehlt)
                    .frame(height: 240).padding(.top, 12)
                    .tagWaehlen { zeit in gewaehlt = zeit.flatMap { naechster(puls.punkte, $0) } } antippen: { zeit in
                        let n = naechster(puls.punkte, zeit)
                        gewaehlt = gewaehlt?.zeit == n?.zeit ? nil : n
                    }
                    .sensoryFeedback(.selection, trigger: gewaehlt?.zeit)
            } else if laedt {
                ProgressView().frame(maxWidth: .infinity).frame(height: 120)
            } else {
                Text(T("No heart rate for this time.", "Für diese Zeit gibt es keinen Puls.")).font(.subheadline).foregroundStyle(Tone.ink2).padding(.top, 8)
            }
        }
    }
    private func naechster(_ punkte: [Trainingspuls.Punkt], _ zeit: Date) -> Trainingspuls.Punkt? {
        punkte.min { abs($0.zeit.timeIntervalSince(zeit)) < abs($1.zeit.timeIntervalSince(zeit)) }
    }
    private func laden(_ e: WorkoutEntry) async {
        laedt = true; gewaehlt = nil
        let genau = library.preview ? nil : await GoogleHealth.shared.trainingspuls(von: e.date, bis: e.ende)
        guard !Task.isCancelled else { return }
        if let genau, !genau.punkte.isEmpty { puls = genau } else {
            // Ohne Google: was die Tageskurve hergibt
            let tag = Calendar.current.startOfDay(for: e.date)
            let grob = (library.preview ? Tagesverlauf.beispiel : verlauf.daten).pulspunkte(tag).filter { $0.zeit >= e.date && $0.zeit <= e.ende }
            puls = Trainingspuls(punkte: grob.map { .init(zeit: $0.zeit, bpm: Double($0.bpm), hoch: Double($0.bpm), stueck: $0.stueck) }, grenzen: nil)
        }
        laedt = false
    }

    // MARK: Zonen

    @ViewBuilder private func zonenkarte(_ e: WorkoutEntry, _ g: GoogleTraining?) -> some View {
        if let zeiten = g?.zonen ?? puls?.zonen, zeiten.reduce(0, +) > 0 {
            zonenbalken(zeiten, namen: Zone.namen, farben: Zone.farben)
        } else if let eigene = e.zoneMinutes, eigene.reduce(0, +) > 0 {
            // Selbst aufgezeichnet mit Live-Puls: Pebbles fünf Zonen
            zonenbalken(eigene.map { $0 * 60 }, namen: (1...5).map { "Zone \($0)" }, farben: [Tone.ink3] + Zone.farben)
        }
    }
    private func zonenbalken(_ zeiten: [Double], namen: [String], farben: [Color]) -> some View {
        let summe = max(zeiten.reduce(0, +), 1)
        return Card {
            Eyebrow(T("Time in each zone", "Zeit in jeder Zone"))
            VStack(spacing: 14) {
                ForEach(Array(zip(zeiten, zip(namen, farben)).enumerated()).reversed(), id: \.offset) { _, z in
                    let anteil = z.0 / summe
                    VStack(spacing: 7) {
                        HStack {
                            Text(z.1.0).font(.subheadline.weight(.medium))
                            Spacer()
                            Text("\(Int((anteil * 100).rounded())) % · \(dauerText(z.0))").font(.subheadline).monospacedDigit().foregroundStyle(Tone.ink2)
                        }
                        GeometryReader { flaeche in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Tone.sunken)
                                if z.0 > 0 { Capsule().fill(z.1.1).frame(width: max(10, flaeche.size.width * CGFloat(anteil))) }
                            }
                        }
                        .frame(height: 10)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(.top, 14)
        }
    }

    // MARK: Anstrengung

    private func anstrengung(_ e: WorkoutEntry) -> some View {
        Card(padding: 6) {
            Button { bearbeiten = true } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(T("Effort", "Anstrengung")).font(.subheadline.weight(.medium)).foregroundStyle(Tone.ink)
                        Text(e.note.isEmpty ? T("Feeds fitness and fatigue", "Fließt in Fitness und Ermüdung ein") : e.note).font(.caption).foregroundStyle(Tone.ink2).lineLimit(3).multilineTextAlignment(.leading)
                    }
                    Spacer()
                    if let wert = e.effort { Text("\(wert)").font(.figure(24)).foregroundStyle(Tone.ink); Text(T("of 10", "von 10")).font(.caption).foregroundStyle(Tone.ink2) }
                    else { Text(T("Rate", "Bewerten")).font(.subheadline.weight(.semibold)).foregroundStyle(Tone.moss) }
                }
                .padding(12).contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
        }
    }
}

/// Die Linie trägt die Farbe der Zone, gestrichelt stehen deren Grenzen.
private struct TrainingspulsDiagramm: View {
    let von: Date
    let bis: Date
    let puls: Trainingspuls
    let gewaehlt: Trainingspuls.Punkt?

    /// Feste Einteilung ab 30 bis über die höchste Zone wie bei Google Health, damit sich Trainings vergleichen lassen.
    private let unten: Double = 30
    private var oben: Double { max((puls.grenzen?.last ?? 175) + 6, (puls.punkte.map(\.bpm).max() ?? 0) + 6) }
    private var grenzen: [(wert: Double, farbe: Color)] { zip(puls.grenzen ?? [], Zone.farben.dropFirst()).map { ($0, $1) } }
    /// Rechts stehen die Zonengrenzen, dazu 30 und 80, wenn dort Platz ist.
    private var marken: [Double] {
        guard let g = puls.grenzen else { return [30, 60, 90, 120, 150, 180].filter { $0 < oben } }
        return [30, 80].filter { m in g.allSatisfy { abs($0 - m) > 10 } } + g
    }
    private func farbe(_ bpm: Double) -> Color {
        guard let g = puls.grenzen else { return Tone.heart }
        return Zone.farben[min(3, g.filter { bpm >= $0 }.count)]
    }
    /// Harte Farbwechsel genau an den Zonengrenzen, von unten nach oben
    private var verlauf: LinearGradient {
        var stufen: [Gradient.Stop] = [.init(color: farbe(unten), location: 0)]
        for g in grenzen {
            let ort = (g.wert - unten) / (oben - unten)
            stufen.append(.init(color: stufen.last!.color, location: ort))
            stufen.append(.init(color: g.farbe, location: ort))
        }
        stufen.append(.init(color: stufen.last!.color, location: 1))
        return LinearGradient(stops: stufen, startPoint: .bottom, endPoint: .top)
    }
    /// Beginn, Ende und drei Zeiten dazwischen, bei kurzen Trainings nur eine.
    private var zeiten: [Date] {
        let dauer = bis.timeIntervalSince(von), teile = dauer < 600 ? 2 : 4
        return (0...teile).map { von.addingTimeInterval(dauer * Double($0) / Double(teile)) }
    }

    var body: some View {
        Chart {
            ForEach(grenzen, id: \.wert) { g in
                RuleMark(y: .value("Grenze", g.wert)).foregroundStyle(g.farbe.opacity(0.8)).lineStyle(StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [0.1, 5]))
            }
            ForEach(puls.punkte) { p in
                LineMark(x: .value("Zeit", p.zeit), y: .value("bpm", p.bpm), series: .value("Stück", p.stueck))
                    .lineStyle(StrokeStyle(lineWidth: puls.punkte.count > 200 ? 1.5 : 2, lineCap: .round, lineJoin: .round))
            }
            .foregroundStyle(verlauf).alignsMarkStylesWithPlotArea()
            if let gewaehlt {
                RuleMark(x: .value("Zeit", gewaehlt.zeit)).foregroundStyle(Tone.ink3).lineStyle(StrokeStyle(lineWidth: 1))
                PointMark(x: .value("Zeit", gewaehlt.zeit), y: .value("bpm", gewaehlt.bpm)).foregroundStyle(farbe(gewaehlt.bpm)).symbolSize(90)
            }
        }
        .chartXScale(domain: von...bis)
        .chartYScale(domain: unten...oben)
        .chartYAxis {
            AxisMarks(position: .trailing, values: marken) { wert in
                if let v = wert.as(Double.self), !(puls.grenzen ?? []).contains(v) { AxisGridLine().foregroundStyle(Tone.hairline) }
                AxisValueLabel(collisionResolution: .disabled) {
                    if let v = wert.as(Double.self) { Text("\(Int(v))").font(.caption2).monospacedDigit().foregroundStyle(Tone.ink2) }
                }
            }
        }
        .chartXAxis {
            AxisMarks(values: zeiten) { wert in
                AxisGridLine().foregroundStyle(Tone.hairline)
                // Erste und letzte Zeit nach innen gerückt, sonst schneidet der Rand sie ab
                AxisValueLabel(anchor: wert.index == 0 ? .topLeading : wert.index == wert.count - 1 ? .topTrailing : .top, collisionResolution: .disabled) {
                    if let d = wert.as(Date.self) { Text(uhrzeit(d)).font(.caption2).monospacedDigit().foregroundStyle(Tone.ink2).fixedSize() }
                }
            }
        }
        .accessibilityLabel(T("Heart rate during the session", "Puls während des Trainings"))
    }
}
// Ende Version 3
