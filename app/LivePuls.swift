// Version 1 · Live-Puls auf „Heute“: Zusatz zu Pebble (Stand ac1b90f)
//
// Solange die Puls-Kachel oder ihre Seite zu sehen und die App offen ist, hört Pebbles LiveHeartRate mit, was das Armband
// sendet. Dafür muss in Google Health „Herzfrequenz teilen“ an sein. Ist es aus, bleibt alles wie vorher (letzter Wert).
// - Erst nach dem Lesen des Armbands verbinden, damit sich beides nicht in die Quere kommt.
// - Beim Verlassen trennen (Akku). Läuft ein Training, gehört die Verbindung dem Training und bleibt bestehen.

import Combine
import SwiftUI

@MainActor
final class LivePulsWaechter {
    static let shared = LivePulsWaechter()
    private var zuschauer = 0
    private var offen = true
    private var takt: Timer?
    private var abos: [AnyCancellable] = []
    private var versuche = 0
    private var naechster = Date.distantPast
    /// Seit wann niemand mehr zusieht. Kurz warten, damit der Wechsel Kachel → Seite die Verbindung nicht abreißen lässt.
    private var leerSeit: Date?
    private var live: LiveHeartRate { Services.shared.liveHeart }

    private init() {
        let zentrale = NotificationCenter.default
        zentrale.publisher(for: UIApplication.didEnterBackgroundNotification).sink { [weak self] _ in
            MainActor.assumeIsolated { self?.offen = false; self?.trennen() }
        }.store(in: &abos)
        zentrale.publisher(for: UIApplication.willEnterForegroundNotification).sink { [weak self] _ in
            MainActor.assumeIsolated { self?.offen = true; self?.vonVorn() }
        }.store(in: &abos)
    }

    func dazu() {
        zuschauer += 1; leerSeit = nil
        if zuschauer == 1 { vonVorn() }
    }
    func weg() {
        zuschauer = max(0, zuschauer - 1)
        if zuschauer == 0 { leerSeit = Date() }
    }

    private func vonVorn() {
        versuche = 0; naechster = .distantPast
        guard zuschauer > 0, takt == nil else { return }
        takt = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.pruefen() }
        }
        pruefen()
    }

    private func pruefen() {
        if zuschauer == 0 {
            if let leerSeit, Date().timeIntervalSince(leerSeit) > 2 { trennen() }
            return
        }
        let band = Services.shared.band
        guard offen, band.keysReady, !band.active, !Services.shared.library.preview else { return }
        switch live.state {
        case .streaming: versuche = 0; naechster = .distantPast
        case .searching: break
        case .off, .unavailable:
            guard Date() >= naechster else { return }
            // Nichts gefunden (Teilen aus, Armband nicht da): immer seltener suchen, höchstens alle 10 Minuten
            versuche += 1
            naechster = Date().addingTimeInterval(min(600, 30 * pow(2, Double(versuche - 1))))
            live.start()
        }
    }

    private func trennen() {
        takt?.invalidate(); takt = nil
        if Services.shared.library.data.session == nil, live.state != .off { live.stop() }
    }
}

extension View {
    /// Hält den Live-Puls an, solange diese Ansicht zu sehen ist.
    func livePulsAn() -> some View {
        onAppear { LivePulsWaechter.shared.dazu() }.onDisappear { LivePulsWaechter.shared.weg() }
    }
}

extension LiveHeartRate {
    /// Nur solange wirklich Werte ankommen.
    var jetzt: Int? { state == .streaming ? bpm : nil }
}

/// „● Live“
struct LiveMarke: View {
    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(Tone.heart).frame(width: 6, height: 6)
            Text("Live").font(.caption.weight(.semibold)).foregroundStyle(Tone.heart)
        }
    }
}

/// Karte über der Pulskurve auf der Seite hinter der Kachel, nur wenn Werte ankommen.
struct LivePulsKarte: View {
    @EnvironmentObject private var live: LiveHeartRate
    var body: some View {
        if let bpm = live.jetzt {
            Card {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: "heart.fill").foregroundStyle(Tone.heart)
                    Text("\(bpm)").font(.figure(44)).monospacedDigit().contentTransition(.numericText(value: Double(bpm))).animation(.snappy, value: bpm)
                    Text("bpm").font(.footnote).foregroundStyle(Tone.ink2)
                    Spacer()
                    LiveMarke()
                }
            }
            .accessibilityElement(children: .combine)
        }
    }
}
// Ende Version 1
