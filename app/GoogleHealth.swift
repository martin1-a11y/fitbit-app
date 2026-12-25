// Version 5 · Direkt von Google Health, ohne Apple Health und Kurzbefehl: Zusatz zu Pebble (Stand ac1b90f)
//
// Google Health API v4 (https://developers.google.com/health). Holt Schlaf mit Phasen und kurzen Wachmomenten, Puls je
// 5 Minuten, Ruhepuls, HRV, Schritte und Trainings (weiter in Training.swift). Nur lesen, es wird nichts zu Google geschickt.
// - Anmeldung: OAuth mit einer eigenen Client-ID vom Typ „iOS“ (kein Geheimnis nötig, dafür PKCE). Sie gehört dem Nutzer, wird in
//   der App eingetragen („fitbitTimer.googleClientID“) und steht NICHT im öffentlichen Repo. Der Zugang liegt im Schlüsselbund.
// - Abruf beim Öffnen der App (höchstens alle 3 Minuten) und beim Ziehen auf „Heute“. Beim ersten Mal erst
//   die letzte Woche, dann 90 Tage, später nur die letzten 3 Tage.
// - Gespeichert als eigene Quelle „google“, andere Quellen bleiben unberührt. Die HRV ist hier RMSSD, bei Apple SDNN.
// Neue Werte vom Armband hat Google erst, wenn die Google-Health-App sie abgeglichen hat.

import BackgroundTasks
import AuthenticationServices
import Combine
import CryptoKit
import Security
import SwiftUI

// MARK: - Was Google liefert

/// Ganze Zahlen kommen als Text („58“), Kommazahlen als Zahl. Beides lesen.
private struct GZahl: Decodable {
    let wert: Double
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let z = try? c.decode(Double.self) { wert = z }
        else if let z = Double(try c.decode(String.self)) { wert = z }
        else { throw DecodingError.dataCorruptedError(in: c, debugDescription: "keine Zahl") }
    }
}
private struct GDatum: Decodable {
    let year: Int?, month: Int?, day: Int?
    var tag: Date? {
        guard let year, let month, let day else { return nil }
        return Calendar.current.date(from: DateComponents(year: year, month: month, day: day))
    }
}
private struct GAbschnitt: Decodable { let startTime: String?, endTime: String?, type: String? }
private struct GSchlaf: Decodable {
    let interval: GAbschnitt?
    let stages: [GAbschnitt]?
    let shortAwakenings: [GAbschnitt]?
}
private struct GRuhepuls: Decodable { let date: GDatum?; let beatsPerMinute: GZahl? }
private struct GHRV: Decodable { let date: GDatum?; let averageHeartRateVariabilityMilliseconds: GZahl? }
private struct GZonenzeit: Decodable { let lightTime: String?, moderateTime: String?, vigorousTime: String?, peakTime: String? }
private struct GTraining: Decodable {
    struct Werte: Decodable {
        let caloriesKcal: GZahl?, averageHeartRateBeatsPerMinute: GZahl?, distanceMillimeters: GZahl?, steps: GZahl?, activeZoneMinutes: GZahl?
        let heartRateZoneDurations: GZonenzeit?
    }
    let exerciseType: String?, interval: GAbschnitt?, metricsSummary: Werte?
}
private struct GZonen: Decodable {
    struct Zone: Decodable { let heartRateZoneType: String?, minBeatsPerMinute: GZahl? }
    let heartRateZones: [Zone]?
}
private struct GPunkt: Decodable { let dataPointName: String?; let exercise: GTraining?; let dailyHeartRateZones: GZonen?; let sleep: GSchlaf?; let dailyRestingHeartRate: GRuhepuls?; let dailyHeartRateVariability: GHRV? }
private struct GSumme: Decodable {
    struct Puls: Decodable { let beatsPerMinuteAvg: GZahl?, beatsPerMinuteMax: GZahl? }
    struct Schritte: Decodable { let countSum: GZahl? }
    struct Zeit: Decodable { let date: GDatum? }
    let startTime: String?
    let civilStartTime: Zeit?
    let heartRate: Puls?
    let steps: Schritte?
}
private struct GSeite: Decodable { let dataPoints: [GPunkt]?; let rollupDataPoints: [GSumme]?; let nextPageToken: String? }
private struct GFehler: Decodable {
    struct Inhalt: Decodable {
        struct Detail: Decodable { let reason: String? }
        let message: String?
        let details: [Detail]?
    }
    let error: Inhalt?
}

enum GoogleFehler: LocalizedError {
    case abgelaufen, abgebrochen, text(String)
    var errorDescription: String? {
        switch self {
        case .abgelaufen: return T("Your Google sign-in has expired. Please sign in again.", "Die Google-Anmeldung ist abgelaufen. Bitte neu anmelden.")
        case .abgebrochen: return T("Sign-in cancelled.", "Anmeldung abgebrochen.")
        case .text(let t): return t
        }
    }
}

// MARK: - Abruf

/// Reine Netzarbeit, läuft neben der Oberfläche her.
private struct GoogleAbruf {
    let schluessel: String
    private static let basis = "https://health.googleapis.com/v4/users/me/dataTypes/"

    struct Schlaf { var phasen: [Schlafabschnitt] = []; var kurz: [Schlafabschnitt] = [] }

    static func zeit(_ text: String?) -> Date? {
        guard let text else { return nil }
        let f = ISO8601DateFormatter()
        if let d = f.date(from: text) { return d }
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: text)
    }
    static func text(_ zeit: Date) -> String { ISO8601DateFormatter().string(from: zeit) }
    private static func tagText(_ tag: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: tag)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    private func seite(_ anfrage: URLRequest) async throws -> GSeite {
        var anfrage = anfrage
        anfrage.setValue("Bearer " + schluessel, forHTTPHeaderField: "Authorization")
        anfrage.timeoutInterval = 30
        for versuch in 0... {
            let (daten, antwort) = try await URLSession.shared.data(for: anfrage)
            let code = (antwort as? HTTPURLResponse)?.statusCode ?? 0
            if code == 200 { return try JSONDecoder().decode(GSeite.self, from: daten) }
            // Überlastet: kurz warten, dann noch einmal
            if [429, 503, 504].contains(code), versuch < 2 {
                try await Task.sleep(nanoseconds: UInt64((Double(versuch) * 2 + 1 + Double.random(in: 0...0.5)) * 1_000_000_000))
                continue
            }
            if code == 401 { throw GoogleFehler.abgelaufen }
            let fehler = try? JSONDecoder().decode(GFehler.self, from: daten)
            if fehler?.error?.details?.contains(where: { $0.reason == "ACCOUNT_NOT_LINKED" }) == true {
                throw GoogleFehler.text(T("This Google account isn’t the one used in the Google Health app.", "Mit diesem Google-Konto ist die Google-Health-App nicht angemeldet. Nimm dasselbe Konto wie dort."))
            }
            throw GoogleFehler.text("Google \(code): " + (fehler?.error?.message ?? T("unknown error", "unbekannter Fehler")))
        }
        throw GoogleFehler.abgebrochen  // wird nie erreicht
    }

    /// Einzelne Messungen, alle Seiten.
    private func liste(_ art: String, filter: String, groesse: Int) async throws -> [GPunkt] {
        var alle: [GPunkt] = [], weiter: String?
        repeat {
            var teile = URLComponents(string: Self.basis + art + "/dataPoints:reconcile")!
            teile.queryItems = [URLQueryItem(name: "filter", value: filter), URLQueryItem(name: "pageSize", value: "\(groesse)")]
                + (weiter.map { [URLQueryItem(name: "pageToken", value: $0)] } ?? [])
            let s = try await seite(URLRequest(url: teile.url!))
            alle += s.dataPoints ?? []
            weiter = s.nextPageToken.flatMap { $0.isEmpty ? nil : $0 }
        } while weiter != nil
        return alle
    }
    /// Von Google zusammengefasste Werte, alle Seiten.
    private func summen(_ art: String, _ befehl: String, _ inhalt: [String: Any]) async throws -> [GSumme] {
        var alle: [GSumme] = [], weiter: String?
        repeat {
            var koerper = inhalt
            if let weiter { koerper["pageToken"] = weiter }
            var anfrage = URLRequest(url: URL(string: Self.basis + art + "/dataPoints:" + befehl)!)
            anfrage.httpMethod = "POST"
            anfrage.setValue("application/json", forHTTPHeaderField: "Content-Type")
            anfrage.httpBody = try JSONSerialization.data(withJSONObject: koerper)
            let s = try await seite(anfrage)
            alle += s.rollupDataPoints ?? []
            weiter = s.nextPageToken.flatMap { $0.isEmpty ? nil : $0 }
        } while weiter != nil
        return alle
    }

    /// Alle Schlafzeiten, die ab `ab` enden.
    func schlaf(ab: Date) async throws -> Schlaf {
        let punkte = try await liste("sleep", filter: "sleep.interval.end_time >= \"\(Self.text(ab))\"", groesse: 25)
        func abschnitte(_ roh: [GAbschnitt]?) -> [Schlafabschnitt] {
            (roh ?? []).compactMap { a in
                guard let von = Self.zeit(a.startTime), let bis = Self.zeit(a.endTime), bis > von else { return nil }
                let phase: Schlafphase
                switch a.type {
                case "AWAKE": phase = .wach
                case "REM": phase = .rem
                case "LIGHT": phase = .leicht
                case "DEEP": phase = .tief
                default: phase = .schlaf
                }
                return Schlafabschnitt(start: von, ende: bis, phase: phase)
            }
        }
        let sitzungen = punkte.compactMap(\.sleep).map { s -> Schlaf in
            var phasen = abschnitte(s.stages)
            if phasen.isEmpty { phasen = abschnitte([s.interval].compactMap { $0 }) }
            return Schlaf(phasen: phasen.sorted { $0.start < $1.start }, kurz: abschnitte(s.shortAwakenings).map { Schlafabschnitt(start: $0.start, ende: $0.ende, phase: .wach) })
        }
        // Dieselbe Nacht aus zwei Quellen: die genauere behalten
        var ergebnis = Schlaf(), belegt: [DateInterval] = []
        for s in sitzungen.sorted(by: { $0.phasen.count > $1.phasen.count }) {
            guard let von = s.phasen.first?.start, let bis = s.phasen.map(\.ende).max() else { continue }
            let zeitraum = DateInterval(start: von, end: bis)
            if belegt.contains(where: { ($0.intersection(with: zeitraum)?.duration ?? 0) > 60 }) { continue }
            belegt.append(zeitraum)
            ergebnis.phasen += s.phasen; ergebnis.kurz += s.kurz
        }
        return ergebnis
    }

    /// Schlüssel wie in Verlaufsdaten.puls. Google mittelt selbst über 5 Minuten, höchstens 14 Tage je Anfrage.
    func puls(ab: Date) async throws -> [Int: Int] {
        let raster = Verlaufsdaten.raster, jetzt = Date()
        var stuecke: [(Date, Date)] = [], von = Date(timeIntervalSince1970: (ab.timeIntervalSince1970 / raster).rounded(.down) * raster)
        while von < jetzt { let bis = min(von.addingTimeInterval(13 * 86400), jetzt); stuecke.append((von, bis)); von = bis }
        return try await withThrowingTaskGroup(of: [Int: Int].self) { gruppe in
            for (von, bis) in stuecke {
                gruppe.addTask {
                    let punkte = try await summen("heart-rate", "rollUp", ["range": ["startTime": Self.text(von), "endTime": Self.text(bis)], "windowSize": "\(Int(raster))s", "pageSize": 5000])
                    var werte: [Int: Int] = [:]
                    for s in punkte {
                        if let zeit = Self.zeit(s.startTime), let bpm = s.heartRate?.beatsPerMinuteAvg?.wert, (25...240).contains(bpm) {
                            werte[Int(zeit.timeIntervalSince1970 / raster)] = Int(bpm.rounded())
                        }
                    }
                    return werte
                }
            }
            var alle: [Int: Int] = [:]
            for try await teil in gruppe { alle.merge(teil) { _, neu in neu } }
            return alle
        }
    }

    /// Alle Trainings, die ab dem Tag `ab` beginnen. Google filtert hier nur nach der Ortszeit des Beginns.
    func trainings(ab: Date) async throws -> [GoogleTraining] {
        func sekunden(_ t: String?) -> Double { t.flatMap { Double($0.replacingOccurrences(of: "s", with: "")) } ?? 0 }
        let punkte = try await liste("exercise", filter: "exercise.interval.civil_start_time >= \"\(Self.tagText(ab))\"", groesse: 25)
        var gesehen = Set<String>()
        return punkte.compactMap { p in
            guard let t = p.exercise, let von = Self.zeit(t.interval?.startTime), let bis = Self.zeit(t.interval?.endTime), bis > von else { return nil }
            let id = p.dataPointName?.split(separator: "/").last.map(String.init) ?? "\(Int(von.timeIntervalSince1970))"
            guard gesehen.insert(id).inserted else { return nil }
            let w = t.metricsSummary
            return GoogleTraining(id: id, start: von, ende: bis, art: t.exerciseType ?? "WORKOUT", kcal: w?.caloriesKcal?.wert,
                                  schnitt: w?.averageHeartRateBeatsPerMinute.flatMap { $0.wert > 0 ? Int($0.wert) : nil }, meter: w?.distanceMillimeters.map { $0.wert / 1000 },
                                  schritte: w?.steps.map { Int($0.wert) }, zonenminuten: w?.activeZoneMinutes.map { Int($0.wert) },
                                  zonen: w?.heartRateZoneDurations.map { [sekunden($0.lightTime), sekunden($0.moderateTime), sekunden($0.vigorousTime), sekunden($0.peakTime)] })
        }
    }
    /// Puls für ein Training alle 10 Sekunden, so fein wie in der Google-Health-App (Minutenwerte bügeln die Spitzen glatt).
    /// Bei sehr langen Trainings gröber, damit höchstens rund 1100 Punkte zu zeichnen sind.
    func genauerPuls(von: Date, bis: Date) async throws -> [Trainingspuls.Punkt] {
        let fenster = max(10, Int((bis.timeIntervalSince(von) / 11000).rounded(.up)) * 10)
        let werte = try await summen("heart-rate", "rollUp", ["range": ["startTime": Self.text(von), "endTime": Self.text(bis)], "windowSize": "\(fenster)s", "pageSize": 5000])
            .compactMap { s -> (Date, Double, Double)? in
                guard let zeit = Self.zeit(s.startTime), let bpm = s.heartRate?.beatsPerMinuteAvg?.wert, (25...240).contains(bpm) else { return nil }
                return (zeit, bpm, s.heartRate?.beatsPerMinuteMax?.wert ?? bpm)
            }.sorted { $0.0 < $1.0 }
        var punkte: [Trainingspuls.Punkt] = [], stueck = 0
        for (zeit, bpm, hoch) in werte {
            if let letzter = punkte.last, zeit.timeIntervalSince(letzter.zeit) > 5 * 60 { stueck += 1 }
            punkte.append(.init(zeit: zeit, bpm: bpm, hoch: hoch, stueck: stueck))
        }
        return punkte
    }
    /// Ab wann Mittel, Intensiv und Höchstleistung beginnen (bpm), für diesen Tag.
    func zonengrenzen(_ tag: Date) async throws -> [Double]? {
        let danach = Calendar.current.date(byAdding: .day, value: 1, to: tag)!
        let zonen = try await liste("daily-heart-rate-zones", filter: "daily_heart_rate_zones.date >= \"\(Self.tagText(tag))\" AND daily_heart_rate_zones.date < \"\(Self.tagText(danach))\"", groesse: 10)
            .compactMap(\.dailyHeartRateZones?.heartRateZones).first ?? []
        let werte = ["MODERATE", "VIGOROUS", "PEAK"].compactMap { art in zonen.first { $0.heartRateZoneType == art }?.minBeatsPerMinute?.wert }
        return werte.count == 3 && werte == werte.sorted() ? werte : nil
    }

    func ruhepuls(ab: Date) async throws -> [Date: Double] {
        let punkte = try await liste("daily-resting-heart-rate", filter: "daily_resting_heart_rate.date >= \"\(Self.tagText(ab))\"", groesse: 1000)
        return jeTag(punkte.map { ($0.dailyRestingHeartRate?.date?.tag, $0.dailyRestingHeartRate?.beatsPerMinute?.wert) })
    }
    func hrv(ab: Date) async throws -> [Date: Double] {
        let punkte = try await liste("daily-heart-rate-variability", filter: "daily_heart_rate_variability.date >= \"\(Self.tagText(ab))\"", groesse: 1000)
        return jeTag(punkte.map { ($0.dailyHeartRateVariability?.date?.tag, $0.dailyHeartRateVariability?.averageHeartRateVariabilityMilliseconds?.wert) })
    }
    /// Tagessummen bis einschließlich heute, höchstens 90 Tage.
    func schritte(ab: Date) async throws -> [Date: Double] {
        func datum(_ d: Date) -> [String: Any] {
            let c = Calendar.current.dateComponents([.year, .month, .day], from: d)
            return ["date": ["year": c.year ?? 0, "month": c.month ?? 0, "day": c.day ?? 0]]
        }
        let punkte = try await summen("steps", "dailyRollUp", ["range": ["start": datum(ab), "end": datum(Calendar.current.date(byAdding: .day, value: 1, to: Date())!)], "windowSizeDays": 1])
        return jeTag(punkte.map { ($0.civilStartTime?.date?.tag, $0.steps?.countSum?.wert) })
    }
    private func jeTag(_ paare: [(Date?, Double?)]) -> [Date: Double] {
        var tage: [Date: Double] = [:]
        for (tag, wert) in paare { if let tag, let wert, wert > 0 { tage[tag] = wert } }
        return tage
    }
}

/// Schritte von heute: vom Armband oder von Google, je nachdem, wer weiter ist.
extension AppStore {
    func schritteHeute(_ armband: ActivityReading?) -> Int? {
        let gelesen = armband.flatMap { Calendar.current.isDateInToday($0.readAt) ? $0.steps : nil }
        let gespeichert = points(.steps).last.flatMap { Calendar.current.isDateInToday($0.date) && $0.sourceID == GoogleHealth.quelle ? Int($0.value) : nil }
        return [gelesen, gespeichert].compactMap { $0 }.max()
    }
}

// MARK: - Schlüsselbund

private enum GoogleZugang {
    private static let basis: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "de.fitbittimer.google", kSecAttrAccount as String: "refresh"]
    static func lesen() -> String? {
        var frage = basis; frage[kSecReturnData as String] = true
        var ergebnis: CFTypeRef?
        guard SecItemCopyMatching(frage as CFDictionary, &ergebnis) == errSecSuccess, let daten = ergebnis as? Data else { return nil }
        return String(data: daten, encoding: .utf8)
    }
    static func sichern(_ text: String) -> Bool {
        SecItemDelete(basis as CFDictionary)
        var neu = basis
        neu[kSecValueData as String] = Data(text.utf8)
        neu[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(neu as CFDictionary, nil) == errSecSuccess
    }
    static func loeschen() { SecItemDelete(basis as CFDictionary) }
}

// MARK: - Anmeldung und Übernahme

@MainActor
final class GoogleHealth: NSObject, ObservableObject {
    static let shared = GoogleHealth()
    static let quelle = "google"
    static let idSchluessel = "fitbitTimer.googleClientID"
    private static let standSchluessel = "fitbitTimer.googleStand"
    private static let rechte = ["sleep", "health_metrics_and_measurements", "activity_and_fitness"].map { "https://www.googleapis.com/auth/googlehealth.\($0).readonly" }

    @Published private(set) var verbunden = false
    @Published private(set) var laeuft = false
    @Published private(set) var stand = UserDefaults.standard.object(forKey: GoogleHealth.standSchluessel) as? Date
    @Published private(set) var meldung: String?
    @Published private(set) var fehlgeschlagen = false
    private var zugriff: (schluessel: String, bis: Date)?
    private var auftrag: Task<Void, Never>?
    private var fenster: ASWebAuthenticationSession?
    private var versucht = Date.distantPast
    private var trainingspulse: [String: Trainingspuls] = [:]
    private var abo: AnyCancellable?, aboArmband: AnyCancellable?

    private override init() { super.init() }

    /// Beim App-Start: danach bei jedem Öffnen frische Werte holen.
    func starten() {
        guard abo == nil else { return }
        verbunden = GoogleZugang.lesen() != nil
        abo = NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification).sink { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                // Nach einem Neustart des iPhones ist der Schlüsselbund erst nach dem Entsperren lesbar
                if !self.verbunden { self.verbunden = GoogleZugang.lesen() != nil }
                if self.verbunden, Date().timeIntervalSince(self.versucht) > 180 { await self.abrufen() }
            }
        }
        // $activity meldet sich vor dem Setzen, deshalb erst im nächsten Durchlauf lesen
        aboArmband = Services.shared.band.$activity.dropFirst().receive(on: DispatchQueue.main).sink { [weak self] _ in
            Task { @MainActor in self?.armbandSchritte() }
        }
    }

    /// Das Armband ist oft weiter als Google: Die Schritte von heute auch in der Quelle „google“ anheben.
    private func armbandSchritte() {
        let library = Services.shared.library
        guard verbunden, !library.preview, let messung = Services.shared.band.activity, let schritte = messung.steps,
              Calendar.current.isDateInToday(messung.readAt) else { return }
        let heute = Calendar.current.startOfDay(for: Date()), wert = Double(schritte)
        guard library.data.metrics.contains(where: { $0.kind == .steps && $0.sourceID == Self.quelle }),
              !library.data.metrics.contains(where: { $0.kind == .steps && $0.sourceID == Self.quelle && $0.date == heute && $0.value >= wert }) else { return }
        _ = library.change { data in
            data.metrics.removeAll { $0.kind == .steps && $0.sourceID == Self.quelle && $0.date == heute }
            data.metrics.append(DailyMetric(kind: .steps, date: heute, value: wert, sourceID: Self.quelle, sourceName: "Google Health"))
        }
    }

    static func idGueltig(_ id: String) -> Bool { id.range(of: #"^[0-9]+-[0-9a-z]+\.apps\.googleusercontent\.com$"#, options: .regularExpression) != nil }

    func anmelden() async {
        let id = (UserDefaults.standard.string(forKey: Self.idSchluessel) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard Self.idGueltig(id), !laeuft, fenster == nil else { return }
        do {
            let schema = "com.googleusercontent.apps." + id.replacingOccurrences(of: ".apps.googleusercontent.com", with: "")
            let ziel = schema + ":/oauth2redirect"
            let pruefwort = Self.zufall(), kennung = Self.zufall()
            let probe = Self.base64url(Data(SHA256.hash(data: Data(pruefwort.utf8))))
            var adresse = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
            adresse.queryItems = ["client_id": id, "redirect_uri": ziel, "response_type": "code", "scope": Self.rechte.joined(separator: " "),
                                  "code_challenge": probe, "code_challenge_method": "S256", "state": kennung, "prompt": "consent"].map { URLQueryItem(name: $0.key, value: $0.value) }
            let antwort = try await fensterOeffnen(adresse.url!, schema: schema)
            let werte = URLComponents(url: antwort, resolvingAgainstBaseURL: false)?.queryItems ?? []
            func wert(_ name: String) -> String? { werte.first { $0.name == name }?.value }
            guard wert("state") == kennung else { throw GoogleFehler.abgebrochen }
            guard let code = wert("code") else {
                throw wert("error") == "access_denied" ? GoogleFehler.abgebrochen : GoogleFehler.text("Google: " + (wert("error") ?? "?"))
            }
            let neu = try await token(["client_id": id, "code": code, "code_verifier": pruefwort, "grant_type": "authorization_code", "redirect_uri": ziel])
            guard let dauerhaft = neu.refresh_token, GoogleZugang.sichern(dauerhaft) else {
                throw GoogleFehler.text(T("Couldn’t save the sign-in in the keychain.", "Die Anmeldung ließ sich nicht im Schlüsselbund sichern."))
            }
            let erteilt = Set((neu.scope ?? "").split(separator: " ").map(String.init))
            verbunden = true
            melden(nil)
            guard erteilt.isEmpty || Self.rechte.allSatisfy(erteilt.contains) else {
                melden(T("Not all boxes were ticked at Google. Please sign in again and allow everything.", "Bei Google waren nicht alle Häkchen gesetzt. Bitte noch einmal anmelden und alles erlauben."), fehler: true)
                return
            }
            // Neues Konto möglich: alles frisch holen
            standSetzen(nil)
            await abrufen()
        } catch { melden(error.localizedDescription, fehler: true) }
    }

    func abmelden() {
        if let schluessel = GoogleZugang.lesen() {
            // Zugriff auch bei Google beenden, wenn Netz da ist
            var anfrage = URLRequest(url: URL(string: "https://oauth2.googleapis.com/revoke")!)
            anfrage.httpMethod = "POST"
            anfrage.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            anfrage.httpBody = Self.formular(["token": schluessel])
            URLSession.shared.dataTask(with: anfrage).resume()
        }
        GoogleZugang.loeschen()
        zugriff = nil; verbunden = false; standSetzen(nil); melden(nil)
    }

    /// Holt neue Werte. Läuft schon ein Abruf, wird auf ihn gewartet.
    /// Hintergrundaktualisierung: iOS weckt die App ab und zu kurz (wann, entscheidet iOS). Dann nur Google fragen, nicht das
    /// Armband verbinden, sonst kommt Google Health selbst nicht zum Synchronisieren.
    nonisolated static func hintergrundPlanen() {
        Task { @MainActor in
            guard shared.verbunden, !Services.shared.library.preview else { BGTaskScheduler.shared.cancelAllTaskRequests(); return }
            let auftrag = BGAppRefreshTaskRequest(identifier: AlertCenter.refreshTaskID)
            auftrag.earliestBeginDate = Date().addingTimeInterval(30 * 60)
            try? BGTaskScheduler.shared.submit(auftrag)
        }
    }
    func imHintergrund() async -> Bool {
        guard verbunden, let vorher = stand else { return false }
        await abrufen()
        return (stand ?? vorher) > vorher
    }

    func abrufen() async {
        if let auftrag { await auftrag.value; return }
        guard verbunden, !Services.shared.library.preview else { return }
        let neu = Task { await holen() }
        auftrag = neu
        await neu.value
        auftrag = nil
    }

    private func holen() async {
        laeuft = true; versucht = Date()
        defer { laeuft = false }
        let heute = Calendar.current.startOfDay(for: Date())
        let grenze = Calendar.current.date(byAdding: .day, value: -89, to: heute)!
        // Noch nie geholt, oder die importierten Daten wurden gelöscht: alles neu
        if stand != nil, !Services.shared.library.data.metrics.contains(where: { $0.sourceID == Self.quelle }) {
            standSetzen(nil)
            Tagesverlauf.shared.aendern { $0.trainings = nil }
        }
        // Die letzten Tage immer noch einmal, weil Google Nächte nachträglich berichtigt
        let ab = stand.map { max(grenze, Calendar.current.date(byAdding: .day, value: -2, to: Calendar.current.startOfDay(for: $0))!) } ?? grenze
        // Beim ersten Mal die letzte Woche vorziehen, damit sofort etwas zu sehen ist
        if stand == nil, await !holen(ab: Calendar.current.date(byAdding: .day, value: -6, to: heute)!) { return }
        if await holen(ab: ab) { standSetzen(Date()); melden(nil) }
    }

    /// true = alles angekommen und gespeichert. Sonst steht der Grund in `meldung`.
    private func holen(ab: Date) async -> Bool {
        do {
            let abruf = GoogleAbruf(schluessel: try await zugriffsschluessel())
            // Trainings kamen später dazu: beim ersten Mal die ganzen 90 Tage
            let abTraining = Tagesverlauf.shared.daten.trainings == nil ? min(ab, Calendar.current.date(byAdding: .day, value: -89, to: Calendar.current.startOfDay(for: Date()))!) : ab
            async let training = Self.versuch { try await abruf.trainings(ab: abTraining) }
            async let schlaf = Self.versuch { try await abruf.schlaf(ab: ab) }
            async let puls = Self.versuch { try await abruf.puls(ab: ab) }
            async let ruhe = Self.versuch { try await abruf.ruhepuls(ab: ab) }
            async let hrv = Self.versuch { try await abruf.hrv(ab: ab) }
            async let schritte = Self.versuch { try await abruf.schritte(ab: ab) }
            let (s, p, r, h, t, u) = await (schlaf, puls, ruhe, hrv, schritte, training)

            // Vorschau-Modus inzwischen an, oder abgemeldet: nichts übernehmen
            guard verbunden, !Services.shared.library.preview else { return false }
            var fehler: [Error] = []
            func ok<W>(_ e: Result<W, Error>) -> W? { switch e { case .success(let w): return w; case .failure(let f): fehler.append(f); return nil } }
            let gesichert = uebernehmen(ab: ab, schlaf: ok(s), puls: ok(p), ruhepuls: ok(r), hrv: ok(h), schritte: ok(t), trainings: ok(u), abTraining: abTraining)
            if fehler.contains(where: { if case GoogleFehler.abgelaufen = $0 { return true }; return false }) { zugriff = nil }
            if let erster = fehler.first { throw erster }
            guard gesichert else { throw GoogleFehler.text(T("Couldn’t save the values.", "Die Werte ließen sich nicht speichern.")) }
            return true
        } catch { melden(error.localizedDescription, fehler: true); return false }
    }
    nonisolated private static func versuch<W>(_ was: () async throws -> W) async -> Result<W, Error> {
        do { return .success(try await was()) } catch { return .failure(error) }
    }

    /// Ersetzt je Art den abgerufenen Zeitraum der Quelle „google“. nil = Abruf fehlgeschlagen, dann bleibt alles stehen.
    private func uebernehmen(ab: Date, schlaf: GoogleAbruf.Schlaf?, puls: [Int: Int]?, ruhepuls: [Date: Double]?, hrv: [Date: Double]?, schritte: [Date: Double]?,
                             trainings: [GoogleTraining]?, abTraining: Date) -> Bool {
        var neu: [MetricKind: [Date: Double]] = [:]
        neu[.restingPulse] = ruhepuls
        neu[.hrvSDNN] = hrv
        if var schritte {
            // Heute kann das Armband weiter sein als Google
            let heute = Calendar.current.startOfDay(for: Date())
            if let armband = Services.shared.library.data.metrics.last(where: { $0.kind == .steps && $0.sourceID == "air" && $0.date == heute })?.value {
                schritte[heute] = max(armband, schritte[heute] ?? 0)
            }
            neu[.steps] = schritte
        }
        var abSchlaf = ab
        if let schlaf {
            // Aus allen gespeicherten Nächten statt nur den neuen, so gilt eine geänderte Zählweise auch für ältere Tage.
            // Der älteste gespeicherte Tag kann angeschnitten sein, der bleibt deshalb stehen.
            var verlauf = Tagesverlauf.shared.daten
            verlauf.ersetzen(schlaf: schlaf.phasen, kurz: schlaf.kurz, quelle: Self.quelle, ab: ab)
            let phasen = verlauf.schlaf[Self.quelle] ?? []
            if let erster = phasen.first?.ende {
                abSchlaf = min(ab, Calendar.current.date(byAdding: .day, value: 2, to: Calendar.current.startOfDay(for: erster))!)
            }
            let zeiten = phasen.filter { $0.phase != .wach }.map { DateInterval(start: $0.start, end: $0.ende) }
            neu[.sleepHours] = FitnessMath.sleepByMorning(zeiten).mapValues { $0 / 3600 }
            neu[.sleepMidpoint] = FitnessMath.sleepMidpoints(zeiten)
        }
        var abgeglichen: [GoogleTraining]?
        let ok = Services.shared.library.change { data in
            if let trainings {
                abgeglichen = Trainingsabgleich.abgleichen(neu: trainings, bekannt: Tagesverlauf.shared.daten.trainings ?? [], einheiten: &data.workouts, ab: abTraining, gehen: Trainingsabgleich.gehen)
            }
            for (art, tage) in neu {
                let ab = art == .sleepHours || art == .sleepMidpoint ? abSchlaf : ab
                data.metrics.removeAll { $0.kind == art && $0.sourceID == Self.quelle && $0.date >= ab }
                data.metrics += tage.filter { $0.key >= ab }.map { DailyMetric(kind: art, date: $0.key, value: $0.value, sourceID: Self.quelle, sourceName: "Google Health") }
                // Beim ersten Abruf Google als Quelle wählen. Danach gilt, was der Nutzer einstellt.
                if stand == nil, !tage.isEmpty { data.sources[art.rawValue] = Self.quelle }
            }
        }
        let verlauf = Tagesverlauf.shared.aendern { d in
            if let schlaf { d.ersetzen(schlaf: schlaf.phasen, kurz: schlaf.kurz, quelle: Self.quelle, ab: ab) }
            if let puls { d.puls.merge(puls) { _, neu in neu } }
            if ok, let abgeglichen { d.trainings = abgeglichen }
        }
        return ok && verlauf
    }

    /// Genauer Puls eines Trainings, wird erst beim Ansehen geholt. nil = nicht verbunden oder gerade kein Netz.
    func trainingspuls(von: Date, bis: Date) async -> Trainingspuls? {
        guard verbunden else { return nil }
        let schluessel = "\(Int(von.timeIntervalSince1970))-\(Int(bis.timeIntervalSince1970))"
        if let fertig = trainingspulse[schluessel] { return fertig }
        guard let abruf = (try? await zugriffsschluessel()).map(GoogleAbruf.init) else { return nil }
        async let punkte = Self.versuch { try await abruf.genauerPuls(von: von, bis: bis) }
        async let grenzen = Self.versuch { try await abruf.zonengrenzen(Calendar.current.startOfDay(for: von)) }
        let (p, g) = await (punkte, grenzen)
        guard case .success(let werte) = p else { return nil }
        let ergebnis = Trainingspuls(punkte: werte, grenzen: (try? g.get()) ?? nil)
        // Nur fertige Trainings merken, Google bekommt die letzten Minuten oft erst später
        if !werte.isEmpty, Date().timeIntervalSince(bis) > 3600 { trainingspulse[schluessel] = ergebnis }
        return ergebnis
    }

    // MARK: Kleinkram

    private struct Token: Decodable { let access_token: String?; let expires_in: Double?; let refresh_token: String?; let scope: String?; let error: String?; let error_description: String? }

    private func zugriffsschluessel() async throws -> String {
        if let zugriff, zugriff.bis > Date() { return zugriff.schluessel }
        guard let dauerhaft = GoogleZugang.lesen(), let id = UserDefaults.standard.string(forKey: Self.idSchluessel) else { verbunden = false; throw GoogleFehler.abgelaufen }
        do {
            guard let neu = try await token(["client_id": id.trimmingCharacters(in: .whitespacesAndNewlines), "refresh_token": dauerhaft, "grant_type": "refresh_token"]).access_token else { throw GoogleFehler.abgelaufen }
            return neu
        } catch GoogleFehler.abgelaufen {
            GoogleZugang.loeschen(); verbunden = false
            throw GoogleFehler.abgelaufen
        }
    }
    private func token(_ felder: [String: String]) async throws -> Token {
        var anfrage = URLRequest(url: URL(string: "https://oauth2.googleapis.com/token")!)
        anfrage.httpMethod = "POST"
        anfrage.timeoutInterval = 20
        anfrage.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        anfrage.httpBody = Self.formular(felder)
        let (daten, antwort) = try await URLSession.shared.data(for: anfrage)
        let code = (antwort as? HTTPURLResponse)?.statusCode ?? 0
        let t = try? JSONDecoder().decode(Token.self, from: daten)
        if t?.error == "invalid_grant" { throw GoogleFehler.abgelaufen }
        guard code == 200, let t, let schluessel = t.access_token else {
            throw GoogleFehler.text("Google \(code): " + (t?.error_description ?? t?.error ?? T("unknown error", "unbekannter Fehler")))
        }
        zugriff = (schluessel, Date().addingTimeInterval((t.expires_in ?? 3600) - 60))
        return t
    }
    private func fensterOeffnen(_ adresse: URL, schema: String) async throws -> URL {
        defer { fenster = nil }
        return try await withCheckedThrowingContinuation { weiter in
            let f = ASWebAuthenticationSession(url: adresse, callbackURLScheme: schema) { url, fehler in
                if let url { weiter.resume(returning: url) }
                else if (fehler as? ASWebAuthenticationSessionError)?.code == .canceledLogin { weiter.resume(throwing: GoogleFehler.abgebrochen) }
                else { weiter.resume(throwing: fehler ?? GoogleFehler.abgebrochen) }
            }
            f.presentationContextProvider = self
            fenster = f
            f.start()  // klappt das Öffnen nicht, meldet sich der Block oben mit einem Fehler
        }
    }
    private func standSetzen(_ neu: Date?) { stand = neu; UserDefaults.standard.set(neu, forKey: Self.standSchluessel) }
    private func melden(_ text: String?, fehler: Bool = false) { meldung = text; fehlgeschlagen = fehler }

    private static func zufall() -> String {
        var generator = SystemRandomNumberGenerator()
        return base64url(Data((0..<32).map { _ in UInt8.random(in: 0...255, using: &generator) }))
    }
    private static func base64url(_ daten: Data) -> String {
        daten.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
    private static func formular(_ felder: [String: String]) -> Data {
        let erlaubt = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return Data(felder.map { $0.key + "=" + ($0.value.addingPercentEncoding(withAllowedCharacters: erlaubt) ?? "") }.joined(separator: "&").utf8)
    }
}

extension GoogleHealth: ASWebAuthenticationPresentationContextProviding {
    nonisolated func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        MainActor.assumeIsolated {
            let szenen = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            return szenen.flatMap(\.windows).first(where: \.isKeyWindow) ?? ASPresentationAnchor()
        }
    }
}

// MARK: - Seite unter Armband → Google Health

/// Zeile in der Liste „Verbindungen“.
struct GoogleHealthZeile: View {
    @ObservedObject private var google = GoogleHealth.shared
    var body: some View {
        NavigationLink { GoogleHealthSeite() } label: {
            LabeledContent {
                Text(google.fehlgeschlagen ? T("Check", "Prüfen") : !google.verbunden ? T("Off", "Aus") : google.stand.map { Format.relative($0) } ?? T("On", "An"))
                    .foregroundStyle(google.fehlgeschlagen ? Tone.signal : Tone.ink2)
            } label: { Label("Google Health", systemImage: "g.circle") }
        }
    }
}

struct GoogleHealthSeite: View {
    @EnvironmentObject private var library: AppStore
    @ObservedObject private var google = GoogleHealth.shared
    @AppStorage(GoogleHealth.idSchluessel) private var id = ""
    @AppStorage(Trainingsabgleich.gehenSchluessel) private var gehen = false
    private var gueltig: Bool { GoogleHealth.idGueltig(id.trimmingCharacters(in: .whitespacesAndNewlines)) }

    var body: some View {
        Form {
            Section {
                if google.verbunden {
                    LabeledContent(T("Last update", "Letzter Abruf"), value: google.stand.map { Format.relative($0) } ?? "—")
                    Button { Task { await google.abrufen() } } label: {
                        HStack { Text(google.laeuft ? T("Fetching…", "Hole Werte …") : T("Fetch now", "Jetzt abrufen")); Spacer(); if google.laeuft { ProgressView() } }
                    }
                    .disabled(google.laeuft || library.preview)
                    Button(T("Sign out", "Abmelden"), role: .destructive) { google.abmelden() }.disabled(google.laeuft)
                } else {
                    TextField("123…apps.googleusercontent.com", text: $id, axis: .vertical)
                        .font(.footnote.monospaced()).autocorrectionDisabled().textInputAutocapitalization(.never).keyboardType(.asciiCapable)
                    PasteButton(payloadType: String.self) { texte in
                        if let t = texte.first { Task { @MainActor in id = t.trimmingCharacters(in: .whitespacesAndNewlines) } }
                    }
                    Button(T("Sign in with Google", "Mit Google anmelden")) { Task { await google.anmelden() } }.disabled(!gueltig || library.preview)
                }
                if let meldung = google.meldung { Text(meldung).font(.footnote).foregroundStyle(google.fehlgeschlagen ? Tone.signal : Tone.ink2) }
            } header: { Text(google.verbunden ? T("Connected", "Verbunden") : "Client-ID") } footer: {
                Text(google.verbunden
                     ? T("Fetched whenever you open the app. New values reach Google only after the Google Health app has synced your band.",
                         "Wird bei jedem Öffnen der App geholt. Neue Werte vom Armband hat Google erst, wenn die Google-Health-App abgeglichen hat.")
                     : !id.isEmpty && !gueltig ? T("That is not a client ID. It ends with “.apps.googleusercontent.com”.", "Das ist keine Client-ID. Sie endet mit „.apps.googleusercontent.com“.")
                     : T("Needed once. The steps are below.", "Einmalig nötig, die Schritte stehen unten."))
            }
            if google.verbunden {
                Section {
                    Toggle(T("Include walks", "Auch Gehen übernehmen"), isOn: $gehen).disabled(library.preview)
                        .onChange(of: gehen) { _, _ in Trainingsabgleich.neuEinsortieren() }
                } header: { Text("Training") } footer: {
                    Text(T("Workouts Google detects, or that you add there, appear in the heart rate chart and under Training → Sessions.",
                           "Trainings, die Google erkennt oder die du dort einträgst, stehen in der Pulskurve und unter Training → Einheiten."))
                }
            }
            if !google.verbunden { anleitung }
        }
        .surfaceRows()
        .navigationTitle("Google Health").navigationBarTitleDisplayMode(.inline)
    }

    private var anleitung: some View {
        Section {
            schritt(1, T("Create a project (any name).", "Projekt anlegen (Name egal)."), "projectcreate")
            schritt(2, T("Turn on the Google Health API.", "Google Health API aktivieren."), "apis/library/health.googleapis.com")
            schritt(3, T("Set up the consent screen: any app name, audience “External”.", "Zustimmungsbildschirm einrichten: App-Name egal, Zielgruppe „Extern“."), "auth/overview")
            schritt(4, T("Audience → “Publish app”. Otherwise the sign-in expires after 7 days.", "Zielgruppe → „App veröffentlichen“. Sonst läuft die Anmeldung nach 7 Tagen ab."), "auth/audience")
            schritt(5, T("Create a client: type “iOS”, bundle ID de.fitbittimer.app. Copy the client ID and paste it above.",
                         "Client erstellen: Typ „iOS“, Bundle-ID de.fitbittimer.app. Die Client-ID kopieren und oben einfügen."), "auth/clients")
        } header: { Text(T("Set up once", "Einmal einrichten")) } footer: {
            Text(T("Use the Google account of your Google Health app. When signing in, Google warns that the app isn’t verified: that is your own project. Tap “Advanced”, then continue, and tick every box.",
                   "Nimm das Google-Konto aus deiner Google-Health-App. Beim Anmelden warnt Google vor einer nicht überprüften App, das ist dein eigenes Projekt: „Erweitert“ antippen, weiter, dann alle Häkchen setzen."))
        }
    }
    private func schritt(_ nummer: Int, _ text: String, _ pfad: String) -> some View {
        Link(destination: URL(string: "https://console.cloud.google.com/" + pfad)!) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("\(nummer)").font(.footnote.weight(.bold)).foregroundStyle(Tone.moss)
                Text(text).font(.subheadline).foregroundStyle(Tone.ink).multilineTextAlignment(.leading)
                Spacer(minLength: 4)
                Image(systemName: "arrow.up.right").font(.caption).foregroundStyle(Tone.ink3)
            }
        }
    }
}
// Ende Version 5
