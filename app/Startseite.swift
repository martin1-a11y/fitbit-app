// Version 6 · „Heute“ zum Selberbauen: Zusatz zu Pebble (Stand ac1b90f), ersetzt dort den TodayScreen
//
// - Kacheln flach (halbe Breite, halb so hoch wie klein), klein (halbe Breite) oder breit. „Anpassen“ ganz unten: halten und ziehen verschiebt, die Ecke unten rechts
//   ändert die Größe, Minus entfernt, „Hinzufügen“ zeigt alles, was noch nicht auf der Seite ist
// - Antippen öffnet je Kachel eine eigene Seite (KachelSeite), nicht den Reiter „Trends“
// - Gemerkt in „fitbitTimer.startseite“ als „schritte:breit|puls:klein“, „-“ = alles entfernt
// Neue Kachel: Fall in `Kachel` anlegen, dann sagt der Compiler, wo noch etwas fehlt.

import Charts
import Combine
import SwiftUI

// MARK: - Welche Kacheln es gibt

/// Die Namen der Fälle sind gespeichert, also nicht umbenennen.
enum Kachel: String, CaseIterable, Identifiable {
    case schritte, schlaf, puls, akku, ruhepuls, hrv, schlafmitte, koerper, erholung, training, habits, wecker, gewicht,
         timer, gym, letztes, schlafqualitaet, wochenschritte, form
    var id: String { rawValue }

    var titel: String {
        switch self {
        case .schritte: return T("Steps", "Schritte")
        case .schlaf: return T("Sleep", "Schlaf")
        case .puls: return T("Heart rate", "Puls")
        case .akku: return T("Battery", "Akku")
        case .ruhepuls: return MetricKind.restingPulse.short
        case .hrv: return MetricKind.hrvSDNN.short
        case .schlafmitte: return MetricKind.sleepMidpoint.short
        case .koerper: return T("Body signals", "Körperwerte")
        case .erholung: return T("Readiness", "Erholung")
        case .training: return "Training"
        case .habits: return "Habits"
        case .wecker: return T("Next alarm", "Nächster Wecker")
        case .gewicht: return T("Weight", "Gewicht")
        case .timer: return T("Band timer", "Fitbit-Timer")
        case .gym: return "Gym"
        case .letztes: return T("Last session", "Letztes Training")
        case .schlafqualitaet: return T("Sleep quality", "Schlafqualität")
        case .wochenschritte: return T("Steps this week", "Schritte, 7 Tage")
        case .form: return "Form"
        }
    }
    /// Für die kleinen und flachen Kacheln.
    var kurz: String {
        switch self {
        case .wecker: return T("Alarm", "Wecker")
        case .timer: return "Timer"
        case .letztes: return T("Last", "Zuletzt")
        case .schlafqualitaet: return T("Quality", "Qualität")
        case .wochenschritte: return T("Avg steps", "Ø Schritte")
        default: return titel
        }
    }
    var symbol: String {
        switch self {
        case .schritte: return "figure.walk"
        case .timer: return "timer"
        case .gym: return "dumbbell.fill"
        case .letztes: return "figure.run"
        case .schlafqualitaet: return "moon.zzz.fill"
        case .wochenschritte: return "chart.bar.fill"
        case .form: return "waveform.path.ecg"
        case .schlaf: return "bed.double.fill"
        case .puls: return "heart.fill"
        case .akku: return "battery.75percent"
        case .ruhepuls: return "heart"
        case .hrv: return "waveform.path.ecg"
        case .schlafmitte: return "moon.stars.fill"
        case .koerper: return "person.fill"
        case .erholung: return "leaf.fill"
        case .training: return "figure.run"
        case .habits: return "checkmark.circle.fill"
        case .wecker: return "alarm.fill"
        case .gewicht: return "scalemass.fill"
        }
    }
    var farbe: Color {
        switch self {
        case .schlaf, .schlafmitte, .schlafqualitaet: return Schlafphase.leicht.farbe
        case .puls, .ruhepuls: return Tone.heart
        default: return Tone.moss
        }
    }
}

extension Kachel {
    /// Abschnitte unter „Kachel hinzufügen“. Jede Kachel gehört in genau einen.
    static var gruppen: [(name: String, kacheln: [Kachel])] {
        [(T("Sleep", "Schlaf"), [.schlaf, .schlafqualitaet, .schlafmitte]),
         (T("Heart and body", "Herz und Körper"), [.puls, .ruhepuls, .hrv, .koerper, .erholung, .gewicht]),
         (T("Movement", "Bewegung"), [.schritte, .wochenschritte, .training, .letztes, .gym, .form]),
         (T("Everyday and band", "Alltag und Armband"), [.habits, .timer, .wecker, .akku])]
    }
}

/// flach = halb so hoch wie klein, zwei passen übereinander in eine kleine. Die Namen sind gespeichert.
enum Kachelgroesse: String, CaseIterable {
    case flach, klein, breit
    var name: String { rawValue }
    var anzeige: String {
        switch self {
        case .flach: return T("Flat", "Flach")
        case .klein: return T("Small", "Klein")
        case .breit: return T("Wide", "Breit")
        }
    }
    /// „schmal“ hieß die Größe kurz in Version 1.1.107 (hochkant).
    static func lesen(_ name: String?) -> Kachelgroesse { name == "schmal" ? .flach : name.flatMap { Kachelgroesse(rawValue: $0) } ?? .klein }
}

struct Feld: Identifiable, Equatable {
    let art: Kachel
    var groesse: Kachelgroesse
    var id: Kachel { art }
    init(art: Kachel, groesse: Kachelgroesse) { self.art = art; self.groesse = groesse }
    init(art: Kachel, breit: Bool) { self.init(art: art, groesse: breit ? .breit : .klein) }

    static let standard: [Feld] = [Feld(art: .schritte, breit: true), Feld(art: .puls, breit: false), Feld(art: .akku, breit: false), Feld(art: .schlaf, breit: true),
                                   Feld(art: .koerper, breit: true), Feld(art: .training, breit: true), Feld(art: .wecker, breit: true), Feld(art: .gewicht, breit: false)]
    static let schluessel = "fitbitTimer.startseite"

    /// Gespeicherte Seite. Die Kachel „Gewicht“ kam später dazu und wird einmal hinten angehängt, danach entscheidet der Nutzer.
    static func laden() -> [Feld] {
        let ablage = UserDefaults.standard
        var liste = lesen(ablage.string(forKey: schluessel))
        guard !ablage.bool(forKey: "fitbitTimer.gewichtKachel") else { return liste }
        ablage.set(true, forKey: "fitbitTimer.gewichtKachel")
        if !liste.contains(where: { $0.art == .gewicht }) {
            liste.append(Feld(art: .gewicht, breit: false))
            ablage.set(text(liste), forKey: schluessel)
        }
        return liste
    }
    static func lesen(_ text: String?) -> [Feld] {
        guard let text, !text.isEmpty else { return standard }
        var liste: [Feld] = []
        for teil in text.split(separator: "|") {
            let t = teil.split(separator: ":")
            if let art = t.first.flatMap({ Kachel(rawValue: String($0)) }), !liste.contains(where: { $0.art == art }) {
                liste.append(Feld(art: art, groesse: Kachelgroesse.lesen(t.count > 1 ? String(t[1]) : nil)))
            }
        }
        return liste
    }
    static func text(_ liste: [Feld]) -> String {
        liste.isEmpty ? "-" : liste.map { "\($0.art.rawValue):\($0.groesse.name)" }.joined(separator: "|")
    }
}

// MARK: - Seite „Heute“

struct TodayScreen: View {
    @EnvironmentObject private var band: BandConnection
    @EnvironmentObject private var library: AppStore
    @State private var felder = Feld.laden()
    @State private var anpassen = false
    @State private var auswahl = false
    @State private var standardFrage = false
    // Verschieben: gezogene Kachel, Lage aller Kacheln und des Fingers (Klassen, damit nicht bei jedem Schritt alles neu gezeichnet wird)
    @State private var gezogen: Kachel?
    @State private var rahmen = KachelRahmen()
    @State private var finger = Fingerort()
    // Was sich öffnen kann
    @State private var offen: Kachel?
    @State private var wecker = false
    @State private var editingGoal = false
    @State private var sessionOpen = false
    @State private var logging = false
    @State private var wiegen = false
    @State private var gym = false
    @State private var training: UUID?
    @State private var methods = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    kopf
                    if !band.keysReady && !library.preview { KeyNeededCard() }
                    raster
                    fuss
                }
                .padding(.horizontal, 16).padding(.bottom, 28)
            }
            .screenBackground()
            .navigationTitle(T("Today", "Heute"))
            .toolbarTitleDisplayMode(.inlineLarge)  // großer Titel in der Symbolleisten-Zeile, sonst bleibt darüber eine leere Zeile
            .navigationDestination(item: $offen) { KachelSeite(art: $0) }
            .navigationDestination(item: $training) { TrainingSeite(id: $0) }
            .toolbar {
                if anpassen {
                    ToolbarItem(placement: .topBarTrailing) { Button(T("Add tile", "Kachel hinzufügen"), systemImage: "plus") { auswahl = true } }
                    ToolbarItem(placement: .confirmationAction) { Button(T("Done", "Fertig")) { fertig() } }
                } else if let prozent = band.deviceInfo?.batteryPercent {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { offen = .akku } label: { AkkuAnzeige(prozent: prozent) }.accessibilityLabel(T("Band battery", "Akku vom Armband")).accessibilityValue("\(prozent) %")
                    }
                }
            }
            .refreshable {
                async let google: Void = GoogleHealth.shared.abrufen()
                if band.canStart { _ = await band.run { band.start() } }
                await google
            }
            .sheet(isPresented: $auswahl) { KachelAuswahl(felder: $felder) }
            .sheet(isPresented: $wecker) { AlarmsScreen().presentationDragIndicator(.visible) }
            .sheet(isPresented: $gym) { GymScreen().presentationDragIndicator(.visible) }
            .sheet(isPresented: $editingGoal) { GoalSheet() }
            .sheet(isPresented: $logging) { LogWorkoutSheet() }
            .sheet(isPresented: $wiegen) { GewichtEintragen() }
            .sheet(isPresented: $methods) { NavigationStack { MethodsScreen() } }
            .fullScreenCover(isPresented: $sessionOpen) { SessionScreen() }
        }
        .onAppear { FitbitTimer.aufraeumen() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in FitbitTimer.aufraeumen() }
        .onChange(of: felder) { _, neu in UserDefaults.standard.set(Feld.text(neu), forKey: Feld.schluessel) }
        .sensoryFeedback(.impact(weight: .light), trigger: felder)
        .sensoryFeedback(.impact(weight: .medium), trigger: gezogen) { _, neu in neu != nil }
    }

    private var kopf: some View {
        HStack {
            Text(datumText(Date(), .dateTime.weekday(.abbreviated)).replacingOccurrences(of: ".", with: "") + ", " + datumText(Date(), .dateTime.day().month(.wide)))  // „Do, 24. Dezember“
                .font(.subheadline).foregroundStyle(Tone.ink2)
            Spacer()
            StatusChip()
        }
        .padding(.top, 2)
    }

    private var aktionen: KachelAktionen {
        KachelAktionen(oeffnen: oeffnen,
                       ziel: $editingGoal, einheit: $sessionOpen, eintragen: $logging, wiegen: $wiegen, methoden: $methods)
    }

    private func oeffnen(_ art: Kachel) {
        switch art {
        case .wecker: wecker = true
        case .gym: gym = true
        case .letztes:
            if let letztes = library.data.workouts.max(by: { $0.date < $1.date }) { training = letztes.id } else { offen = .training }
        default: offen = art
        }
    }

    private var raster: some View {
        KachelRaster {
            ForEach(felder) { feld in
                KachelInhalt(art: feld.art, groesse: feld.groesse, aktionen: aktionen)
                    .allowsHitTesting(!anpassen)
                    .opacity(gezogen == feld.art ? 0 : 1)
                    .overlay { if anpassen { bearbeiten(feld) } }
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("raster")) } action: { rahmen.felder[feld.art] = $0 }
                    .transition(.scale(scale: 0.85).combined(with: .opacity))
                    .layoutValue(key: KachelMass.self, value: feld.groesse)
            }
        }
        .coordinateSpace(.named("raster"))
        .overlay(alignment: .topLeading) {
            if let gezogen, let feld = felder.first(where: { $0.art == gezogen }) {
                Schwebend(finger: finger) { KachelInhalt(art: feld.art, groesse: feld.groesse, aktionen: aktionen) }
            }
        }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { rahmen.ursprung = $0.origin; rahmen.breite = $0.width }
    }

    @ViewBuilder private var fuss: some View {
        if anpassen {
            VStack(spacing: 14) {
                Text(T("Hold and drag to move, use the corner to change the size.", "Halten und ziehen verschiebt, die Ecke ändert die Größe."))
                    .font(.caption).foregroundStyle(Tone.ink2).multilineTextAlignment(.center)
                HStack(spacing: 10) {
                    PillButton(title: T("Add", "Hinzufügen"), symbol: "plus") { auswahl = true }
                    PillButton(title: T("Done", "Fertig"), prominent: true) { fertig() }
                }
                Button(T("Restore default", "Standard wiederherstellen")) { standardFrage = true }
                    .font(.caption).foregroundStyle(Tone.ink2).buttonStyle(PressStyle())
                    .confirmationDialog(T("Restore the default layout?", "Standard-Anordnung wiederherstellen?"), isPresented: $standardFrage, titleVisibility: .visible) {
                        Button(T("Restore", "Wiederherstellen"), role: .destructive) { withAnimation(.snappy) { felder = Feld.standard } }
                    }
            }
            .frame(maxWidth: .infinity).padding(.top, 8)
        } else {
            // Bewusst unscheinbar (Wunsch des Nutzers)
            Button { withAnimation(.snappy) { anpassen = true } } label: {
                Text(T("Customize", "Anpassen")).font(.caption).foregroundStyle(Tone.ink3)
                    .padding(.horizontal, 24).padding(.vertical, 10).contentShape(Rectangle())
            }
            .buttonStyle(PressStyle()).frame(maxWidth: .infinity)
        }
    }
    private func fertig() { withAnimation(.snappy) { anpassen = false } }

    // MARK: Anpassen

    private func bearbeiten(_ feld: Feld) -> some View {
        ZStack {
            Ziehflaeche(beginn: { anfassen(feld.art, $0) }, bewegt: ziehen, ende: loslassen)
                .accessibilityElement().accessibilityLabel(T("Move \(feld.art.titel)", "\(feld.art.titel) verschieben"))
                .accessibilityAction(named: T("Move up", "Nach vorn")) { ruecken(feld.art, -1) }
                .accessibilityAction(named: T("Move down", "Nach hinten")) { ruecken(feld.art, 1) }
            if gezogen != feld.art {
                Button { withAnimation(.snappy) { felder.removeAll { $0.art == feld.art } } } label: {
                    Image(systemName: "minus").font(.caption.weight(.heavy)).foregroundStyle(Tone.surface)
                        .frame(width: 24, height: 24).background(Tone.ink, in: Circle())
                        .overlay(Circle().stroke(Tone.canvas, lineWidth: 2))
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(PressStyle()).offset(x: -15, y: -15)
                .accessibilityLabel(T("Remove \(feld.art.titel)", "\(feld.art.titel) entfernen"))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                Groessengriff(groesse: feld.groesse) { neu in
                    guard let i = felder.firstIndex(where: { $0.art == feld.art }) else { return }
                    withAnimation(.snappy) { felder[i].groesse = neu }
                }
                .accessibilityValue(feld.groesse.anzeige)
                .accessibilityLabel(T("Change size of \(feld.art.titel)", "Größe von \(feld.art.titel) ändern"))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            }
        }
    }

    private func imRaster(_ fenster: CGPoint) -> CGPoint { CGPoint(x: fenster.x - rahmen.ursprung.x, y: fenster.y - rahmen.ursprung.y) }

    private func anfassen(_ art: Kachel, _ fenster: CGPoint) {
        guard let lage = rahmen.felder[art] else { return }
        let ort = imRaster(fenster)
        rahmen.zug += 1; rahmen.letztesZiel = nil
        finger.griff = CGSize(width: lage.midX - ort.x, height: lage.midY - ort.y)
        finger.groesse = lage.size
        finger.mitte = CGPoint(x: lage.midX, y: lage.midY)
        gezogen = art
        withAnimation(.snappy(duration: 0.2)) { finger.gehoben = true }
    }

    private func ziehen(_ fenster: CGPoint) {
        guard let art = gezogen, finger.gehoben else { return }
        let ort = imRaster(fenster)
        finger.mitte = CGPoint(x: ort.x + finger.griff.width, y: ort.y + finger.griff.height)
        // Nach jedem Tausch kurz warten, bis die anderen Kacheln an ihrem Platz sind
        guard CACurrentMediaTime() - rahmen.letzterTausch > 0.3, let von = felder.firstIndex(where: { $0.art == art }) else { return }
        if felder[von].groesse == .flach, let darueber = luecke(ort, ohne: art), let nach = felder.firstIndex(where: { $0.art == darueber }) {
            rahmen.letztesZiel = nil; rahmen.letzterTausch = CACurrentMediaTime()
            withAnimation(.snappy(duration: 0.25)) { felder.move(fromOffsets: IndexSet(integer: von), toOffset: nach + 1) }
            return
        }
        guard let ziel = zielkachel(ort) else { return }
        if ziel == art { rahmen.letztesZiel = nil; return }
        // Dieselbe Kachel erst wieder, wenn der Finger sie verlassen hat, sonst zappelt es zwischen klein und breit
        guard ziel != rahmen.letztesZiel, let nach = felder.firstIndex(where: { $0.art == ziel }) else { return }
        rahmen.letztesZiel = ziel; rahmen.letzterTausch = CACurrentMediaTime()
        withAnimation(.snappy(duration: 0.25)) { felder.move(fromOffsets: IndexSet(integer: von), toOffset: nach > von ? nach + 1 : nach) }
    }

    /// Freier Platz unter einer einzelnen flachen Kachel: liefert die Kachel darüber.
    private func luecke(_ ort: CGPoint, ohne art: Kachel) -> Kachel? {
        let lagen = felder.compactMap { f in rahmen.felder[f.art].map { (feld: f, lage: $0) } }
        guard !lagen.contains(where: { $0.lage.contains(ort) }) else { return nil }
        return lagen.first { l in
            // Weiter weg als der normale Abstand, aber noch neben einer höheren Kachel derselben Zeile
            l.feld.groesse == .flach && l.feld.art != art && l.lage.minX <= ort.x && ort.x <= l.lage.maxX && ort.y > l.lage.maxY + 14
                && lagen.contains { abs($0.lage.minY - l.lage.minY) < 1 && $0.lage.maxY > ort.y }
        }?.feld.art
    }

    /// Kachel unter dem Finger. Im leeren Rest einer Zeile zählt ihre letzte Kachel, über und unter allem die erste und letzte.
    private func zielkachel(_ ort: CGPoint) -> Kachel? {
        let lagen = felder.compactMap { f in rahmen.felder[f.art].map { (art: f.art, lage: $0) } }
        if let treffer = lagen.first(where: { $0.lage.contains(ort) }) { return treffer.art }
        if let daneben = lagen.last(where: { $0.lage.minY <= ort.y && ort.y <= $0.lage.maxY }) {
            return ort.x > daneben.lage.maxX && daneben.lage.maxX < rahmen.breite - 1 ? daneben.art : nil
        }
        if let erste = lagen.first, ort.y < erste.lage.minY { return erste.art }
        if let letzte = lagen.last, ort.y > letzte.lage.maxY { return letzte.art }
        return nil
    }

    private func loslassen() {
        guard let art = gezogen else { return }
        let zug = rahmen.zug
        withAnimation(.snappy(duration: 0.25)) {
            if let lage = rahmen.felder[art] { finger.mitte = CGPoint(x: lage.midX, y: lage.midY) }
            finger.gehoben = false
        } completion: {
            if zug == rahmen.zug { gezogen = nil }
        }
    }

    private func ruecken(_ art: Kachel, _ um: Int) {
        guard let i = felder.firstIndex(where: { $0.art == art }), felder.indices.contains(i + um) else { return }
        withAnimation(.snappy) { felder.swapAt(i, i + um) }
    }
}

private final class KachelRahmen {
    var felder: [Kachel: CGRect] = [:]
    var ursprung: CGPoint = .zero
    var breite: CGFloat = 0
    var letztesZiel: Kachel?
    var letzterTausch: TimeInterval = 0
    var zug = 0
}

private final class Fingerort: ObservableObject {
    @Published var mitte: CGPoint = .zero
    @Published var gehoben = false
    var griff: CGSize = .zero
    var groesse: CGSize = .zero
}

/// Die gezogene Kachel unter dem Finger. Ihr Platz im Raster bleibt solange leer.
private struct Schwebend<Inhalt: View>: View {
    @ObservedObject var finger: Fingerort
    @ViewBuilder let inhalt: Inhalt
    var body: some View {
        inhalt.frame(width: finger.groesse.width, height: finger.groesse.height)
            .scaleEffect(finger.gehoben ? 1.04 : 1)
            .shadow(color: .black.opacity(finger.gehoben ? 0.25 : 0), radius: 18, y: 8)
            .position(finger.mitte)
            .allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// Bogen an der Ecke wie bei den iPhone-Widgets: nach unten und oben ziehen ändert die Höhe, zur Seite die Breite, Antippen schaltet reihum weiter.
private struct Groessengriff: View {
    let groesse: Kachelgroesse
    let aendern: (Kachelgroesse) -> Void
    @State private var basis: CGSize = .zero
    @State private var geaendert = false

    private func weiter() { aendern(groesse == .klein ? .breit : groesse == .breit ? .flach : .klein) }
    /// Nach der ersten Stufe braucht die nächste mehr Weg, sonst springt ein langer Zug gleich zwei Stufen.
    /// `platz`: so weit kommt der Finger nach rechts noch. In der rechten Spalte ist gleich der Bildschirmrand, da reicht weniger.
    private func ziehen(_ weg: CGSize, platz: CGFloat) {
        let x = weg.width - basis.width, y = weg.height - basis.height
        let weitX: CGFloat = geaendert ? 110 : 40, weitY: CGFloat = geaendert ? 80 : 30
        let rechts = geaendert ? weitX : min(weitX, max(8, platz * 0.6))
        let neu: Kachelgroesse
        switch groesse {
        case .flach where x > rechts && x > abs(y): neu = .breit
        case .flach where y > weitY: neu = .klein
        case .klein where x > rechts && x > abs(y): neu = .breit
        case .klein where y < -weitY: neu = .flach
        case .breit where x < -weitX: neu = .klein
        default: return
        }
        basis = weg; geaendert = true; aendern(neu)
    }

    var body: some View {
        Path { p in p.addArc(center: CGPoint(x: 20, y: 20), radius: 25, startAngle: .degrees(8), endAngle: .degrees(82), clockwise: false) }
            .stroke(Tone.ink2, style: StrokeStyle(lineWidth: 5, lineCap: .round))
            .frame(width: 46, height: 46).contentShape(Rectangle())
            // Ab dem ersten Punkt, sonst nimmt sich die Seite das Ziehen nach unten zum Scrollen
            .highPriorityGesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .global)
                    .onChanged { ziehen($0.translation, platz: UIScreen.main.bounds.width - $0.startLocation.x) }
                    .onEnded { zug in
                        if !geaendert, abs(zug.translation.width) < 10, abs(zug.translation.height) < 10 { weiter() }
                        basis = .zero; geaendert = false
                    }
            )
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { weiter() }
    }
}

/// Kurz halten, dann ziehen. UIKit-Geste, damit normales Scrollen weiter geht (wie `Fingerflaeche` bei den Diagrammen).
/// Am oberen und unteren Rand scrollt die Seite mit. Alle Orte in Fensterkoordinaten.
private struct Ziehflaeche: UIViewRepresentable {
    let beginn: (CGPoint) -> Void
    let bewegt: (CGPoint) -> Void
    let ende: () -> Void

    final class Coordinator: NSObject {
        var flaeche: Ziehflaeche
        private var takt: CADisplayLink?
        private var ort: CGPoint = .zero
        private weak var seite: UIScrollView?
        init(_ flaeche: Ziehflaeche) { self.flaeche = flaeche }

        @objc func halten(_ geste: UILongPressGestureRecognizer) {
            ort = geste.location(in: nil)
            switch geste.state {
            case .began:
                var oben = geste.view?.superview
                while let v = oben, !(v is UIScrollView) { oben = v.superview }
                seite = oben as? UIScrollView
                flaeche.beginn(ort)
                takt?.invalidate()
                takt = CADisplayLink(target: self, selector: #selector(weiter))
                takt?.add(to: .main, forMode: .common)
            case .changed: flaeche.bewegt(ort)
            case .ended, .cancelled, .failed: stoppen(); flaeche.ende()
            default: break
            }
        }
        @objc private func weiter() {
            if let seite {
                let y = seite.convert(ort, from: nil).y - seite.contentOffset.y
                let oben = seite.adjustedContentInset.top + 70, unten = seite.bounds.height - seite.adjustedContentInset.bottom - 70
                let schritt: CGFloat = y < oben ? -min(10, (oben - y) / 6) : y > unten ? min(10, (y - unten) / 6) : 0
                let tief = -seite.adjustedContentInset.top
                let hoch = max(tief, seite.contentSize.height + seite.adjustedContentInset.bottom - seite.bounds.height)
                let neu = min(max(seite.contentOffset.y + schritt, tief), hoch)
                if schritt != 0, neu != seite.contentOffset.y { seite.contentOffset.y = neu }
            }
            flaeche.bewegt(ort)
        }
        func stoppen() { takt?.invalidate(); takt = nil }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIView(context: Context) -> UIView {
        let ansicht = UIView()
        ansicht.backgroundColor = .clear
        let halten = UILongPressGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.halten))
        halten.minimumPressDuration = 0.18
        ansicht.addGestureRecognizer(halten)
        return ansicht
    }
    func updateUIView(_ ansicht: UIView, context: Context) { context.coordinator.flaeche = self }
    static func dismantleUIView(_ ansicht: UIView, coordinator: Coordinator) { coordinator.stoppen() }
}

// MARK: - Raster

private struct KachelMass: LayoutValueKey { static let defaultValue = Kachelgroesse.breit }

/// Zwei Spalten, der Reihe nach gefüllt. Eine breite Kachel nimmt beide und wird so hoch wie ihr Inhalt. In eine Spalte passt eine kleine
/// oder zwei flache übereinander. Stehen nur flache in einer Zeile, laufen sie nebeneinander, damit kein halbes Quadrat leer bleibt.
private struct KachelRaster: Layout {
    var abstand: CGFloat = 12
    var hoeheKlein: CGFloat = 160

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let breite = proposal.replacingUnspecifiedDimensions(by: CGSize(width: 360, height: 0)).width
        return CGSize(width: breite, height: lagen(breite, subviews).map(\.maxY).max() ?? 0)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (kachel, lage) in zip(subviews, lagen(bounds.width, subviews)) {
            kachel.place(at: CGPoint(x: bounds.minX + lage.minX, y: bounds.minY + lage.minY), anchor: .topLeading, proposal: ProposedViewSize(lage.size))
        }
    }
    private func lagen(_ breite: CGFloat, _ subviews: Subviews) -> [CGRect] {
        let halb = (breite - abstand) / 2, flach = (hoeheKlein - abstand) / 2
        var ergebnis = [CGRect](repeating: .zero, count: subviews.count), y: CGFloat = 0
        var spalten: [[Int]] = []
        func hoehe(_ i: Int, _ b: CGFloat) -> CGFloat { subviews[i].sizeThatFits(ProposedViewSize(width: b, height: nil)).height }
        func istFlach(_ i: Int) -> Bool { subviews[i][KachelMass.self] == .flach }

        func abschliessen() {
            guard !spalten.isEmpty else { return }
            let alle = spalten.flatMap { $0 }
            if alle.allSatisfy(istFlach) {
                let h = alle.map { hoehe($0, halb) }.reduce(flach, max)
                for (n, i) in alle.sorted().enumerated() {
                    ergebnis[i] = CGRect(x: CGFloat(n % 2) * (halb + abstand), y: y + CGFloat(n / 2) * (h + abstand), width: halb, height: h)
                }
                y += CGFloat((alle.count + 1) / 2) * (h + abstand)
            } else {
                let h = alle.map { istFlach($0) ? 2 * hoehe($0, halb) + abstand : hoehe($0, halb) }.reduce(hoeheKlein, max)
                for (s, spalte) in spalten.enumerated() {
                    for (n, i) in spalte.enumerated() {
                        let eigene = istFlach(i) ? (h - abstand) / 2 : h
                        ergebnis[i] = CGRect(x: CGFloat(s) * (halb + abstand), y: y + CGFloat(n) * (eigene + abstand), width: halb, height: eigene)
                    }
                }
                y += h + abstand
            }
            spalten = []
        }

        for i in subviews.indices {
            switch subviews[i][KachelMass.self] {
            case .breit:
                abschliessen()
                let h = hoehe(i, breite)
                ergebnis[i] = CGRect(x: 0, y: y, width: breite, height: h)
                y += h + abstand
            case .klein:
                if spalten.count == 2 { abschliessen() }
                spalten.append([i])
            case .flach:
                if let frei = spalten.firstIndex(where: { $0.count == 1 && istFlach($0[0]) }) { spalten[frei].append(i); continue }
                if spalten.count == 2 { abschliessen() }
                spalten.append([i])
            }
        }
        abschliessen()
        return ergebnis
    }
}

// MARK: - Hinzufügen

private struct KachelAuswahl: View {
    @Binding var felder: [Feld]
    @Environment(\.dismiss) private var dismiss
    @State private var groesse = Kachelgroesse.klein

    var body: some View {
        let fehlende = Kachel.allCases.filter { art in !felder.contains { $0.art == art } }
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if fehlende.isEmpty {
                        ContentUnavailableView(T("Everything is on Today", "Alles ist schon auf „Heute“"), systemImage: "checkmark.circle")
                    } else {
                        Picker(T("Size", "Größe"), selection: $groesse.animation(.snappy)) {
                            ForEach(Kachelgroesse.allCases, id: \.self) { Text($0.anzeige).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        ForEach(Kachel.gruppen, id: \.name) { gruppe in
                            let hier = gruppe.kacheln.filter(fehlende.contains)
                            if !hier.isEmpty {
                                VStack(alignment: .leading, spacing: 10) {
                                    Text(gruppe.name).font(.subheadline.weight(.semibold)).foregroundStyle(Tone.ink).padding(.leading, 4).accessibilityAddTraits(.isHeader)
                                    raster(hier)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                }
                .padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 28)
            }
            .screenBackground()
            .navigationTitle(T("Add tile", "Kachel hinzufügen")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(T("Done", "Fertig")) { dismiss() } } }
        }
        .presentationDragIndicator(.visible)
    }

    private func raster(_ kacheln: [Kachel]) -> some View {
        KachelRaster {
            ForEach(kacheln) { art in
                // Knopf liegt darüber statt außen herum, denn manche Kacheln haben selbst Knöpfe
                KachelInhalt(art: art, groesse: groesse, aktionen: .keine).allowsHitTesting(false).accessibilityHidden(true)
                    .overlay {
                        Button { withAnimation(.snappy) { felder.append(Feld(art: art, groesse: groesse)) } } label: {
                            Color.clear.contentShape(Rectangle())
                                .overlay(alignment: .topTrailing) {
                                    Image(systemName: "plus").font(.footnote.weight(.bold)).foregroundStyle(Tone.onMoss)
                                        .frame(width: 26, height: 26).background(Tone.moss, in: Circle())
                                        .overlay(Circle().stroke(Tone.canvas, lineWidth: 2)).offset(x: 7, y: -7)
                                }
                        }
                        .accessibilityLabel(T("Add \(art.titel)", "\(art.titel) hinzufügen"))
                    }
                .transition(.scale(scale: 0.85).combined(with: .opacity))
                .layoutValue(key: KachelMass.self, value: groesse)
            }
        }
    }
}

// MARK: - Inhalt der Kacheln

struct KachelAktionen {
    let oeffnen: (Kachel) -> Void
    let ziel, einheit, eintragen, wiegen, methoden: Binding<Bool>
    static var keine: KachelAktionen { KachelAktionen(oeffnen: { _ in }, ziel: .constant(false), einheit: .constant(false), eintragen: .constant(false), wiegen: .constant(false), methoden: .constant(false)) }
}

private struct KachelInhalt: View {
    let art: Kachel
    let groesse: Kachelgroesse
    let aktionen: KachelAktionen
    private var breit: Bool { groesse == .breit }

    var body: some View {
        // Karten mit eigenen Knöpfen drin: Antippen nur daneben. Alle anderen sind als Ganzes ein Knopf.
        if [.training, .gewicht, .habits, .timer].contains(art) || breit && [.schritte, .koerper, .erholung].contains(art) {
            passend.contentShape(Rectangle()).onTapGesture { aktionen.oeffnen(art) }
                .accessibilityAction(named: T("Details", "Details")) { aktionen.oeffnen(art) }
        } else {
            Button { aktionen.oeffnen(art) } label: { passend }.buttonStyle(PressStyle()).foregroundStyle(Tone.ink)
        }
    }
    @ViewBuilder private var passend: some View {
        if groesse == .flach { FlacheKachel(art: art, aktionen: aktionen) } else { inhalt }
    }

    @ViewBuilder private var inhalt: some View {
        switch art {
        case .schritte: if breit { StepsCard(editingGoal: aktionen.ziel) } else { SchritteKlein() }
        case .schlaf: SchlafKachel(breit: breit)
        case .puls: PulsKachel(breit: breit)
        case .akku: AkkuKachel(breit: breit)
        case .ruhepuls: MetrikKachel(art: art, kind: .restingPulse, breit: breit)
        case .hrv: MetrikKachel(art: art, kind: .hrvSDNN, breit: breit)
        case .schlafmitte: MetrikKachel(art: art, kind: .sleepMidpoint, breit: breit)
        case .koerper: if breit { SignalsCard(methods: aktionen.methoden) } else { KoerperKlein() }
        case .erholung: ErholungKachel(breit: breit, methoden: aktionen.methoden)
        case .training: if breit { TrainingCard(sessionOpen: aktionen.einheit, logging: aktionen.eintragen) } else { TrainingKlein(einheit: aktionen.einheit) }
        case .habits: HabitsKachel(breit: breit)
        case .wecker: WeckerKachel(breit: breit)
        case .gewicht: GewichtKachel(breit: breit, wiegen: aktionen.wiegen)
        case .timer: TimerKachel(breit: breit)
        case .gym: GymKachel(breit: breit)
        case .letztes: LetztesKachel(breit: breit)
        case .schlafqualitaet: QualitaetKachel(breit: breit)
        case .wochenschritte: WochenschritteKachel(breit: breit)
        case .form: FormKachel(breit: breit)
        }
    }
}

/// Karte mit Kopfzeile, füllt im Raster die ganze Höhe der Zeile.
private struct KachelKarte<Inhalt: View>: View {
    let art: Kachel
    let breit: Bool
    var dazu = ""
    var symbol: String?
    var symbolfarbe: Color?
    @ViewBuilder let inhalt: Inhalt

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: symbol ?? art.symbol).font(.caption).foregroundStyle(symbolfarbe ?? art.farbe)
                Eyebrow(breit ? art.titel : art.kurz).lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength: 0)
                if breit {
                    Text(dazu).font(.caption).foregroundStyle(Tone.ink2)
                    Image(systemName: "chevron.right").font(.caption2.weight(.semibold)).foregroundStyle(Tone.ink3)
                }
            }
            .frame(height: 16)
            inhalt
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(breit ? 18 : 16)
        .background(Tone.surface, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .accessibilityElement(children: [.habits, .timer].contains(art) ? .contain : .combine)
    }
}

/// Zahl mit kleiner Einheit daneben.
private struct KachelZahl: View {
    let zahl: String
    var einheit = ""
    var groesse: CGFloat = 36
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(zahl).font(.figure(groesse)).monospacedDigit().foregroundStyle(Tone.ink).lineLimit(1).minimumScaleFactor(0.6)
            if !einheit.isEmpty { Text(einheit).font(.footnote).foregroundStyle(Tone.ink2) }
        }
    }
}

private struct KachelZeile: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).font(.caption).monospacedDigit().foregroundStyle(Tone.ink2).lineLimit(1).minimumScaleFactor(0.75) }
}

/// Fortschritt als Kreis mit Text in der Mitte.
private struct Fortschrittsring<Mitte: View>: View {
    let anteil: Double
    var farbe = Tone.moss
    var dicke: CGFloat = 10
    @ViewBuilder let mitte: Mitte
    var body: some View {
        ZStack {
            Circle().stroke(Tone.sunken, lineWidth: dicke)
            Circle().trim(from: 0, to: CGFloat(min(1, max(0, anteil))))
                .stroke(farbe, style: StrokeStyle(lineWidth: dicke, lineCap: .round)).rotationEffect(.degrees(-90))
                .animation(.spring(duration: 0.5, bounce: 0.1), value: anteil)
            mitte.padding(dicke + 4)
        }
        .padding(dicke / 2)
    }
}

// MARK: Schritte

extension AppStore {
    /// Schritte je Tag. Für heute zählt der frische Stand vom Armband.
    func schritteJeTag(_ band: BandConnection) -> [Date: Double] {
        var tage: [Date: Double] = [:]
        for p in points(.steps) { tage[Calendar.current.startOfDay(for: p.date)] = p.value }
        if let s = schritteHeute(band.activity) { tage[tagVor(0)] = Double(s) }
        return tage
    }
}

private struct SchritteKlein: View {
    @EnvironmentObject private var band: BandConnection
    @EnvironmentObject private var library: AppStore
    var body: some View {
        let heute = library.schritteJeTag(band)[tagVor(0)]
        let ziel = library.data.goal
        KachelKarte(art: .schritte, breit: false) {
            Fortschrittsring(anteil: (heute ?? 0) / Double(max(ziel, 1))) {
                VStack(spacing: 0) {
                    Text(heute.map { Int($0).formatted(.number.locale(Sprache.locale)) } ?? "—").font(.figure(26)).monospacedDigit().foregroundStyle(Tone.ink)
                    Text(T("of ", "von ") + ziel.formatted(.number.locale(Sprache.locale))).font(.system(size: 11)).foregroundStyle(Tone.ink2)
                }
                .lineLimit(1).minimumScaleFactor(0.6)
            }
            .frame(width: 106, height: 106).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        }
    }
}

/// Seite „Schritte“, oben: ein Tag als Ring, zum Blättern.
private struct SchrittTagKarte: View {
    @EnvironmentObject private var band: BandConnection
    @EnvironmentObject private var library: AppStore
    @State private var seite: Int? = 0
    @State private var zielAendern = false

    var body: some View {
        let tage = library.schritteJeTag(band)
        let ziel = library.data.goal
        let aeltester = min(89, tageSeit(tage.keys.min()))
        let zurueck = min(max(seite ?? 0, 0), aeltester)
        let woche = (zurueck..<zurueck + 7).compactMap { tage[tagVor($0)] }
        Card {
            HStack {
                Eyebrow(T("Steps", "Schritte"))
                Spacer()
                Button { zielAendern = true } label: {
                    Text(T("Goal ", "Ziel ") + ziel.formatted(.number.locale(Sprache.locale))).font(.caption.weight(.semibold)).foregroundStyle(Tone.moss)
                }
                .buttonStyle(PressStyle())
            }
            TagesSeiten(aeltester: aeltester, hoehe: 214, seite: $seite) { tag in
                let wert = tage[tag]
                Fortschrittsring(anteil: (wert ?? 0) / Double(max(ziel, 1)), dicke: 16) {
                    VStack(spacing: 2) {
                        Text(wert.map { Int($0).formatted(.number.locale(Sprache.locale)) } ?? "—").font(.figure(44)).monospacedDigit().foregroundStyle(Tone.ink)
                        Text(wert == nil ? T("No data", "Keine Daten") : "\(Int((wert! / Double(max(ziel, 1)) * 100).rounded(.down))) %").font(.subheadline).foregroundStyle(Tone.ink2)
                    }
                    .lineLimit(1).minimumScaleFactor(0.6)
                }
                .frame(width: 196, height: 196).frame(maxWidth: .infinity)
                .accessibilityElement(children: .combine)
            }
            Text(satz(tage[tagVor(zurueck)], ziel, heute: zurueck == 0)).font(.footnote).foregroundStyle(Tone.ink2).frame(maxWidth: .infinity).padding(.top, 14)
            Text(T("Goal reached on \(woche.filter { $0 >= Double(ziel) }.count) of \(woche.count) days", "Ziel an \(woche.filter { $0 >= Double(ziel) }.count) von \(woche.count) Tagen erreicht"))
                .font(.caption).foregroundStyle(Tone.ink3).frame(maxWidth: .infinity).padding(.top, 4)
        }
        .sheet(isPresented: $zielAendern) { GoalSheet() }
    }
    private func satz(_ wert: Double?, _ ziel: Int, heute: Bool) -> String {
        guard let wert else { return heute ? T("Pull down on Today to read your band", "Zum Lesen auf „Heute“ nach unten ziehen") : T("Nothing recorded", "Nichts aufgezeichnet") }
        let rest = ziel - Int(wert), zahl = abs(rest).formatted(.number.locale(Sprache.locale))
        if rest <= 0 { return T("Goal reached, \(zahl) more", "Ziel erreicht, \(zahl) darüber") }
        return heute ? T("\(zahl) to go · about \(FitnessMath.walkingMinutes(forSteps: rest)) min walking", "Noch \(zahl) · ca. \(FitnessMath.walkingMinutes(forSteps: rest)) Min. gehen") : T("\(zahl) short of the goal", "\(zahl) unter dem Ziel")
    }
}

// MARK: Schlaf

private struct SchlafKachel: View {
    @EnvironmentObject private var library: AppStore
    @ObservedObject private var verlauf = Tagesverlauf.shared
    let breit: Bool

    var body: some View {
        let letzte = library.schlafnaechte(verlauf.daten).max { $0.key < $1.key }
        let wert = library.points(.sleepHours).last
        if let letzte, letzte.key >= wert?.date ?? .distantPast {
            karte(letzte.key, letzte.value.geschlafen, letzte.value)
        } else {
            karte(wert?.date, wert.map { $0.value * 3600 }, nil)
        }
    }

    private func karte(_ tag: Date?, _ dauer: TimeInterval?, _ nacht: Schlafnacht?) -> some View {
        let wann = tag.map { Calendar.current.isDateInToday($0) ? T("Last night", "Letzte Nacht") : tagName($0) } ?? T("No data yet", "Noch keine Daten")
        let zeiten = nacht.map { "\(uhrzeit($0.start)) – \(uhrzeit($0.ende))" } ?? ""
        return KachelKarte(art: .schlaf, breit: breit, dazu: wann) {
            if breit {
                HStack(alignment: .firstTextBaseline) {
                    KachelZahl(zahl: dauer.map(dauerText) ?? "—", groesse: 40)
                    Spacer()
                    Text(zeiten).font(.footnote).monospacedDigit().foregroundStyle(Tone.ink2)
                }
                .padding(.top, 8)
            } else {
                KachelZahl(zahl: dauer.map(dauerText) ?? "—", groesse: 32).padding(.top, 8)
                KachelZeile(nacht != nil && tag.map(Calendar.current.isDateInToday) == true ? zeiten : wann)
                Spacer(minLength: 0)
            }
            if let nacht {
                Schlafdiagramm(nacht: nacht, beschriftet: false, namen: breit).frame(height: breit ? 92 : 44).padding(.top, breit ? 10 : 4).allowsHitTesting(false)
            }
        }
    }
}

// MARK: Puls

/// Letzter Wert vom Armband oder aus der Kurve, je nachdem, was neuer ist.
@MainActor private func letzterPuls(_ band: BandConnection, _ punkte: [Pulspunkt]) -> (bpm: Int, zeit: Date)? {
    let kurve = punkte.last.map { (bpm: $0.bpm, zeit: min($0.zeit, Date())) }
    guard let a = band.activity, a.reliableHeartRate, let bpm = a.heartRate, a.readAt >= kurve?.zeit ?? .distantPast else { return kurve }
    return (bpm, a.readAt)
}

private struct PulsKachel: View {
    @EnvironmentObject private var band: BandConnection
    @EnvironmentObject private var library: AppStore
    @EnvironmentObject private var live: LiveHeartRate
    @ObservedObject private var verlauf = Tagesverlauf.shared
    let breit: Bool

    var body: some View {
        let punkte = (library.preview ? Tagesverlauf.beispiel : verlauf.daten).pulspunkte(tagVor(0))
        let live = self.live.jetzt
        let jetzt = live.map { (bpm: $0, zeit: Date()) } ?? letzterPuls(band, punkte)
        KachelKarte(art: .puls, breit: breit, dazu: punkte.isEmpty ? "" : T("Today", "Heute")) {
            HStack(alignment: .firstTextBaseline) {
                KachelZahl(zahl: jetzt.map { "\($0.bpm)" } ?? "—", einheit: jetzt == nil ? "" : "bpm", groesse: breit ? 40 : 36)
                if breit, let tief = punkte.map(\.bpm).min(), let hoch = punkte.map(\.bpm).max() {
                    Spacer()
                    Text("\(tief)–\(hoch) bpm").font(.footnote).monospacedDigit().foregroundStyle(Tone.ink2)
                }
            }
            .padding(.top, 8)
            if live != nil { LiveMarke() } else { KachelZeile(jetzt.map { Format.relative($0.zeit) } ?? T("No steady reading", "Kein sicherer Wert")) }
            if breit {
                Pulsdiagramm(tag: tagVor(0), punkte: punkte, nacht: library.schlafnaechte(verlauf.daten)[tagVor(0)], trainings: library.trainings(am: tagVor(0)), gewaehlt: nil)
                    .frame(height: 140).padding(.top, 12).allowsHitTesting(false)
            } else {
                Spacer(minLength: 0)
                if punkte.count > 1 { kurve(punkte).frame(height: 36).padding(.top, 4) }
            }
        }
        .livePulsAn()
    }

    private func kurve(_ punkte: [Pulspunkt]) -> some View {
        let tief = punkte.map(\.bpm).min() ?? 40, hoch = punkte.map(\.bpm).max() ?? 120
        return Chart(punkte) { p in
            LineMark(x: .value("Zeit", p.zeit), y: .value("bpm", p.bpm), series: .value("Stück", p.stueck))
                .foregroundStyle(Tone.heart).lineStyle(StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
        }
        .chartXAxis(.hidden).chartYAxis(.hidden).chartYScale(domain: (tief - 4)...(hoch + 4)).allowsHitTesting(false).accessibilityHidden(true)
    }
}

// MARK: Akku

private struct Akkupunkt: Identifiable { let zeit: Date; let prozent: Int; var id: Date { zeit } }

extension Verlaufsdaten {
    fileprivate func akkupunkte(tage: Int = 7) -> [Akkupunkt] {
        (akku ?? [:]).map { Akkupunkt(zeit: Date(timeIntervalSince1970: Double($0.key) * Self.raster), prozent: $0.value) }
            .filter { $0.zeit >= tagVor(tage - 1) }.sorted { $0.zeit < $1.zeit }
    }
    /// So viele Tage hält der Akku noch, wenn der Verbrauch wie seit dem letzten Laden bleibt. Erst ab 12 Stunden und 5 Prozent.
    fileprivate var akkuRest: Double? {
        let p = akkupunkte()
        guard let letzter = p.last else { return nil }
        var i = p.count - 1
        while i > 0, p[i - 1].prozent >= p[i].prozent { i -= 1 }
        let tage = letzter.zeit.timeIntervalSince(p[i].zeit) / 86400, verbraucht = Double(p[i].prozent - letzter.prozent)
        guard tage >= 0.5, verbraucht >= 5 else { return nil }
        return Double(letzter.prozent) / (verbraucht / tage)
    }
}

private func akkuText(_ rest: Double) -> String {
    if rest < 1.5 { return T("About \(max(1, Int((rest * 24).rounded()))) h left", "Noch ca. \(max(1, Int((rest * 24).rounded()))) Std.") }
    return T("About \(Int(rest.rounded())) days left", "Noch ca. \(Int(rest.rounded())) Tage")
}
private func akkuFarbe(_ prozent: Int?) -> Color { (prozent ?? 100) < 20 ? Tone.signal : Tone.moss }

private struct AkkuDiagramm: View {
    let punkte: [Akkupunkt]
    var body: some View {
        Chart(punkte) { p in
            AreaMark(x: .value("Zeit", p.zeit), y: .value("Prozent", p.prozent)).foregroundStyle(Tone.moss.opacity(0.14))
            LineMark(x: .value("Zeit", p.zeit), y: .value("Prozent", p.prozent)).foregroundStyle(Tone.moss).lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        }
        .chartXScale(domain: tagVor(6)...tagVor(-1))
        .chartYScale(domain: 0...100)
        .chartYAxis {
            AxisMarks(position: .trailing, values: [0, 50, 100]) { wert in
                AxisGridLine().foregroundStyle(Tone.hairline)
                AxisValueLabel { if let v = wert.as(Int.self) { Text("\(v) %").font(.caption2).foregroundStyle(Tone.ink2) } }
            }
        }
        .chartXAxis { wochentage() }
        .accessibilityLabel(T("Battery over seven days", "Akku über sieben Tage"))
    }
}

/// Kurze Wochentage mittig unter den letzten sieben Tagen.
private func wochentage() -> some AxisContent {
    AxisMarks(values: (0..<7).map { tagVor($0).addingTimeInterval(12 * 3600) }) { wert in
        AxisValueLabel(anchor: .top, collisionResolution: .disabled) {
            if let d = wert.as(Date.self) {
                Text(d.formatted(.dateTime.weekday(.abbreviated).locale(Sprache.locale)))
                    .font(.caption2.weight(Calendar.current.isDateInToday(d) ? .bold : .regular)).foregroundStyle(Tone.ink2)
            }
        }
    }
}

private struct AkkuKachel: View {
    @EnvironmentObject private var band: BandConnection
    @EnvironmentObject private var library: AppStore
    @ObservedObject private var verlauf = Tagesverlauf.shared
    let breit: Bool

    var body: some View {
        let prozent = band.deviceInfo?.batteryPercent
        let daten = library.preview ? Tagesverlauf.beispiel : verlauf.daten
        let gelesen = band.deviceInfo.map { Format.relative($0.readAt) } ?? T("Not read yet", "Noch nicht gelesen")
        KachelKarte(art: .akku, breit: breit, dazu: gelesen, symbol: akkuSymbol(prozent), symbolfarbe: akkuFarbe(prozent)) {
            HStack(alignment: .firstTextBaseline) {
                KachelZahl(zahl: prozent.map(String.init) ?? "—", einheit: prozent == nil ? "" : "%", groesse: breit ? 40 : 36)
                if breit, let rest = daten.akkuRest { Spacer(); Text(akkuText(rest)).font(.footnote).foregroundStyle(Tone.ink2) }
            }
            .padding(.top, 8)
            if breit {
                AkkuDiagramm(punkte: daten.akkupunkte()).frame(height: 96).padding(.top, 10).allowsHitTesting(false)
            } else {
                KachelZeile(daten.akkuRest.map(akkuText) ?? gelesen)
                Spacer(minLength: 8)
                GeometryReader { f in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Tone.sunken)
                        Capsule().fill(akkuFarbe(prozent)).frame(width: f.size.width * CGFloat(prozent ?? 0) / 100)
                    }
                }
                .frame(height: 10).padding(.bottom, 4)
            }
        }
    }
}
private func akkuSymbol(_ prozent: Int?) -> String {
    guard let prozent else { return "battery.50percent" }
    return prozent < 20 ? "battery.25percent" : prozent < 60 ? "battery.50percent" : prozent < 90 ? "battery.75percent" : "battery.100percent"
}

/// Akku oben rechts auf „Heute“, öffnet dieselbe Seite wie die Kachel.
private struct AkkuAnzeige: View {
    let prozent: Int
    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: akkuSymbol(prozent)).font(.subheadline).foregroundStyle(akkuFarbe(prozent))
            Text("\(prozent) %").font(.subheadline.weight(.semibold)).monospacedDigit().foregroundStyle(Tone.ink)
        }
        .padding(.horizontal, 4).fixedSize()
    }
}

private struct AkkuSeite: View {
    @EnvironmentObject private var band: BandConnection
    @EnvironmentObject private var library: AppStore
    @ObservedObject private var verlauf = Tagesverlauf.shared
    var body: some View {
        let prozent = band.deviceInfo?.batteryPercent
        let daten = library.preview ? Tagesverlauf.beispiel : verlauf.daten
        let punkte = daten.akkupunkte()
        Card {
            Eyebrow(T("Battery", "Akku"))
            KachelZahl(zahl: prozent.map(String.init) ?? "—", einheit: prozent == nil ? "" : "%", groesse: 48).padding(.top, 6)
            Text(band.deviceInfo.map { T("Read ", "Gelesen: ") + Format.relative($0.readAt) } ?? T("Not read yet", "Noch nicht gelesen")).font(.footnote).foregroundStyle(Tone.ink2)
            AkkuDiagramm(punkte: punkte).frame(height: 200).padding(.top, 16)
            if let rest = daten.akkuRest {
                Text(akkuText(rest)).font(.subheadline.weight(.semibold)).padding(.top, 14)
                Text(T("Estimated from the drain since the last charge.", "Geschätzt aus dem Verbrauch seit dem letzten Laden.")).font(.caption).foregroundStyle(Tone.ink2).padding(.top, 2)
            } else {
                Text(T("The curve grows with every band sync. An estimate of the remaining time follows after half a day of use.",
                       "Die Kurve wächst mit jedem Lesen des Armbands. Wie lange der Akku noch hält, steht hier nach etwa einem halben Tag."))
                    .font(.caption).foregroundStyle(Tone.ink2).padding(.top, 14)
            }
        }
    }
}

// MARK: Ruhepuls, HRV, Schlafmitte

private struct MetrikKachel: View {
    @EnvironmentObject private var library: AppStore
    let art: Kachel
    let kind: MetricKind
    let breit: Bool

    var body: some View {
        let alle = library.points(kind)
        let woche = alle.filter { $0.date >= tagVor(6) }
        let letzter = alle.last
        let signal = kind == .sleepMidpoint ? nil : FitnessMath.signal(kind, alle)
        KachelKarte(art: art, breit: breit, dazu: letzter.map { tagName($0.date) } ?? "") {
            HStack(alignment: .firstTextBaseline) {
                KachelZahl(zahl: letzter.map { Format.value($0.value, kind) } ?? "—", einheit: letzter == nil ? "" : kind == .sleepMidpoint ? T("", "Uhr") : kind.unit, groesse: breit ? 40 : 36)
                if breit, let signal { Spacer(); lage(signal).font(.footnote) }
            }
            .padding(.top, 8)
            if breit {
                diagramm(woche, signal).frame(height: 96).padding(.top, 10)
            } else {
                KachelZeile(letzter.map { tagName($0.date) } ?? T("No data yet", "Noch keine Daten"))
                Spacer(minLength: 0)
                if woche.count > 1 { diagramm(woche, nil).frame(height: 36).padding(.top, 4) }
            }
        }
    }

    /// Bezieht sich auf den Schnitt, nicht auf die große Zahl daneben, darum steht er dabei.
    private func lage(_ signal: BodySignal) -> Text {
        let schnitt = T("7-day avg ", "Ø 7 Tage: ") + Format.value(signal.recent, kind)
        switch signal.shown(kind.decimals) {
        case .within: return Text(schnitt + T(" · usual", " · normal")).foregroundStyle(Tone.ink2)
        case .above: return Text(schnitt + T(" · high", " · höher als üblich")).foregroundStyle(Tone.signal)
        case .below: return Text(schnitt + T(" · low", " · niedriger als üblich")).foregroundStyle(Tone.signal)
        }
    }

    private func diagramm(_ punkte: [DailyMetric], _ signal: BodySignal?) -> some View {
        let werte = punkte.map(\.value) + (signal.map { [$0.low, $0.high] } ?? [])
        let tief = werte.min() ?? 0, hoch = werte.max() ?? 1
        let rand = max((hoch - tief) * 0.15, kind == .sleepMidpoint ? 0.2 : 1)
        return Chart {
            if let signal {
                RectangleMark(xStart: .value("Start", tagVor(6)), xEnd: .value("Ende", tagVor(-1)), yStart: .value("Von", signal.low), yEnd: .value("Bis", signal.high))
                    .foregroundStyle(Tone.mossSoft.opacity(0.6))
            }
            ForEach(punkte) { p in
                LineMark(x: .value("Tag", p.date.addingTimeInterval(12 * 3600)), y: .value(kind.unit, p.value))
                    .foregroundStyle(art.farbe).lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                PointMark(x: .value("Tag", p.date.addingTimeInterval(12 * 3600)), y: .value(kind.unit, p.value))
                    .foregroundStyle(art.farbe).symbolSize(p.date == punkte.last?.date ? 50 : breit ? 18 : 0)
            }
        }
        .chartXScale(domain: tagVor(6)...tagVor(-1))
        .chartYScale(domain: (tief - rand)...(hoch + rand))
        .chartYAxis(.hidden)
        .chartXAxis { if breit { wochentage() } }
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

// MARK: Körperwerte und Erholung

private struct KoerperKlein: View {
    @EnvironmentObject private var library: AppStore
    var body: some View {
        KachelKarte(art: .koerper, breit: false) {
            Spacer(minLength: 8)
            VStack(spacing: 9) {
                ForEach([MetricKind.hrvSDNN, .restingPulse, .sleepHours]) { kind in
                    let punkte = library.points(kind), signal = FitnessMath.signal(kind, punkte)
                    HStack(spacing: 6) {
                        Circle().fill(signal.map { $0.shown(kind.decimals) == .within ? Tone.moss : Tone.signal } ?? Tone.ink3).frame(width: 7, height: 7)
                        Text(kind.short).font(.caption).foregroundStyle(Tone.ink2)
                        Spacer(minLength: 2)
                        Text((signal?.recent ?? punkte.last?.value).map { Format.value($0, kind) } ?? "—").font(.figure(20)).monospacedDigit().foregroundStyle(Tone.ink)
                    }
                    .lineLimit(1).minimumScaleFactor(0.8)
                }
            }
            Spacer(minLength: 0)
        }
    }
}

private struct ErholungKachel: View {
    @EnvironmentObject private var library: AppStore
    let breit: Bool
    let methoden: Binding<Bool>
    var body: some View {
        let stand = library.readiness()
        if breit, stand != nil {
            ReadinessCard(methods: methoden)
        } else {
            KachelKarte(art: .erholung, breit: breit) {
                if let stand {
                    Fortschrittsring(anteil: Double(stand.score) / 100, farbe: stand.band == "Low" ? Tone.signal : Tone.moss) {
                        VStack(spacing: 0) {
                            Text("\(stand.score)").font(.figure(30)).monospacedDigit().foregroundStyle(Tone.ink)
                            Text(Sprache.wort(stand.band)).font(.system(size: 11)).foregroundStyle(Tone.ink2)
                        }
                        .lineLimit(1).minimumScaleFactor(0.6)
                    }
                    .frame(width: 106, height: 106).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                } else {
                    Text(T("Needs about three weeks of HRV or resting heart rate.", "Braucht etwa drei Wochen HRV oder Ruhepuls.")).font(.caption).foregroundStyle(Tone.ink2)
                        .multilineTextAlignment(.leading).padding(.top, 10)
                }
            }
        }
    }
}

/// Seite „Körperwerte“: die drei Werte einzeln, jeder führt weiter zu seinem Verlauf.
private struct KoerperSeite: View {
    var body: some View {
        ForEach([Kachel.hrv, .ruhepuls]) { art in
            NavigationLink { KachelSeite(art: art) } label: { MetrikKachel(art: art, kind: art == .hrv ? .hrvSDNN : .restingPulse, breit: true) }.buttonStyle(PressStyle())
        }
        NavigationLink { KachelSeite(art: .schlaf) } label: { SchlafKachel(breit: true) }.buttonStyle(PressStyle())
        Text(T("The shaded band is your usual range from the last two months.", "Der hinterlegte Streifen ist dein üblicher Bereich aus den letzten zwei Monaten."))
            .font(.caption).foregroundStyle(Tone.ink2).padding(.horizontal, 4)
        MethodenKnopf()
    }
}

private struct MethodenKnopf: View {
    @State private var offen = false
    var body: some View {
        Button { offen = true } label: {
            Label(T("How these are calculated", "So wird das berechnet"), systemImage: "book.closed").font(.footnote.weight(.medium)).foregroundStyle(Tone.ink2)
        }
        .buttonStyle(PressStyle()).padding(.horizontal, 4).padding(.top, 4)
        .sheet(isPresented: $offen) { NavigationStack { MethodsScreen() } }
    }
}

// MARK: Training

private struct TrainingKlein: View {
    @EnvironmentObject private var library: AppStore
    let einheit: Binding<Bool>
    var body: some View {
        let diese = HabitDatum.wochenAnfang(Date())
        let wochen = (0..<6).reversed().map { zurueck -> [WorkoutEntry] in
            let start = HabitDatum.plus(-7 * zurueck, diese), ende = HabitDatum.plus(7, start)
            return library.data.workouts.filter { $0.date >= start && $0.date < ende }
        }
        let minuten = wochen.map { $0.map(\.minutes).reduce(0, +) }
        let hoechste = max(minuten.max() ?? 0, 1), einheiten = wochen.last?.count ?? 0
        KachelKarte(art: .training, breit: false) {
            HStack {
                KachelZahl(zahl: "\(Int(minuten.last ?? 0))", einheit: "min")
                Spacer(minLength: 4)
                RundKnopf(symbol: library.data.session == nil ? "play.fill" : "stopwatch.fill") { einheit.wrappedValue = true }
                .accessibilityLabel(library.data.session == nil ? T("Start session", "Einheit starten") : T("Open session", "Einheit öffnen"))
            }
            .padding(.top, 8)
            KachelZeile(library.data.session != nil ? T("Session in progress", "Einheit läuft") : einheiten == 0 ? T("This week", "Diese Woche") : T("This week · \(einheiten)×", "Diese Woche · \(einheiten)×"))
            Spacer(minLength: 4)
            HStack(alignment: .bottom, spacing: 6) {
                ForEach(Array(minuten.enumerated()), id: \.offset) { i, m in
                    RoundedRectangle(cornerRadius: 4, style: .continuous).fill(m == 0 ? Tone.sunken : Tone.moss.opacity(i == 5 ? 1 : 0.35))
                        .frame(height: max(4, 36 * CGFloat(m / hoechste)))
                }
            }
            .frame(height: 36, alignment: .bottom)
        }
    }
}

/// Kleiner runder Knopf in einer Kachel, zum Treffen etwas größer als er aussieht.
private struct RundKnopf: View {
    let symbol: String
    let aktion: () -> Void
    var body: some View {
        Button(action: aktion) {
            Image(systemName: symbol).font(.subheadline.weight(.semibold)).foregroundStyle(Tone.canvas)
                .frame(width: 38, height: 38).background(Tone.moss, in: Circle()).padding(6).contentShape(Rectangle())
        }
        .buttonStyle(PressStyle()).padding(-6)
    }
}

// MARK: Gewicht

private struct GewichtKachel: View {
    @EnvironmentObject private var library: AppStore
    @ObservedObject private var speicher = GewichtSpeicher.shared
    let breit: Bool
    let wiegen: Binding<Bool>
    var body: some View {
        let alle = speicher.messungen(vorschau: library.preview)
        let von = tagVor(41), verlauf = alle.filter { $0.tag >= von }
        let wann = alle.last.map { tagName($0.tag) } ?? T("No entry yet", "Noch kein Eintrag")
        KachelKarte(art: .gewicht, breit: breit, dazu: breit && !alle.isEmpty ? T("6 weeks", "6 Wochen") : "") {
            HStack {
                KachelZahl(zahl: alle.last.map { gewichtText($0.kg) } ?? "—", einheit: alle.isEmpty ? "" : "kg", groesse: breit ? 40 : 34)
                Spacer(minLength: 4)
                RundKnopf(symbol: "plus") { wiegen.wrappedValue = true }.accessibilityLabel(T("Log weight", "Gewicht eintragen"))
            }
            .padding(.top, 8)
            KachelZeile(wann)
            if verlauf.count > 1 {
                if !breit { Spacer(minLength: 0) }
                GewichtDiagramm(messungen: verlauf, von: von, achsen: breit).frame(height: breit ? 110 : 36).padding(.top, breit ? 10 : 4).allowsHitTesting(false)
            }
        }
    }
}

// MARK: Habits

private struct HabitsKachel: View {
    @ObservedObject private var s = GymHabitSpeicher.shared
    let breit: Bool
    var body: some View {
        let heute = HabitDatum.schluessel(Date())
        let fertig = s.habits.filter { $0.tage.contains(heute) }.count
        KachelKarte(art: .habits, breit: breit, dazu: s.habits.isEmpty ? "" : T("\(fertig) of \(s.habits.count)", "\(fertig) von \(s.habits.count)")) {
            if s.habits.isEmpty {
                Text(T("No habits yet. Tap to add one.", "Noch keine Habits. Tippe hier, um einen anzulegen.")).font(.caption).foregroundStyle(Tone.ink2).multilineTextAlignment(.leading).padding(.top, 10)
            } else if breit {
                VStack(spacing: 8) { ForEach(s.habits) { h in zeile(h, heute) } }.padding(.top, 12)
            } else {
                // Alle zum Abhaken, die Kachel wächst mit. Ab dem neunten nur noch auf der Seite dahinter
                VStack(spacing: 0) {
                    ForEach(s.habits.prefix(8)) { h in kurz(h, heute) }
                    if s.habits.count > 8 { KachelZeile(T("+\(s.habits.count - 8) more", "+\(s.habits.count - 8) weitere")).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 2) }
                }
                .padding(.top, 6)
            }
        }
        .sensoryFeedback(.selection, trigger: fertig)
    }
    private func kurz(_ h: Habit, _ heute: String) -> some View {
        let farbe = HabitFarbe.farbe(h.farbe), ja = h.tage.contains(heute)
        return Button { s.umschalten(h.id, heute) } label: {
            HStack(spacing: 8) {
                Image(systemName: "checkmark").font(.caption2.weight(.heavy)).foregroundStyle(ja ? Tone.surface : .clear)
                    .frame(width: 22, height: 22).background(ja ? farbe : farbe.opacity(0.2), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                Text(h.name).font(.footnote.weight(.medium)).foregroundStyle(ja ? Tone.ink2 : Tone.ink).lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 0)
            }
            .frame(minHeight: 30).contentShape(Rectangle())
        }
        .buttonStyle(PressStyle()).accessibilityLabel(h.name).accessibilityValue(ja ? T("Done", "Erledigt") : T("Open", "Offen"))
    }
    private func zeile(_ h: Habit, _ heute: String) -> some View {
        let farbe = HabitFarbe.farbe(h.farbe), ja = h.tage.contains(heute)
        return HStack(spacing: 10) {
            Text(h.name).font(.subheadline.weight(.medium)).foregroundStyle(Tone.ink).lineLimit(1)
            Spacer()
            Button { s.umschalten(h.id, heute) } label: {
                Image(systemName: "checkmark").font(.footnote.weight(.bold)).foregroundStyle(ja ? Tone.surface : farbe)
                    .frame(width: 34, height: 34).background(ja ? farbe : farbe.opacity(0.15), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .buttonStyle(PressStyle()).accessibilityLabel(h.name).accessibilityValue(ja ? T("Done", "Erledigt") : T("Open", "Offen"))
        }
    }
}

// MARK: Wecker

private struct WeckerKachel: View {
    @EnvironmentObject private var band: BandConnection
    let breit: Bool
    var body: some View {
        let naechster = Self.naechster(band)
        KachelKarte(art: .wecker, breit: breit) {
            if let naechster {
                HStack(alignment: .firstTextBaseline) {
                    KachelZahl(zahl: naechster.wecker.time)
                    if breit { Spacer(); Text(naechster.zeit, style: .relative).font(.subheadline).foregroundStyle(Tone.ink2).multilineTextAlignment(.trailing) }
                }
                .padding(.top, 8)
                KachelZeile(naechster.wecker.schedule + (naechster.wecker.smartWake && breit ? T(" · Smart wake", " · Sanft wecken") : ""))
                if !breit {
                    Spacer(minLength: 0)
                    (Text("in ") + Text(naechster.zeit, style: .relative)).font(.caption).foregroundStyle(Tone.ink2).lineLimit(1).minimumScaleFactor(0.7)
                }
            } else {
                KachelZahl(zahl: "—").padding(.top, 8)
                KachelZeile(band.alarms == nil ? T("Not read yet", "Noch nicht gelesen") : T("No alarm set", "Kein Wecker gestellt"))
            }
        }
    }
    static func naechster(_ band: BandConnection) -> (wecker: BandAlarm, zeit: Date)? {
        band.alarms?.alarms.compactMap { w in naechstes(w).map { (wecker: w, zeit: $0) } }.min { $0.zeit < $1.zeit }
    }
    /// Nächstes Klingeln. Bits der Wochentage: Montag = 0 bis Sonntag = 6 (wie in Pebble).
    private static func naechstes(_ wecker: BandAlarm, jetzt: Date = Date()) -> Date? {
        guard wecker.enabled else { return nil }
        let kalender = Calendar.current
        for tag in 0...7 {
            guard let datum = kalender.date(byAdding: .day, value: tag, to: kalender.startOfDay(for: jetzt)),
                  let zeit = kalender.date(bySettingHour: wecker.hour, minute: wecker.minute, second: 0, of: datum), zeit > jetzt else { continue }
            if !wecker.recurring || wecker.days & UInt8(1 << ((kalender.component(.weekday, from: datum) + 5) % 7)) != 0 { return zeit }
        }
        return nil
    }
}

// MARK: Timer auf dem Armband (FitbitTimer.swift)

/// Gewählte Zeit und Senden ans Armband, gemeinsam für Kachel und Seite. Die Zeit bleibt bis zum nächsten Mal stehen.
@MainActor private final class TimerSteuerung: ObservableObject {
    static let shared = TimerSteuerung()
    static let schnell = [5, 10, 15, 20, 30, 45, 60, 90]
    static let hoechstens = 1380
    private static let schluessel = "fitbitTimer.timerMinuten"
    @Published var minuten: Int { didSet { UserDefaults.standard.set(minuten, forKey: Self.schluessel) } }
    @Published private(set) var sendet = false
    @Published var meldung: String?
    /// Nur Fehler aus der Kachel, als Hinweis darüber. Die Seite zeigt `meldung`.
    @Published var fehler: String?

    private init() {
        let gemerkt = UserDefaults.standard.integer(forKey: Self.schluessel)
        minuten = (1...Self.hoechstens).contains(gemerkt) ? gemerkt : 10
    }

    func starten(ausKachel: Bool = false) {
        let vorher = FitbitTimer.laufend.map(\.faellig)
        senden(ausKachel) { await FitbitTimer.starten(minuten: self.minuten) } gelungen: { FitbitTimer.laufend.map(\.faellig) != vorher }
    }
    func loeschen(ausKachel: Bool = false) { senden(ausKachel) { await FitbitTimer.allesLoeschen() } gelungen: { FitbitTimer.laufend.isEmpty } }
    private func senden(_ ausKachel: Bool, _ was: @escaping @MainActor () async -> String, gelungen: @escaping @MainActor () -> Bool) {
        guard !sendet, minuten > 0 else { return }
        sendet = true; meldung = nil; fehler = nil
        Task { @MainActor in
            let satz = await was()
            meldung = satz; sendet = false
            if ausKachel, !gelungen() { fehler = satz }
        }
    }
    /// Bis 10 in Einerschritten, darüber in Fünfern.
    func schritt(_ richtung: Int) {
        let neu = richtung > 0 ? (minuten < 10 ? minuten + 1 : (minuten / 5 + 1) * 5) : (minuten <= 10 ? minuten - 1 : (minuten - 1) / 5 * 5)
        minuten = min(Self.hoechstens, max(1, neu))
    }
    nonisolated static func text(_ m: Int) -> (zahl: String, einheit: String) { m < 60 ? ("\(m)", "min") : ("\(m / 60):" + String(format: "%02d", m % 60), T("h", "Std.")) }
    /// Restzeit zum Runterzählen: „9:58“ oder „1:09:58“
    nonisolated static func rest(_ e: FitbitTimerEintrag) -> (zahl: String, einheit: String) {
        let s = max(0, Int(e.faellig.timeIntervalSinceNow.rounded(.up)))
        return ((s < 3600 ? "\(s / 60)" : "\(s / 3600):" + String(format: "%02d", s / 60 % 60)) + String(format: ":%02d", s % 60), "")
    }
}

/// Startet die gewählte Zeit. Läuft schon ein Timer, beendet derselbe Knopf ihn.
private struct TimerKnopf: View {
    @ObservedObject private var timer = TimerSteuerung.shared
    let laeuft: Bool
    var body: some View {
        ZStack {
            if timer.sendet { ProgressView().frame(width: 38, height: 38) } else {
                RundKnopf(symbol: laeuft ? "xmark" : "play.fill") { if laeuft { timer.loeschen(ausKachel: true) } else { timer.starten(ausKachel: true) } }
                    .accessibilityLabel(laeuft ? T("Delete timer", "Timer löschen") : T("Start timer", "Timer starten"))
            }
        }
        .alert(T("Band timer", "Fitbit-Timer"), isPresented: Binding(get: { timer.fehler != nil }, set: { if !$0 { timer.fehler = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(timer.fehler ?? "") }
    }
}

private struct TimerKachel: View {
    @ObservedObject private var timer = TimerSteuerung.shared
    let breit: Bool
    var body: some View {
        TimelineView(.periodic(from: .now, by: FitbitTimer.laufend.isEmpty ? 15 : 1)) { _ in
            let naechster = FitbitTimer.laufend.first
            let zeit = naechster.map(TimerSteuerung.rest) ?? TimerSteuerung.text(timer.minuten)
            KachelKarte(art: .timer, breit: breit) {
                HStack {
                    KachelZahl(zahl: zeit.zahl, einheit: zeit.einheit, groesse: breit ? 40 : 32)
                    Spacer(minLength: 4)
                    if breit, naechster == nil { schritt("minus", -1); schritt("plus", 1) }
                    TimerKnopf(laeuft: naechster != nil)
                }
                .padding(.top, 8)
                if let naechster {
                    KachelZeile(T("Buzzes at ", "Vibriert um ") + uhrzeit(naechster.faellig)).padding(.top, 2)
                } else if breit {
                    HStack(spacing: 6) { ForEach(TimerSteuerung.schnell.prefix(6), id: \.self) { m in TimerWahl(minuten: m) } }.padding(.top, 12)
                } else {
                    Spacer(minLength: 4)
                    HStack(spacing: 8) { schritt("minus", -1); schritt("plus", 1) }
                }
            }
        }
        .sensoryFeedback(.selection, trigger: timer.minuten)
    }
    private func schritt(_ symbol: String, _ richtung: Int) -> some View {
        Button { timer.schritt(richtung) } label: {
            Image(systemName: symbol).font(.subheadline.weight(.semibold)).foregroundStyle(Tone.moss)
                .frame(maxWidth: breit ? 44 : .infinity, minHeight: 38).background(Tone.mossSoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain).buttonRepeatBehavior(.enabled).accessibilityLabel(richtung < 0 ? T("Less", "Weniger") : T("More", "Mehr"))
    }
}

private struct TimerWahl: View {
    @ObservedObject private var timer = TimerSteuerung.shared
    let minuten: Int
    var body: some View {
        let an = timer.minuten == minuten
        Button { withAnimation(.snappy) { timer.minuten = minuten } } label: {
            Text("\(minuten)").font(.subheadline.weight(.semibold)).monospacedDigit().foregroundStyle(an ? Tone.onMoss : Tone.ink)
                .frame(maxWidth: .infinity, minHeight: 40).background(an ? Tone.moss : Tone.sunken, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(PressStyle()).accessibilityLabel("\(minuten) min").accessibilityAddTraits(an ? .isSelected : [])
    }
}

/// Dieselben Timer wie über Siri: ein einmaliger Wecker auf dem Armband.
private struct TimerSeite: View {
    @ObservedObject private var timer = TimerSteuerung.shared

    var body: some View {
        TimelineView(.periodic(from: .now, by: FitbitTimer.laufend.isEmpty ? 15 : 1)) { _ in
            let liste = FitbitTimer.laufend
            if !liste.isEmpty {
                Card {
                    Eyebrow(T("Running", "Läuft"))
                    ForEach(liste, id: \.id) { e in
                        let zeit = TimerSteuerung.rest(e)
                        HStack(alignment: .firstTextBaseline) {
                            KachelZahl(zahl: zeit.zahl, einheit: zeit.einheit)
                            Spacer()
                            Text(T("Buzzes at ", "Vibriert um ") + uhrzeit(e.faellig)).font(.footnote).monospacedDigit().foregroundStyle(Tone.ink2)
                        }
                        .padding(.top, 8)
                    }
                    Button(T("Delete timers", "Timer löschen"), role: .destructive) { timer.loeschen() }
                        .font(.footnote.weight(.semibold)).foregroundStyle(Tone.signal).padding(.top, 14).disabled(timer.sendet)
                }
            }
        }
        Card {
            Eyebrow(T("New timer", "Neuer Timer"))
            HStack(spacing: 0) {
                rad(0...23, T("h", "Std."), T("Hours", "Stunden"), Binding(get: { timer.minuten / 60 }, set: { stellen($0, timer.minuten % 60) }))
                rad(0...59, "Min.", T("Minutes", "Minuten"), Binding(get: { timer.minuten % 60 }, set: { stellen(timer.minuten / 60, $0) }))
            }
            .frame(height: 130)
            .background { RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Tone.sunken).frame(height: 36) }
            .padding(.top, 4)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                ForEach(TimerSteuerung.schnell, id: \.self) { TimerWahl(minuten: $0) }
            }
            .padding(.top, 10)
            HStack(spacing: 12) {
                PillButton(title: T("Start on band", "Auf dem Armband starten"), symbol: "timer", prominent: true) { timer.starten() }
                    .disabled(timer.sendet || timer.minuten == 0).opacity(timer.sendet || timer.minuten == 0 ? 0.5 : 1)
                if timer.sendet { ProgressView() }
            }
            .padding(.top, 16)
            if let meldung = timer.meldung { Text(meldung).font(.footnote).foregroundStyle(Tone.ink).padding(.top, 12) }
            Text(T("Creates a one-time alarm on the band. It buzzes even if the iPhone is locked or far away. The band only knows full minutes, so it can be up to 30 seconds off.",
                   "Stellt einen einmaligen Wecker auf dem Armband. Er vibriert auch, wenn das iPhone gesperrt oder weit weg ist. Das Armband kennt nur volle Minuten, deshalb kann er bis zu 30 Sekunden abweichen."))
                .font(.caption).foregroundStyle(Tone.ink2).padding(.top, 12)
        }
        .sensoryFeedback(.selection, trigger: timer.minuten)
        .onAppear { timer.meldung = nil }
        .onDisappear { if timer.minuten == 0 { timer.minuten = 1 }; timer.fehler = nil }
    }
    private func stellen(_ stunden: Int, _ minuten: Int) { timer.minuten = min(TimerSteuerung.hoechstens, stunden * 60 + minuten) }
    private func rad(_ werte: ClosedRange<Int>, _ einheit: String, _ name: String, _ wert: Binding<Int>) -> some View {
        HStack(spacing: 0) {
            Picker(name, selection: wert) { ForEach(werte, id: \.self) { Text("\($0)").monospacedDigit().tag($0) } }
                .pickerStyle(.wheel).labelsHidden().frame(width: 84, height: 130).clipped()
            Text(einheit).font(.headline).foregroundStyle(Tone.ink).fixedSize()
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: Gym

extension GymHabitSpeicher {
    /// Der Workout-Tag, an dem gerade abgehakt wird, sonst der erste.
    fileprivate var gymTag: GymTag? { tage.max { a, b in a.uebungen.filter(\.erledigt).count < b.uebungen.filter(\.erledigt).count && b.uebungen.contains(where: \.erledigt) } ?? tage.first }
}

private struct GymKachel: View {
    @ObservedObject private var s = GymHabitSpeicher.shared
    let breit: Bool
    var body: some View {
        // Haken verfallen nach 4 Stunden, darum ab und zu neu zeichnen
        TimelineView(.periodic(from: .now, by: 60)) { _ in
            KachelKarte(art: .gym, breit: breit) {
                if s.tage.isEmpty {
                    Text(T("No workout days yet.", "Noch keine Workout-Tage.")).font(.caption).foregroundStyle(Tone.ink2).multilineTextAlignment(.leading).padding(.top, 10)
                } else {
                    VStack(spacing: breit ? 10 : 7) { ForEach(s.tage.prefix(breit ? 8 : 4)) { zeile($0) } }.padding(.top, 12)
                }
            }
        }
    }
    private func zeile(_ tag: GymTag) -> some View {
        let fertig = tag.uebungen.filter(\.erledigt).count, alle = tag.uebungen.count
        return VStack(spacing: 4) {
            HStack {
                Text(tag.name).font(breit ? .subheadline.weight(.medium) : .caption.weight(.medium)).foregroundStyle(Tone.ink)
                Spacer(minLength: 4)
                Text("\(fertig)/\(alle)").font(.caption).monospacedDigit().foregroundStyle(Tone.ink2)
            }
            .lineLimit(1)
            GeometryReader { f in
                ZStack(alignment: .leading) {
                    Capsule().fill(Tone.sunken)
                    if fertig > 0 { Capsule().fill(Tone.moss).frame(width: f.size.width * CGFloat(fertig) / CGFloat(max(alle, 1))) }
                }
            }
            .frame(height: 5)
        }
    }
}

// MARK: Letztes Training

private struct LetztesKachel: View {
    @EnvironmentObject private var library: AppStore
    let breit: Bool
    var body: some View {
        let e = library.data.workouts.max { $0.date < $1.date }
        KachelKarte(art: .letztes, breit: breit, dazu: e.map { tagName(Calendar.current.startOfDay(for: $0.date)) } ?? "", symbol: e.map { Trainingsart.symbol($0.activity) }) {
            if let e {
                HStack(alignment: .firstTextBaseline) {
                    KachelZahl(zahl: dauerText(e.minutes * 60), groesse: breit ? 40 : 30)
                    if breit { Spacer(); Text("\(uhrzeit(e.date))–\(uhrzeit(e.ende))").font(.footnote).monospacedDigit().foregroundStyle(Tone.ink2) }
                }
                .padding(.top, 8)
                Text(Sprache.wort(e.activity)).font(.footnote.weight(.semibold)).foregroundStyle(Tone.ink).lineLimit(1)
                Spacer(minLength: breit ? 0 : 4)
                if !breit { KachelZeile(tagName(Calendar.current.startOfDay(for: e.date))) }
                if let puls = e.averageHeartRate { KachelZeile(T("Avg ", "Ø ") + "\(puls) bpm") }
            } else {
                KachelZahl(zahl: "—").padding(.top, 8)
                KachelZeile(T("No session yet", "Noch keine Einheit"))
            }
        }
    }
}

// MARK: Schlafqualität

@MainActor private func letzteNacht(_ library: AppStore, _ daten: Verlaufsdaten) -> Schlafnacht? { library.schlafnaechte(daten).max { $0.key < $1.key }?.value }
private func stundenText(_ sekunden: TimeInterval) -> String {
    let m = Int((sekunden / 60).rounded())
    return "\(m / 60):" + String(format: "%02d", m % 60)
}

private struct QualitaetKachel: View {
    @EnvironmentObject private var library: AppStore
    @ObservedObject private var verlauf = Tagesverlauf.shared
    let breit: Bool
    var body: some View {
        let nacht = letzteNacht(library, verlauf.daten).flatMap { $0.mitPhasen ? $0 : nil }
        KachelKarte(art: .schlafqualitaet, breit: breit, dazu: nacht.map { tagName(Calendar.current.startOfDay(for: $0.ende)) } ?? "") {
            if let nacht {
                VStack(spacing: breit ? 10 : 8) {
                    zeile(breit ? T("Sound sleep, approx.", "Fester Schlaf, ca.") : T("Sound", "Fest, ca."), dauer(nacht.festGeschaetzt), nacht.festGeschaetzt >= nacht.festZiel)
                    if let bis = nacht.bisTiefOderRem { zeile(breit ? T("Time to sound sleep, approx.", "Bis zum festen Schlaf, ca.") : T("Until then", "Bis dahin"), dauer(bis), bis <= Schlafnacht.bisFestZiel) }
                    if let unruhe = nacht.unruhe { zeile(T("Restless", "Unruhe"), dauer(unruhe), unruhe <= nacht.unruheZiel) }
                    zeile(breit ? T("Full awakenings", "Vollständiges Aufwachen") : T("Awake", "Wach"), "\(nacht.unterbrechungen.count)×", nacht.unterbrechungen.count < 2)
                }
                .padding(.top, 12)
            } else {
                Text(T("Needs sleep stages from Google Health.", "Braucht Schlafphasen aus Google Health.")).font(.caption).foregroundStyle(Tone.ink2).multilineTextAlignment(.leading).padding(.top, 10)
            }
        }
    }
    private func dauer(_ s: TimeInterval) -> String { breit ? dauerText(s) : s < 3600 ? "\(Int((s / 60).rounded())) min" : stundenText(s) }
    private func zeile(_ name: String, _ wert: String, _ gut: Bool) -> some View {
        HStack(spacing: 7) {
            Circle().fill(gut ? Tone.moss : Schlafphase.unruheFarbe).frame(width: 7, height: 7)
            Text(name).font(breit ? .subheadline : .caption).foregroundStyle(Tone.ink2)
            Spacer(minLength: 2)
            Text(wert).font(.figure(breit ? 20 : 17)).monospacedDigit().foregroundStyle(Tone.ink)
        }
        .lineLimit(1).minimumScaleFactor(0.75)
        .accessibilityElement(children: .combine).accessibilityHint(gut ? T("On target", "Im Ziel") : T("Off target", "Außerhalb des Ziels"))
    }
}

// MARK: Schritte der Woche

private struct Schrittwoche {
    /// Ältester Tag zuerst, heute zuletzt.
    let tage: [(tag: Date, wert: Double)]
    let ziel: Double
    /// Ohne heute, denn der Tag läuft noch.
    var schnitt: Double? { FitnessMath.mean(tage.dropLast().map(\.wert).filter { $0 > 0 }) }
    @MainActor init(_ library: AppStore, _ band: BandConnection) {
        let alle = library.schritteJeTag(band)
        tage = (0..<7).reversed().map { (tagVor($0), alle[tagVor($0)] ?? 0) }
        ziel = Double(max(library.data.goal, 1))
    }
}
private struct SchrittBalken: View {
    let woche: Schrittwoche
    let tage: Bool
    /// Kleine Kachel: Wochentage nur mit einem Buchstaben
    var eng = false
    var body: some View {
        let hoch = max(woche.tage.map(\.wert).max() ?? 0, woche.ziel)
        VStack(spacing: eng ? 3 : 5) {
            GeometryReader { f in
                HStack(alignment: .bottom, spacing: eng ? 4 : tage ? 8 : 3) {
                    ForEach(woche.tage, id: \.tag) { t in
                        RoundedRectangle(cornerRadius: tage ? 5 : 2, style: .continuous).fill(t.wert == 0 ? Tone.sunken : t.wert >= woche.ziel ? Tone.moss : Tone.moss.opacity(0.4))
                            .frame(height: max(4, f.size.height * CGFloat(t.wert / hoch)))
                    }
                }
                .frame(maxHeight: .infinity, alignment: .bottom)
            }
            if tage {
                HStack(spacing: eng ? 4 : 8) {
                    ForEach(woche.tage, id: \.tag) { t in
                        Text(datumText(t.tag, .dateTime.weekday(eng ? .narrow : .abbreviated))).font(.system(size: eng ? 9 : 11).weight(Calendar.current.isDateInToday(t.tag) ? .bold : .regular)).foregroundStyle(Tone.ink2).frame(maxWidth: .infinity)
                    }
                }
            }
        }
        .accessibilityHidden(true)
    }
}
private struct WochenschritteKachel: View {
    @EnvironmentObject private var band: BandConnection
    @EnvironmentObject private var library: AppStore
    let breit: Bool
    var body: some View {
        let woche = Schrittwoche(library, band)
        KachelKarte(art: .wochenschritte, breit: breit, dazu: T("Goal ", "Ziel ") + Int(woche.ziel).formatted(.number.locale(Sprache.locale))) {
            KachelZahl(zahl: woche.schnitt.map { Int($0).formatted(.number.locale(Sprache.locale)) } ?? "—", groesse: breit ? 40 : 34).padding(.top, 8)
            KachelZeile(breit ? T("Average per day, without today", "Durchschnitt am Tag, ohne heute") : T("per day, without today", "am Tag, ohne heute"))
            if !breit { Spacer(minLength: 0) }
            SchrittBalken(woche: woche, tage: true, eng: !breit).frame(height: breit ? 96 : 46).padding(.top, breit ? 12 : 4)
        }
    }
}

// MARK: Form

/// Nur mit bewerteten Einheiten, sonst leer.
@MainActor private func formStaende(_ library: AppStore) -> [TrainingState] {
    library.data.workouts.contains { $0.load != nil } ? Array(FitnessMath.training(library.data.workouts, days: 90).suffix(42)) : []
}
private struct FormKachel: View {
    @EnvironmentObject private var library: AppStore
    let breit: Bool
    var body: some View {
        let staende = formStaende(library)
        KachelKarte(art: .form, breit: breit, dazu: T("6 weeks", "6 Wochen")) {
            if let heute = staende.last {
                HStack(alignment: .firstTextBaseline) {
                    KachelZahl(zahl: Format.signed(heute.form), groesse: breit ? 40 : 36)
                    if breit { Spacer(); Text("Fitness \(Int(heute.fitness.rounded())) · " + T("Fatigue", "Ermüdung") + " \(Int(heute.fatigue.rounded()))").font(.footnote).monospacedDigit().foregroundStyle(Tone.ink2) }
                }
                .padding(.top, 8)
                KachelZeile(heute.form >= 0 ? T("Rested", "Erholt") : T("More load than usual", "Mehr Belastung als sonst"))
                if !breit { Spacer(minLength: 0) }
                Chart(staende) { s in
                    LineMark(x: .value("Tag", s.date), y: .value("Wert", s.fitness), series: .value("Reihe", "Fitness")).foregroundStyle(Tone.moss).lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
                    LineMark(x: .value("Tag", s.date), y: .value("Wert", s.fatigue), series: .value("Reihe", "Ermüdung")).foregroundStyle(Tone.ink3).lineStyle(StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [3, 3]))
                }
                .chartXAxis(.hidden).chartYAxis(.hidden).frame(height: breit ? 90 : 36).padding(.top, breit ? 12 : 4).allowsHitTesting(false).accessibilityHidden(true)
            } else {
                Text(T("Rate your sessions, then your form shows here.", "Bewerte deine Einheiten, dann steht hier deine Form.")).font(.caption).foregroundStyle(Tone.ink2).multilineTextAlignment(.leading).padding(.top, 10)
            }
        }
    }
}

// MARK: Flache Kacheln

/// Halb so hoch wie eine kleine: links Name und Zahl, rechts etwas zum Hinsehen (Ring, Kurve oder Knopf).
private struct FlacheKachel: View {
    @EnvironmentObject private var band: BandConnection
    @EnvironmentObject private var library: AppStore
    @EnvironmentObject private var live: LiveHeartRate
    @ObservedObject private var verlauf = Tagesverlauf.shared
    @ObservedObject private var gewicht = GewichtSpeicher.shared
    @ObservedObject private var gewohnheiten = GymHabitSpeicher.shared
    let art: Kachel
    let aktionen: KachelAktionen

    var body: some View {
        switch art {
        case .schritte:
            let heute = library.schritteJeTag(band)[tagVor(0)]
            karte(heute.map { Int($0).formatted(.number.locale(Sprache.locale)) }) { ring((heute ?? 0) / Double(max(library.data.goal, 1))) }
        case .schlaf: schlaf
        case .puls: puls.livePulsAn()
        case .akku:
            let prozent = band.deviceInfo?.batteryPercent
            karte(prozent.map(String.init), "%", symbol: akkuSymbol(prozent), farbe: akkuFarbe(prozent)) { ring(Double(prozent ?? 0) / 100, akkuFarbe(prozent)) }
        case .ruhepuls: metrik(.restingPulse)
        case .hrv: metrik(.hrvSDNN)
        case .schlafmitte: metrik(.sleepMidpoint)
        case .koerper: koerper
        case .erholung:
            let stand = library.readiness()
            karte(stand.map { "\($0.score)" }) { ring(Double(stand?.score ?? 0) / 100, stand?.band == "Low" ? Tone.signal : Tone.moss) }
        case .training:
            let diese = HabitDatum.wochenAnfang(Date())
            let minuten = library.data.workouts.filter { $0.date >= diese }.map(\.minutes).reduce(0, +)
            karte("\(Int(minuten))", "min") {
                RundKnopf(symbol: library.data.session == nil ? "play.fill" : "stopwatch.fill") { aktionen.einheit.wrappedValue = true }
                    .accessibilityLabel(library.data.session == nil ? T("Start session", "Einheit starten") : T("Open session", "Einheit öffnen"))
            }
        case .habits:
            let heute = HabitDatum.schluessel(Date()), alle = gewohnheiten.habits.count
            let fertig = gewohnheiten.habits.filter { $0.tage.contains(heute) }.count
            if (1...8).contains(alle) { haken(heute) } else { karte(alle == 0 ? nil : "\(fertig)/\(alle)") { ring(alle == 0 ? 0 : Double(fertig) / Double(alle)) } }
        case .wecker:
            let naechster = WeckerKachel.naechster(band)
            karte(naechster?.wecker.time) {
                if let naechster {
                    // Nur Tage, Stunden oder Minuten, sonst wird es zu lang
                    let stunden = naechster.zeit.timeIntervalSince(Date()) / 3600
                    Text(T("in ", "in ") + (stunden < 1 ? "\(max(1, Int(stunden * 60))) min" : stunden < 48 ? "\(Int(stunden.rounded())) h" : T("\(Int(stunden / 24)) d", "\(Int(stunden / 24)) T.")))
                        .font(.caption).monospacedDigit().foregroundStyle(Tone.ink2).lineLimit(1).minimumScaleFactor(0.7)
                }
            }
        case .gewicht:
            let letzte = gewicht.messungen(vorschau: library.preview).last
            karte(letzte.map { gewichtText($0.kg) }, "kg") {
                RundKnopf(symbol: "plus") { aktionen.wiegen.wrappedValue = true }.accessibilityLabel(T("Log weight", "Gewicht eintragen"))
            }
        case .timer: FlacherTimer()
        case .gym:
            TimelineView(.periodic(from: .now, by: 60)) { _ in
                let tag = gewohnheiten.gymTag, fertig = tag?.uebungen.filter(\.erledigt).count ?? 0, alle = tag?.uebungen.count ?? 0
                karte(alle == 0 ? nil : "\(fertig)/\(alle)", tag?.name ?? "") { ring(alle == 0 ? 0 : Double(fertig) / Double(alle)) }
            }
        case .letztes:
            let e = library.data.workouts.max { $0.date < $1.date }
            karte(e.map { "\(Int($0.minutes.rounded()))" }, "min", symbol: e.map { Trainingsart.symbol($0.activity) }) {
                if let e {
                    Text(Calendar.current.isDateInToday(e.date) ? T("Today", "Heute") : datumText(e.date, .dateTime.weekday(.abbreviated).day()))
                        .font(.caption).monospacedDigit().foregroundStyle(Tone.ink2).lineLimit(1).minimumScaleFactor(0.7)
                }
            }
        case .schlafqualitaet:
            let nacht = letzteNacht(library, verlauf.daten).flatMap { $0.mitPhasen ? $0 : nil }
            karte(nacht.map { stundenText($0.festGeschaetzt) }, T("sound", "fest, ca.")) {
                ring((nacht?.festGeschaetzt ?? 0) / ((nacht?.festZiel ?? 1) * 2), (nacht?.festGeschaetzt ?? 0) >= (nacht?.festZiel ?? 0) ? Tone.moss : Schlafphase.unruheFarbe)
            }
        case .wochenschritte:
            let woche = Schrittwoche(library, band)
            karte(woche.schnitt.map { Int($0).formatted(.number.locale(Sprache.locale)) }) { SchrittBalken(woche: woche, tage: false).frame(width: 56, height: 36) }
        case .form:
            let staende = formStaende(library)
            karte(staende.last.map { Format.signed($0.form) }) { linie(staende.map { (x: $0.date.timeIntervalSince1970, y: $0.fitness) }, Tone.moss) }
        }
    }

    private var name: String { art == .koerper ? T("Body", "Körper") : art.kurz }

    /// Habits zum Abhaken mit Anfangsbuchstaben: bis fünf in einer Reihe unter dem Namen, sonst in zwei Reihen ohne ihn.
    private func haken(_ heute: String) -> some View {
        let alle = gewohnheiten.habits, zwei = alle.count > 5
        return VStack(alignment: .leading, spacing: 4) {
            if !zwei { ueberschrift() }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: zwei ? 4 : 5), alignment: .leading, spacing: 2) {
                ForEach(alle) { h in
                    let farbe = HabitFarbe.farbe(h.farbe), ja = h.tage.contains(heute)
                    Button { gewohnheiten.umschalten(h.id, heute) } label: {
                        Group {
                            if ja { Image(systemName: "checkmark").font(.caption2.weight(.heavy)) } else { Text(h.name.prefix(1).uppercased()).font(.caption.weight(.bold)) }
                        }
                        .foregroundStyle(ja ? Tone.surface : farbe).frame(width: 25, height: 25)
                        .background(ja ? farbe : farbe.opacity(0.18), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .frame(maxWidth: .infinity, minHeight: 28).contentShape(Rectangle())
                    }
                    .buttonStyle(PressStyle()).accessibilityLabel(h.name).accessibilityValue(ja ? T("Done", "Erledigt") : T("Open", "Offen"))
                }
            }
        }
        .modifier(FlacherRahmen(getrennt: true))
        .sensoryFeedback(.selection, trigger: alle.filter { $0.tage.contains(heute) }.count)
    }

    private func ueberschrift(_ symbol: String? = nil, _ farbe: Color? = nil) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol ?? art.symbol).font(.caption2).foregroundStyle(farbe ?? art.farbe)
            Text(name).font(.caption2.weight(.medium)).foregroundStyle(Tone.ink2)
        }
        .lineLimit(1).minimumScaleFactor(0.7).frame(height: 14)
    }
    private func karte<Rechts: View>(_ zahl: String?, _ einheit: String = "", symbol: String? = nil, farbe: Color? = nil, @ViewBuilder rechts: () -> Rechts) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                ueberschrift(symbol, farbe)
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(zahl ?? "—").font(.figure(26)).monospacedDigit().foregroundStyle(Tone.ink).layoutPriority(1)
                    if !einheit.isEmpty, zahl != nil { Text(einheit).font(.system(size: 11)).foregroundStyle(Tone.ink2) }
                }
                .lineLimit(1).minimumScaleFactor(0.6)
            }
            Spacer(minLength: 0)
            rechts()
        }
        .modifier(FlacherRahmen(getrennt: [.training, .gewicht].contains(art)))
    }

    private func ring(_ anteil: Double, _ farbe: Color = Tone.moss) -> some View { bogen([(farbe, min(1, max(0, anteil)))]) }
    /// Abschnitte hintereinander auf einem Ring, Anteile zusammen höchstens 1.
    private func bogen(_ teile: [(farbe: Color, anteil: Double)]) -> some View {
        ZStack {
            Circle().stroke(Tone.sunken, lineWidth: 6)
            ForEach(teile.indices, id: \.self) { i in
                let von = teile[..<i].map(\.anteil).reduce(0, +)
                if teile[i].anteil > 0 {
                    Circle().trim(from: von, to: von + teile[i].anteil).stroke(teile[i].farbe, style: StrokeStyle(lineWidth: 6, lineCap: teile.count == 1 ? .round : .butt))
                }
            }
            .rotationEffect(.degrees(-90))
        }
        .padding(3).frame(width: 42, height: 42).accessibilityHidden(true)
    }

    private var schlaf: some View {
        let letzte = library.schlafnaechte(verlauf.daten).max { $0.key < $1.key }
        let wert = library.points(.sleepHours).last
        let nacht = letzte.flatMap { $0.key >= wert?.date ?? .distantPast ? $0.value : nil }
        let minuten = (nacht?.geschlafen ?? wert.map { $0.value * 3600 }).map { Int(($0 / 60).rounded()) }
        let teile = [Schlafphase.wach, .rem, .leicht, .tief, .schlaf].compactMap { p -> (phase: Schlafphase, dauer: Double)? in
            let d = nacht?.dauer(p) ?? 0
            return d > 0 ? (p, d) : nil
        }
        let summe = max(teile.map(\.dauer).reduce(0, +), 1)
        return karte(minuten.map { stundenText(Double($0) * 60) }, T("h", "Std.")) {
            bogen(teile.map { ($0.phase.farbe, $0.dauer / summe) })
        }
    }

    private var puls: some View {
        let punkte = (library.preview ? Tagesverlauf.beispiel : verlauf.daten).pulspunkte(tagVor(0))
        let jetzt = live.jetzt
        let bpm = jetzt ?? letzterPuls(band, punkte)?.bpm
        return karte(bpm.map(String.init), "bpm") {
            if jetzt != nil { LiveMarke() } else { linie(punkte.suffix(36).map { (x: $0.zeit.timeIntervalSince1970, y: Double($0.bpm)) }, Tone.heart) }
        }
    }

    private func metrik(_ kind: MetricKind) -> some View {
        let alle = library.points(kind)
        return karte(alle.last.map { Format.value($0.value, kind) }, kind == .sleepMidpoint ? T("", "Uhr") : kind.unit) {
            linie(alle.filter { $0.date >= tagVor(6) }.map { (x: $0.date.timeIntervalSince1970, y: $0.value) }, art.farbe)
        }
    }

    private var koerper: some View {
        VStack(alignment: .leading, spacing: 5) {
            ueberschrift()
            HStack(spacing: 6) {
                ForEach([MetricKind.hrvSDNN, .restingPulse, .sleepHours]) { kind in
                    let punkte = library.points(kind), signal = FitnessMath.signal(kind, punkte)
                    HStack(spacing: 5) {
                        Circle().fill(signal.map { $0.shown(kind.decimals) == .within ? Tone.moss : Tone.signal } ?? Tone.ink3).frame(width: 6, height: 6)
                        Text((signal?.recent ?? punkte.last?.value).map { Format.value($0, kind) } ?? "—").font(.figure(20)).monospacedDigit().foregroundStyle(Tone.ink)
                    }
                    .lineLimit(1).minimumScaleFactor(0.6).frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .ignore).accessibilityLabel(kind.short)
                    .accessibilityValue((signal?.recent ?? punkte.last?.value).map { Format.value($0, kind) } ?? "—")
                }
            }
        }
        .modifier(FlacherRahmen())
    }

    /// Kleine Kurve ohne Achsen, 56 mal 30 Punkte.
    @ViewBuilder private func linie(_ werte: [(x: Double, y: Double)], _ farbe: Color) -> some View {
        if werte.count > 1 {
            let xs = werte.map(\.x), ys = werte.map(\.y)
            let links = xs.min()!, weite = max(xs.max()! - links, 1), tief = ys.min()!, hoehe = max(ys.max()! - tief, 0.1)
            GeometryReader { f in
                Path { p in
                    for (i, w) in werte.enumerated() {
                        let ort = CGPoint(x: f.size.width * (w.x - links) / weite, y: f.size.height * (1 - (w.y - tief) / hoehe))
                        if i == 0 { p.move(to: ort) } else { p.addLine(to: ort) }
                    }
                }
                .stroke(farbe, style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
            }
            .frame(width: 56, height: 30).accessibilityHidden(true)
        }
    }
}

/// Zeit antippen öffnet die Auswahl, der Knopf startet.
private struct FlacherTimer: View {
    @ObservedObject private var timer = TimerSteuerung.shared
    var body: some View {
        TimelineView(.periodic(from: .now, by: FitbitTimer.laufend.isEmpty ? 15 : 1)) { _ in
            let naechster = FitbitTimer.laufend.first
            let zeit = naechster.map(TimerSteuerung.rest) ?? TimerSteuerung.text(timer.minuten)
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 5) {
                        Image(systemName: Kachel.timer.symbol).font(.caption2).foregroundStyle(Kachel.timer.farbe)
                        Text(naechster.map { T("until ", "bis ") + uhrzeit($0.faellig) } ?? Kachel.timer.kurz).font(.caption2.weight(.medium)).monospacedDigit().foregroundStyle(Tone.ink2)
                    }
                    .lineLimit(1).frame(height: 14)
                    if naechster == nil {
                        Menu {
                            Picker(T("Time", "Zeit"), selection: $timer.minuten) {
                                ForEach(Set(TimerSteuerung.schnell + [1, 3, timer.minuten]).sorted(), id: \.self) { m in Text("\(m) min").tag(m) }
                            }
                        } label: {
                            HStack(spacing: 4) { zahl(zeit); Image(systemName: "chevron.up.chevron.down").font(.caption2.weight(.semibold)).foregroundStyle(Tone.ink2) }.contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).accessibilityLabel(T("Choose time", "Zeit wählen")).accessibilityValue("\(timer.minuten) min")
                    } else { zahl(zeit) }
                }
                Spacer(minLength: 0)
                TimerKnopf(laeuft: naechster != nil)
            }
            .modifier(FlacherRahmen(getrennt: true))
        }
    }
    private func zahl(_ zeit: (zahl: String, einheit: String)) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(zeit.zahl).font(.figure(26)).monospacedDigit().foregroundStyle(Tone.ink)
            Text(zeit.einheit).font(.system(size: 11)).foregroundStyle(Tone.ink2)
        }
        .lineLimit(1).fixedSize()
    }
}

private struct FlacherRahmen: ViewModifier {
    /// Knöpfe darin einzeln vorlesen
    var getrennt = false
    func body(content: Content) -> some View {
        content.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(Tone.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .accessibilityElement(children: getrennt ? .contain : .combine)
    }
}

// MARK: - Seite hinter einer Kachel

struct KachelSeite: View {
    let art: Kachel
    @State private var methoden = false
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) { inhalt }
                .padding(.horizontal, 16).padding(.top, 6).padding(.bottom, 28)
        }
        .screenBackground()
        .navigationTitle(art.titel).navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $methoden) { NavigationStack { MethodsScreen() } }
    }
    @ViewBuilder private var inhalt: some View {
        switch art {
        case .schritte: SchrittTagKarte(); MetrikDetail(kind: .steps)
        case .schlaf: SchlafTagAnsicht { EmptyView() }
        case .puls: LivePulsKarte(); PulsTagAnsicht().livePulsAn()
        case .akku: AkkuSeite()
        case .ruhepuls: MetrikDetail(kind: .restingPulse)
        case .hrv: MetrikDetail(kind: .hrvSDNN)
        case .schlafmitte: MetrikDetail(kind: .sleepMidpoint)
        case .koerper: KoerperSeite()
        case .erholung: ErholungKachel(breit: true, methoden: $methoden); KoerperSeite()
        case .training: TrainingDetail(); MethodenKnopf()
        case .habits: HabitTrackerView()
        case .gewicht: GewichtSeite()
        case .timer: TimerSeite()
        case .letztes, .form: TrainingDetail(); MethodenKnopf()
        case .schlafqualitaet: SchlafTagAnsicht { EmptyView() }
        case .wochenschritte: SchrittTagKarte(); MetrikDetail(kind: .steps)
        case .wecker, .gym: EmptyView()  // öffnen sich als eigenes Fenster
        }
    }
}
// Ende Version 6
