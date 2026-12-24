// Version 1 · App-Seite des Widgets: schreibt die Kopie der Werte und übernimmt Haken aus dem Widget.
// Eingehängt über einbauen.sh: PebbleApp.swift → WidgetAbgleich.shared.starten() am Ende von init().

import Combine
import UIKit
import WidgetKit

final class WidgetAbgleich {
    static let shared = WidgetAbgleich()
    private var abos = Set<AnyCancellable>()
    private var zuletzt: WidgetDaten?
    private init() {}

    func starten() {
        guard abos.isEmpty else { return }
        let dienste = Services.shared
        let aenderungen: [AnyPublisher<Void, Never>] = [
            dienste.library.$data.map { _ -> Void in }.eraseToAnyPublisher(),
            dienste.band.$activity.map { _ -> Void in }.eraseToAnyPublisher(),
            dienste.band.$deviceInfo.map { _ -> Void in }.eraseToAnyPublisher(),
            GymHabitSpeicher.shared.$habits.map { _ -> Void in }.eraseToAnyPublisher(),
        ]
        Publishers.MergeMany(aenderungen)
            .debounce(for: .seconds(0.5), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in self?.abgleichen() }
            .store(in: &abos)

        let zentrale = NotificationCenter.default
        zentrale.publisher(for: UIApplication.didBecomeActiveNotification)
            .sink { [weak self] _ in self?.abgleichen(); self?.healthAuffrischen() }
            .store(in: &abos)
        zentrale.publisher(for: UIApplication.didEnterBackgroundNotification)
            .sink { [weak self] _ in self?.abgleichen() }
            .store(in: &abos)
    }

    private func abgleichen() {
        let dienste = Services.shared
        // Beispieldaten (Vorschau-Modus) gehören nicht ins Widget.
        guard !dienste.library.preview, !dienste.band.preview else { return }

        // 1. Haken aus dem Widget übernehmen, erst danach die Kopie schreiben.
        for klick in WidgetAblage.klicks() {
            GymHabitSpeicher.shared.habit(klick.habit) { h in
                if klick.erledigt { h.tage.insert(klick.tag) } else { h.tage.remove(klick.tag) }
            }
            try? FileManager.default.removeItem(at: klick.datei)
        }

        // 2. Nur bei echter Änderung schreiben und das Widget neu zeichnen lassen.
        let neu = daten()
        guard neu != zuletzt, WidgetAblage.sichern(neu) else { return }
        zuletzt = neu
        WidgetCenter.shared.reloadAllTimelines()
    }

    private func daten() -> WidgetDaten {
        let library = Services.shared.library, band = Services.shared.band
        func letzter(_ art: MetricKind) -> WidgetWert? {
            library.points(art).last.map { WidgetWert(wert: $0.value, am: $0.date) }
        }
        var d = WidgetDaten()
        d.ziel = library.data.goal
        if let messung = band.activity, let schritte = messung.steps {
            d.schritte = WidgetWert(wert: Double(schritte), am: messung.readAt)
        }
        d.akku = band.deviceInfo?.batteryPercent
        d.schritteTag = letzter(.steps)
        d.schlaf = letzter(.sleepHours)
        d.ruhepuls = letzter(.restingPulse)
        d.hrv = letzter(.hrvSDNN)
        if let r = library.readiness() {
            d.bereitschaft = WidgetWert(wert: Double(r.score), am: Calendar.current.startOfDay(for: Date()))
        }
        let ab = WidgetAblage.tagSchluessel(HabitDatum.plus(-30, Date()))
        d.habits = GymHabitSpeicher.shared.habits.map { h in
            WidgetHabit(id: h.id, name: h.name, farbe: h.farbe, tage: h.tage.filter { $0 >= ab })
        }
        return d
    }

    /// Pebble liest Apple Health sonst nur auf Knopfdruck, dann wären die Werte im Widget schnell alt.
    /// Nur, wenn schon einmal importiert wurde, und höchstens einmal je Stunde.
    private func healthAuffrischen() {
        let dienste = Services.shared
        guard let stand = dienste.library.data.healthReadAt, Date().timeIntervalSince(stand) > 3600 else { return }
        dienste.health.refresh(into: dienste.library)
    }
}
// Ende Version 1
