// Version 1 · Home-Bildschirm-Widgets zu Pebble: „Heute“ (Schritte, Schlaf, Puls) und „Habits“ (zum Abhaken).
// Eigenes kleines Programm neben der App. Liest nur die Kopie aus WidgetDaten.swift – kein Bluetooth,
// kein Internet, kein eigener Zugriff auf Apple Health.

import AppIntents
import SwiftUI
import WidgetKit

@main
struct PebbleWidgets: WidgetBundle {
    var body: some Widget {
        HeuteWidget()
        HabitsWidget()
    }
}

// MARK: - Farben (gleiche Werte wie Tone in Theme.swift und HabitFarbe in GymHabits.swift)

private enum Farbe {
    static func paar(_ hell: UInt32, _ dunkel: UInt32) -> Color {
        func ui(_ hex: UInt32) -> UIColor {
            UIColor(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                    blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        }
        return Color(UIColor { $0.userInterfaceStyle == .dark ? ui(dunkel) : ui(hell) })
    }
    static let flaeche = paar(0xFFFFFF, 0x131917)
    static let tinte = paar(0x101916, 0xEEF3E6)
    static let tinte2 = paar(0x58635E, 0x97A39D)
    static let moos = paar(0x0B5247, 0x7FD4B8)
    static let habits: [Color] = [
        moos, paar(0x2F6FDB, 0x7FA9FF), paar(0x7A4FD1, 0xB49BFF), paar(0xC03A4F, 0xFF7586),
        paar(0xD9661F, 0xFF9C5C), paar(0xC99A00, 0xFFD24D), paar(0x1F9BA6, 0x6FDCE6), paar(0xC24F9B, 0xFF8FD2),
    ]
    static func habit(_ i: Int) -> Color { habits[((i % habits.count) + habits.count) % habits.count] }
}

// MARK: - Zeitplan

struct PebbleEintrag: TimelineEntry {
    let date: Date
    let daten: WidgetDaten?
}

struct PebbleZeitplan: TimelineProvider {
    func placeholder(in context: Context) -> PebbleEintrag { PebbleEintrag(date: Date(), daten: nil) }
    func getSnapshot(in context: Context, completion: @escaping (PebbleEintrag) -> Void) {
        completion(PebbleEintrag(date: Date(), daten: WidgetAblage.laden()))
    }
    /// Die App stößt bei neuen Werten selbst an. Von allein muss das Widget nur um Mitternacht umschalten.
    func getTimeline(in context: Context, completion: @escaping (Timeline<PebbleEintrag>) -> Void) {
        let jetzt = Date(), daten = WidgetAblage.laden(), kalender = Calendar.current
        let morgen = kalender.date(byAdding: .day, value: 1, to: kalender.startOfDay(for: jetzt)) ?? jetzt.addingTimeInterval(86400)
        completion(Timeline(entries: [PebbleEintrag(date: jetzt, daten: daten), PebbleEintrag(date: morgen, daten: daten)],
                            policy: .after(morgen.addingTimeInterval(60))))
    }
}

// MARK: - Widget „Heute“

struct HeuteWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "PebbleHeute", provider: PebbleZeitplan()) { eintrag in
            HeuteAnsicht(eintrag: eintrag).containerBackground(Farbe.flaeche, for: .widget)
        }
        .configurationDisplayName("Heute")
        .description("Schritte, Schlaf, Ruhepuls und HRV aus Pebble.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

private struct Messwert: Identifiable {
    var id: String { name }
    let name: String
    let wert: String
    let einheit: String
    let tag: String
    var anteil: Double? = nil
}

private struct HeuteAnsicht: View {
    let eintrag: PebbleEintrag
    @Environment(\.widgetFamily) private var groesse

    var body: some View {
        let werte = messwerte
        if let erster = werte.first {
            let rest = Array(werte.dropFirst())
            if groesse == .systemSmall {
                VStack(alignment: .leading, spacing: 4) {
                    Haupt(wert: erster)
                    Spacer(minLength: 0)
                    ForEach(rest.prefix(2)) { NebenZeile(wert: $0, mitTag: false) }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                HStack(alignment: .top, spacing: 20) {
                    VStack(alignment: .leading, spacing: 4) {
                        Haupt(wert: erster)
                        Spacer(minLength: 0)
                        if let akku = eintrag.daten?.akku {
                            Text("Armband-Akku \(akku) %").font(.caption).foregroundStyle(Farbe.tinte2)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    VStack(spacing: 8) {
                        ForEach(rest.prefix(4)) { NebenZeile(wert: $0, mitTag: true) }
                    }
                    .frame(maxWidth: .infinity, alignment: .top)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        } else {
            Hinweis(titel: "Noch keine Werte", text: "In Pebble unter „Band“ Apple Health importieren.")
        }
    }

    /// Nur vorhandene Werte, der wichtigste zuerst. Jeder trägt seinen Tag, damit Altes nicht wie heute aussieht.
    private var messwerte: [Messwert] {
        guard let d = eintrag.daten else { return [] }
        let kalender = Calendar.current
        var liste: [Messwert] = []
        let schritteHeute = d.schritte.flatMap { kalender.isDate($0.am, inSameDayAs: eintrag.date) ? $0 : nil }
        if let s = schritteHeute {
            liste.append(Messwert(name: "Schritte", wert: zahl(s.wert), einheit: "", tag: "heute",
                                  anteil: min(1, max(0, s.wert / Double(max(d.ziel, 1))))))
        }
        if let b = d.bereitschaft, kalender.isDate(b.am, inSameDayAs: eintrag.date) {
            liste.append(Messwert(name: "Bereitschaft", wert: zahl(b.wert), einheit: "von 100", tag: "heute"))
        }
        if let s = d.schlaf {
            let minuten = Int((s.wert * 60).rounded())
            liste.append(Messwert(name: "Schlaf", wert: "\(minuten / 60):" + String(format: "%02d", minuten % 60), einheit: "h", tag: tag(s.am)))
        }
        if let p = d.ruhepuls { liste.append(Messwert(name: "Ruhepuls", wert: zahl(p.wert), einheit: "bpm", tag: tag(p.am))) }
        if let h = d.hrv { liste.append(Messwert(name: "HRV", wert: zahl(h.wert), einheit: "ms", tag: tag(h.am))) }
        if schritteHeute == nil, let s = d.schritteTag {
            liste.append(Messwert(name: "Schritte", wert: zahl(s.wert), einheit: "", tag: tag(s.am)))
        }
        return liste
    }

    private func zahl(_ w: Double) -> String {
        Int(w.rounded()).formatted(.number.locale(Locale(identifier: "de_DE")))
    }
    private func tag(_ d: Date) -> String {
        let kalender = Calendar.current
        let tage = kalender.dateComponents([.day], from: kalender.startOfDay(for: d), to: kalender.startOfDay(for: eintrag.date)).day ?? 0
        if tage <= 0 { return "heute" }
        if tage == 1 { return "gestern" }
        let f = DateFormatter(); f.locale = Locale(identifier: "de_DE"); f.dateFormat = "d.M."
        return f.string(from: d)
    }
}

private struct Haupt: View {
    let wert: Messwert
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(wert.name) \(wert.tag)").font(.caption.weight(.semibold)).foregroundStyle(Farbe.tinte2).lineLimit(1)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(wert.wert).font(.system(size: 40, weight: .semibold)).fontWidth(.condensed).monospacedDigit()
                    .foregroundStyle(Farbe.tinte).widgetAccentable()
                if !wert.einheit.isEmpty { Text(wert.einheit).font(.caption).foregroundStyle(Farbe.tinte2) }
            }
            .lineLimit(1).minimumScaleFactor(0.6)
            if let anteil = wert.anteil {
                ProgressView(value: anteil).tint(Farbe.moos).widgetAccentable()
                    .accessibilityLabel("Tagesziel")
            }
        }
    }
}

private struct NebenZeile: View {
    let wert: Messwert
    let mitTag: Bool
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            VStack(alignment: .leading, spacing: 0) {
                Text(wert.name).font(.caption).foregroundStyle(Farbe.tinte2)
                // Im großen Format steht der Tag dabei, sobald der Wert nicht von heute ist.
                if mitTag, wert.tag != "heute" { Text(wert.tag).font(.caption2).foregroundStyle(Farbe.tinte2) }
            }
            Spacer(minLength: 4)
            Text(wert.einheit.isEmpty || !mitTag ? wert.wert : "\(wert.wert) \(wert.einheit)")
                .font(.subheadline.weight(.semibold)).monospacedDigit().foregroundStyle(Farbe.tinte)
        }
        .lineLimit(1).minimumScaleFactor(0.8)
    }
}

private struct Hinweis: View {
    let titel: String
    let text: String
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(titel).font(.headline).foregroundStyle(Farbe.tinte)
            Text(text).font(.caption).foregroundStyle(Farbe.tinte2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

// MARK: - Widget „Habits“

struct HabitAbhakenIntent: AppIntent {
    static var title: LocalizedStringResource = "Habit abhaken"
    static var isDiscoverable: Bool { false }

    @Parameter(title: "Habit") var habit: String
    @Parameter(title: "Tag") var tag: String
    @Parameter(title: "Erledigt") var erledigt: Bool

    init() {}
    init(habit: UUID, tag: String, erledigt: Bool) {
        self.habit = habit.uuidString
        self.tag = tag
        self.erledigt = erledigt
    }

    func perform() async throws -> some IntentResult {
        if let id = UUID(uuidString: habit) {
            try WidgetAblage.klickMerken(habit: id, tag: tag, erledigt: erledigt)
        }
        return .result()
    }
}

struct HabitsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "PebbleHabits", provider: PebbleZeitplan()) { eintrag in
            HabitsAnsicht(eintrag: eintrag).containerBackground(Farbe.flaeche, for: .widget)
        }
        .configurationDisplayName("Habits")
        .description("Gewohnheiten direkt auf dem Home-Bildschirm abhaken.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

private struct HabitsAnsicht: View {
    let eintrag: PebbleEintrag
    @Environment(\.widgetFamily) private var groesse

    var body: some View {
        let habits = eintrag.daten?.habits ?? []
        let heute = WidgetAblage.tagSchluessel(eintrag.date)
        let platz = groesse == .systemLarge ? 8 : 3
        if habits.isEmpty {
            Hinweis(titel: "Noch keine Habits", text: "In Pebble unter „Trends“ → „Habits“ anlegen.")
        } else {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("\(habits.filter { $0.tage.contains(heute) }.count) von \(habits.count) erledigt")
                    Spacer(minLength: 4)
                    if habits.count > platz { Text("+\(habits.count - platz)") }
                }
                .font(.caption.weight(.semibold)).foregroundStyle(Farbe.tinte2).lineLimit(1)
                VStack(spacing: 4) {
                    ForEach(habits.prefix(platz)) { h in
                        HabitZeile(habit: h, heute: heute, vortage: groesse == .systemSmall ? [] : vortage)
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    /// Die sechs Tage vor heute, ältester zuerst.
    private var vortage: [String] {
        (1...6).reversed().compactMap { Calendar.current.date(byAdding: .day, value: -$0, to: eintrag.date) }
            .map(WidgetAblage.tagSchluessel)
    }
}

private struct HabitZeile: View {
    let habit: WidgetHabit
    let heute: String
    let vortage: [String]

    var body: some View {
        let farbe = Farbe.habit(habit.farbe)
        let fertig = habit.tage.contains(heute)
        // Die ganze Zeile ist antippbar, nicht nur das Kästchen.
        Button(intent: HabitAbhakenIntent(habit: habit.id, tag: heute, erledigt: !fertig)) {
            HStack(spacing: 4) {
                Text(habit.name).font(.subheadline.weight(.medium)).foregroundStyle(Farbe.tinte)
                    .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                ForEach(vortage, id: \.self) { tag in
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(farbe.opacity(habit.tage.contains(tag) ? 1 : 0.15))
                        .frame(width: 16, height: 16)
                }
                Image(systemName: "checkmark").font(.footnote.weight(.bold))
                    .foregroundStyle(fertig ? Farbe.flaeche : farbe.opacity(0.45))
                    .frame(width: 28, height: 28)
                    .background(farbe.opacity(fertig ? 1 : 0.15), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .padding(.leading, vortage.isEmpty ? 0 : 4)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(habit.name), heute \(fertig ? "erledigt" : "offen")")
    }
}
// Ende Version 1
