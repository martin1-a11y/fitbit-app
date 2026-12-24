// Version 1 · Gewicht zum Selbsteintragen: Zusatz zu Pebble (Stand ac1b90f)
// Speicher: UserDefaults „fitbitTimer.gewicht“, je Tag ein Wert in kg ("2026-01-31": 78.4). Die Kachel steht in Startseite.swift.

import Charts
import SwiftUI

final class GewichtSpeicher: ObservableObject {
    static let shared = GewichtSpeicher()
    private static let schluessel = "fitbitTimer.gewicht"
    static let grenzen: ClosedRange<Double> = 20...400
    @Published private(set) var tage: [String: Double]

    private init() {
        tage = UserDefaults.standard.data(forKey: Self.schluessel).flatMap { try? JSONDecoder().decode([String: Double].self, from: $0) } ?? [:]
    }
    func setzen(_ kg: Double?, am tag: Date) {
        tage[HabitDatum.schluessel(tag)] = kg
        if let daten = try? JSONEncoder().encode(tage) { UserDefaults.standard.set(daten, forKey: Self.schluessel) }
    }
    /// Nach Tag sortiert, ältester zuerst.
    func messungen(vorschau: Bool) -> [Gewichtsmessung] {
        if vorschau { return (0..<9).reversed().map { Gewichtsmessung(tag: tagVor($0 * 4), kg: 78.2 + Double($0) * 0.25 + Double($0 % 3) * 0.3) } }
        return tage.compactMap { s, kg in HabitDatum.datum(s).map { Gewichtsmessung(tag: $0, kg: kg) } }.sorted { $0.tag < $1.tag }
    }
}

struct Gewichtsmessung: Identifiable, Equatable {
    let tag: Date
    let kg: Double
    var id: Date { tag }
}

func gewichtText(_ kg: Double) -> String { kg.formatted(.number.precision(.fractionLength(1)).grouping(.never).locale(Sprache.locale)) }

/// Eintragen, ändern oder löschen.
struct GewichtEintragen: View {
    @EnvironmentObject private var library: AppStore
    @ObservedObject private var speicher = GewichtSpeicher.shared
    @Environment(\.dismiss) private var dismiss
    @State private var tag: Date
    @State private var text: String
    @FocusState private var tippen: Bool
    private let alterTag: Date?

    /// Ohne Messung: neuer Eintrag für heute, vorbelegt mit dem letzten Gewicht.
    init(_ messung: Gewichtsmessung? = nil) {
        let letzte = GewichtSpeicher.shared.messungen(vorschau: false).last
        _tag = State(initialValue: messung?.tag ?? Date())
        _text = State(initialValue: (messung ?? letzte).map { gewichtText($0.kg) } ?? "")
        alterTag = messung?.tag
    }
    private var kg: Double? {
        guard let wert = Double(text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")), GewichtSpeicher.grenzen.contains(wert) else { return nil }
        return (wert * 10).rounded() / 10
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 14) {
                        schritt("minus", -0.1)
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            TextField("0,0", text: $text).keyboardType(.decimalPad).focused($tippen)
                                .font(.figure(56)).monospacedDigit().multilineTextAlignment(.trailing).fixedSize()
                            Text("kg").font(.headline).foregroundStyle(Tone.ink2)
                        }
                        .frame(maxWidth: .infinity)
                        schritt("plus", 0.1)
                    }
                    .padding(.vertical, 6)
                    DatePicker(T("Day", "Tag"), selection: $tag, in: ...Date(), displayedComponents: .date)
                } footer: { Text(T("One value per day. A new one replaces the old one.", "Ein Wert je Tag. Ein neuer ersetzt den alten.")) }
                if let alterTag {
                    Button(T("Delete entry", "Eintrag löschen"), role: .destructive) { speicher.setzen(nil, am: alterTag); dismiss() }
                }
            }
            .surfaceRows()
            .navigationTitle(T("Weight", "Gewicht")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(T("Cancel", "Abbrechen")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(T("Save", "Sichern")) { sichern() }.fontWeight(.semibold).disabled(kg == nil || library.preview)
                }
            }
            .onAppear { tippen = text.isEmpty }
        }
        .presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
    }
    private func sichern() {
        guard let kg else { return }
        // Tag geändert: den alten Eintrag nicht doppelt stehen lassen
        if let alterTag, !Calendar.current.isDate(alterTag, inSameDayAs: tag) { speicher.setzen(nil, am: alterTag) }
        speicher.setzen(kg, am: tag)
        dismiss()
    }
    private func schritt(_ symbol: String, _ um: Double) -> some View {
        Button { if let kg { text = gewichtText(min(max(kg + um, GewichtSpeicher.grenzen.lowerBound), GewichtSpeicher.grenzen.upperBound)) } } label: {
            Image(systemName: symbol).font(.headline).foregroundStyle(Tone.moss).frame(width: 44, height: 44).background(Tone.mossSoft, in: Circle())
        }
        .buttonStyle(.plain).buttonRepeatBehavior(.enabled).disabled(kg == nil)
        .accessibilityLabel(um < 0 ? T("Less", "Weniger") : T("More", "Mehr"))
    }
}

/// Verlauf als Linie. Der Ausschnitt richtet sich nach den Werten, nicht nach 0.
struct GewichtDiagramm: View {
    let messungen: [Gewichtsmessung]
    let von: Date
    var achsen = true

    var body: some View {
        let werte = messungen.map(\.kg)
        let tief = (werte.min() ?? 70) - 0.8, hoch = (werte.max() ?? 80) + 0.8
        Chart(messungen) { m in
            LineMark(x: .value("Tag", m.tag), y: .value("kg", m.kg)).foregroundStyle(Tone.moss).lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            PointMark(x: .value("Tag", m.tag), y: .value("kg", m.kg)).foregroundStyle(Tone.moss).symbolSize(m == messungen.last ? 50 : achsen ? 18 : 0)
        }
        .chartXScale(domain: von...tagVor(-1)).chartYScale(domain: tief...hoch)
        .chartXAxis {
            if achsen {
                AxisMarks(values: .automatic(desiredCount: 4)) { wert in
                    // Feste Breite, sonst kürzt das Diagramm das letzte Datum am Rand
                    AxisValueLabel(anchor: .top, collisionResolution: .disabled) {
                        if let d = wert.as(Date.self) { Text(d.formatted(.dateTime.day().month(.abbreviated).locale(Sprache.locale))).font(.caption2).foregroundStyle(Tone.ink2).fixedSize() }
                    }
                }
            }
        }
        .chartYAxis {
            if achsen {
                AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { wert in
                    AxisGridLine().foregroundStyle(Tone.hairline)
                    AxisValueLabel { if let v = wert.as(Double.self) { Text(gewichtText(v)).font(.caption2).foregroundStyle(Tone.ink2) } }
                }
            }
        }
        .accessibilityLabel(T("Weight over time", "Gewicht im Verlauf"))
    }
}

/// Seite hinter der Kachel.
struct GewichtSeite: View {
    @EnvironmentObject private var library: AppStore
    @ObservedObject private var speicher = GewichtSpeicher.shared
    @State private var wochen = 12
    @State private var neu = false
    @State private var bearbeiten: Gewichtsmessung?

    var body: some View {
        let alle = speicher.messungen(vorschau: library.preview)
        // 0 = alles
        let von = wochen == 0 ? min(alle.first?.tag ?? tagVor(27), tagVor(27)) : tagVor(wochen * 7 - 1)
        let sichtbar = alle.filter { $0.tag >= von }
        Card {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(alle.last.map { gewichtText($0.kg) } ?? "—").font(.figure(56)).monospacedDigit()
                if !alle.isEmpty { Text("kg").font(.footnote).foregroundStyle(Tone.ink2) }
                Spacer()
                if let erste = sichtbar.first, let letzte = sichtbar.last, erste != letzte {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text((letzte.kg - erste.kg).formatted(.number.precision(.fractionLength(1)).sign(strategy: .always(includingZero: false)).locale(Sprache.locale)) + " kg")
                            .font(.subheadline.weight(.semibold)).monospacedDigit()
                        Text(T("in this period", "in diesem Zeitraum")).font(.caption).foregroundStyle(Tone.ink2)
                    }
                }
            }
            Text(alle.last.map { tagName($0.tag) } ?? T("No entry yet", "Noch nichts eingetragen")).font(.footnote).foregroundStyle(Tone.ink2)
            if !alle.isEmpty {
                GewichtDiagramm(messungen: sichtbar, von: von).frame(height: 200).padding(.top, 14)
                Picker(T("Period", "Zeitraum"), selection: $wochen) {
                    Text(T("4 weeks", "4 Wochen")).tag(4); Text(T("12 weeks", "12 Wochen")).tag(12); Text(T("All", "Alles")).tag(0)
                }
                .pickerStyle(.segmented).padding(.top, 14)
            }
            PillButton(title: T("Log weight", "Gewicht eintragen"), symbol: "plus", prominent: true) { neu = true }.padding(.top, 16)
        }
        .sheet(isPresented: $neu) { GewichtEintragen() }
        .sheet(item: $bearbeiten) { GewichtEintragen($0) }
        if !alle.isEmpty {
            Card {
                Eyebrow(T("Entries", "Einträge"))
                LazyVStack(spacing: 0) {
                    ForEach(alle.reversed()) { m in
                        Button { bearbeiten = m } label: {
                            HStack {
                                Text(tagName(m.tag)).font(.subheadline)
                                Spacer()
                                Text(gewichtText(m.kg) + " kg").font(.subheadline.weight(.semibold)).monospacedDigit()
                                Image(systemName: "chevron.right").font(.caption2.weight(.semibold)).foregroundStyle(Tone.ink3)
                            }
                            .padding(.vertical, 11).contentShape(Rectangle()).foregroundStyle(Tone.ink)
                        }
                        .buttonStyle(PressStyle()).disabled(library.preview)
                        if m != alle.first { Divider().overlay(Tone.hairline) }
                    }
                }
                .padding(.top, 6)
            }
        }
    }
}
// Ende Version 1
