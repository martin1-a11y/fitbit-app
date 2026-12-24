// Version 3 · Health-Daten per Kurzbefehl: Zusatz zu Pebble (github.com/medpar/pebble, Stand ac1b90f)
//
// Warum: AltStore signiert die App mit einer kostenlosen Apple-ID und lässt dabei
// die HealthKit-Berechtigung weg („Missing com.apple.developer.healthkit
// entitlement“, getestet am 26.11.2026). Die App darf Apple Health also nicht
// selbst lesen. Die Kurzbefehle-App darf es – ein Kurzbefehl sucht die Werte
// und reicht sie als Text an die Aktion „Health-Daten übernehmen“ weiter.
//
// Text je Wert, eine Zeile je Messung, Teile mit „;“ getrennt:
//   Ruhepuls, HRV, Schritte:  Datum;Wert;Quelle
//   Schlaf:                   Beginn;Ende;Art;Quelle
//   Puls:                     erst alle Daten, dann alle Werte (je Zeile eins, dazwischen „---“). So braucht der
//                             Kurzbefehl keine Schleife über tausende Messungen. „Datum;Wert“ geht auch.
// Datum am liebsten ISO 8601 (im Kurzbefehl einstellbar), deutsche Formate gehen auch.
// Gespeichert wird wie beim echten Import: je Tag und Quelle ein Wert, Quellen
// getrennt (Auswahl unter Band → Apple Health). Ältere Tage bleiben erhalten,
// nur die gelieferten Tage werden ersetzt. Schlafphasen und Puls kommen zusätzlich in Tagesverlauf.swift.

import AppIntents
import Foundation

@MainActor
enum KurzbefehlHealth {
    struct Zeile {
        let start: Date
        let ende: Date?
        let wert: Double?
        let art: String
        let quelle: String
    }

    private static let iso = ISO8601DateFormatter()
    private static let deutsch: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "de_DE"); f.timeZone = .current; return f
    }()
    private static let muster = ["dd.MM.yyyy, HH:mm:ss", "dd.MM.yyyy, HH:mm", "dd.MM.yy, HH:mm:ss", "dd.MM.yy, HH:mm",
                                 "d. MMMM yyyy 'um' HH:mm:ss", "d. MMMM yyyy 'um' HH:mm", "d. MMM yyyy 'um' HH:mm",
                                 "d. MMMM yyyy, HH:mm", "yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd HH:mm", "dd.MM.yyyy"]
    private static let erkenner = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue)

    static func datum(_ roh: String) -> Date? {
        let t = roh.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return nil }
        for o: ISO8601DateFormatter.Options in [[.withInternetDateTime], [.withInternetDateTime, .withFractionalSeconds], [.withFullDate]] {
            iso.formatOptions = o
            if let d = iso.date(from: t) { return d }
        }
        for m in muster {
            deutsch.dateFormat = m
            if let d = deutsch.date(from: t) { return d }
        }
        return erkenner?.firstMatch(in: t, range: NSRange(t.startIndex..., in: t))?.date
    }

    /// Zahl aus dem Kurzbefehl („58“, „45,3“, „12.345“). `ganz` = Schritte: „12.345“ sind zwölftausend.
    static func zahl(_ roh: String, ganz: Bool) -> Double? {
        var t = String(roh.filter { "0123456789,.-".contains($0) })
        if ganz {
            // Tausender nur bei „12.345“; nach Tag gruppierte Summen können Nachkommastellen haben („8432,4567“).
            if t.range(of: #"^\d{1,3}([.,]\d{3})+$"#, options: .regularExpression) != nil {
                t = t.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: "")
            } else if let i = t.lastIndex(where: { $0 == "." || $0 == "," }) {
                t = t[..<i].filter { $0 != "." && $0 != "," } + "." + t[t.index(after: i)...]
            }
        }
        else if t.contains(",") && t.contains(".") { t = t.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".") }
        else { t = t.replacingOccurrences(of: ",", with: ".") }
        return Double(t)
    }

    /// Zerlegt den Text. Gibt gelesene Zeilen und die erste unlesbare zurück.
    static func zeilen(_ roh: String?, schlaf: Bool, ganz: Bool = false) -> (ok: [Zeile], fehler: Int, beispiel: String?) {
        var ok: [Zeile] = []; var fehler = 0; var beispiel: String?
        for zeile in (roh ?? "").components(separatedBy: .newlines) {
            let z = zeile.trimmingCharacters(in: .whitespaces)
            if z.isEmpty { continue }
            let teile = z.components(separatedBy: z.contains(";") ? ";" : "\t").map { $0.trimmingCharacters(in: .whitespaces) }
            var gelesen: Zeile?
            if schlaf, teile.count >= 2, let a = datum(teile[0]), let b = datum(teile[1]) {
                gelesen = Zeile(start: a, ende: b, wert: nil, art: teile.count > 2 ? teile[2] : "",
                                quelle: teile.count > 3 ? teile[3...].joined(separator: ";") : "")
            } else if !schlaf, teile.count >= 2, let a = datum(teile[0]), let w = zahl(teile[1], ganz: ganz) {
                gelesen = Zeile(start: a, ende: nil, wert: w, art: "",
                                quelle: teile.count > 2 ? teile[2...].joined(separator: ";") : "")
            }
            if let gelesen { ok.append(gelesen) } else { fehler += 1; if beispiel == nil { beispiel = String(z.prefix(60)) } }
        }
        return (ok, fehler, beispiel)
    }

    static func quellenID(_ q: String) -> String { "kurzbefehl:" + (q.isEmpty ? "apple-health" : q.lowercased()) }
    static func quellenName(_ q: String) -> String { (q.isEmpty ? "Apple Health" : q) + " (Kurzbefehl)" }

    /// Mittelwert je Tag und Quelle (Ruhepuls, HRV) – wie der echte Import.
    static func mittel(_ z: [Zeile], art: MetricKind, bereich: ClosedRange<Double>) -> [DailyMetric] {
        let cal = Calendar.current
        let gruppen = Dictionary(grouping: z.filter { r in r.wert.map { bereich.contains($0) } ?? false }) { "\($0.quelle)|\(cal.startOfDay(for: $0.start).timeIntervalSince1970)" }
        return gruppen.values.compactMap { g in
            guard let erste = g.first, let m = FitnessMath.mean(g.compactMap(\.wert)) else { return nil }
            return DailyMetric(kind: art, date: cal.startOfDay(for: erste.start), value: m,
                               sourceID: quellenID(erste.quelle), sourceName: quellenName(erste.quelle))
        }
    }

    /// Summe je Tag und Quelle (Schritte). Heute (läuft noch) und der älteste
    /// Tag (vom Suchzeitraum evtl. angeschnitten) fallen weg.
    static func summe(_ z: [Zeile]) -> [DailyMetric] {
        let cal = Calendar.current; let heute = cal.startOfDay(for: Date())
        return Dictionary(grouping: z, by: \.quelle).flatMap { quelle, reihe -> [DailyMetric] in
            var tage: [Date: Double] = [:]
            for r in reihe { if let w = r.wert, w >= 0 { tage[cal.startOfDay(for: r.start), default: 0] += w } }
            tage[heute] = nil
            if tage.count > 1, let alt = tage.keys.min() { tage[alt] = nil }
            return tage.filter { $0.value > 0 && $0.value < 200_000 }.map {
                DailyMetric(kind: .steps, date: $0.key, value: $0.value, sourceID: quellenID(quelle), sourceName: quellenName(quelle))
            }
        }
    }

    /// Schlafdauer und Schlafmitte je Morgen und Quelle. „Wach“ und „Im Bett“ zählen nicht.
    static func schlaf(_ z: [Zeile]) -> [DailyMetric] {
        let nicht = ["wach", "awake", "bett", "bed"]
        let gut = z.filter { r in
            guard let e = r.ende, e > r.start, e.timeIntervalSince(r.start) < 24 * 3600 else { return false }
            let a = r.art.lowercased(); return !nicht.contains { a.contains($0) }
        }
        return Dictionary(grouping: gut, by: \.quelle).flatMap { quelle, reihe -> [DailyMetric] in
            let iv = reihe.map { DateInterval(start: $0.start, end: $0.ende!) }
            var dauer = FitnessMath.sleepByMorning(iv)
            var mitte = FitnessMath.sleepMidpoints(iv)
            if dauer.count > 1, let alt = dauer.keys.min() { dauer[alt] = nil; mitte[alt] = nil }
            let id = quellenID(quelle), name = quellenName(quelle)
            return dauer.filter { $0.value > 0 }.map { DailyMetric(kind: .sleepHours, date: $0.key, value: $0.value / 3600, sourceID: id, sourceName: name) }
                + mitte.map { DailyMetric(kind: .sleepMidpoint, date: $0.key, value: $0.value, sourceID: id, sourceName: name) }
        }
    }

    /// Schlafphasen je Quelle für die Tagesansicht.
    static func phasen(_ z: [Zeile]) -> [String: [Schlafabschnitt]] {
        Dictionary(grouping: z, by: { quellenID($0.quelle) }).compactMapValues { reihe in
            let liste = reihe.compactMap { r -> Schlafabschnitt? in
                guard let e = r.ende, e > r.start, e.timeIntervalSince(r.start) < 24 * 3600, let p = Schlafphase(art: r.art) else { return nil }
                return Schlafabschnitt(start: r.start, ende: e, phase: p)
            }
            return liste.isEmpty ? nil : liste
        }
    }

    /// Pulsmessungen, siehe Format oben. `fehler` ist ein fertiger Satz.
    static func pulswerte(_ roh: String?) -> (ok: [(zeit: Date, bpm: Double)], fehler: String?) {
        let text = (roh ?? "").components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        var paare: [(String, String)] = []
        if text.contains(where: { $0.contains(";") }) {
            paare = text.map { $0.components(separatedBy: ";") }.filter { $0.count >= 2 }.map { ($0[0], $0[1]) }
        } else {
            let zeilen = text.filter { $0.contains { $0 != "-" } }
            guard zeilen.count % 2 == 0 else { return ([], "Puls nicht lesbar: ungleich viele Daten und Werte.") }
            let halb = zeilen.count / 2
            paare = Array(zip(zeilen[..<halb], zeilen[halb...]))
        }
        var beispiel = ""
        let ok = paare.compactMap { p -> (zeit: Date, bpm: Double)? in
            // Einheiten wie „Schl./min“ bringen einen Punkt mit, darum nur bis zum ersten Leerzeichen
            guard let d = datum(p.0), let w = zahl(p.1.components(separatedBy: .whitespaces)[0], ganz: false), (25...240).contains(w) else {
                beispiel = "\(p.0) / \(p.1)"; return nil
            }
            return (d, w)
        }
        let schlecht = paare.count - ok.count
        return (ok, schlecht > 0 ? "\(schlecht) Pulswerte nicht lesbar, z. B. „\(beispiel)“." : nil)
    }

    static func uebernehmen(ruhepuls: String?, hrv: String?, schlaf schlafText: String?, schritte: String?, puls: String?) -> String {
        let library = Services.shared.library
        if library.preview { return "Pebble läuft im Vorschau-Modus, es wurde nichts übernommen." }
        let p = zeilen(ruhepuls, schlaf: false), h = zeilen(hrv, schlaf: false)
        let s = zeilen(schlafText, schlaf: true), st = zeilen(schritte, schlaf: false, ganz: true)
        let neu = mittel(p.ok, art: .restingPulse, bereich: 25...150) + mittel(h.ok, art: .hrvSDNN, bereich: 1...400)
            + schlaf(s.ok) + summe(st.ok)
        let fehler = p.fehler + h.fehler + s.fehler + st.fehler
        let beispiel = p.beispiel ?? h.beispiel ?? s.beispiel ?? st.beispiel
        let verlaufPhasen = phasen(s.ok), pw = pulswerte(puls)
        guard !neu.isEmpty || !verlaufPhasen.isEmpty || !pw.ok.isEmpty else {
            if let f = pw.fehler { return "Nichts übernommen: \(f)" }
            if fehler > 0 { return "Nichts übernommen: \(fehler) Zeilen nicht lesbar, z. B. „\(beispiel ?? "")“." }
            return "Nichts übernommen: Der Kurzbefehl hat keine Werte geschickt."
        }
        func schluessel(_ m: DailyMetric) -> String { "\(m.kind.rawValue)|\(m.sourceID)|\(m.date.timeIntervalSince1970)" }
        let ersetzt = Set(neu.map(schluessel))
        let ok = library.change { data in
            data.metrics.removeAll { ersetzt.contains(schluessel($0)) }
            data.metrics += neu
            data.healthReadAt = Date()
        }
        guard ok else { return "Konnte nicht speichern." }
        if !verlaufPhasen.isEmpty || !pw.ok.isEmpty {
            let gesichert = Tagesverlauf.shared.aendern { d in
                for (quelle, liste) in verlaufPhasen { d.uebernehmen(schlaf: liste, quelle: quelle) }
                d.uebernehmen(puls: pw.ok)
            }
            guard gesichert else { return "Schlafphasen und Puls konnten nicht gespeichert werden." }
        }
        func tage(_ art: MetricKind) -> Int { Set(neu.filter { $0.kind == art }.map(\.date)).count }
        var teile: [String] = []
        if tage(.restingPulse) > 0 { teile.append("Ruhepuls \(tage(.restingPulse)) Tage") }
        if tage(.hrvSDNN) > 0 { teile.append("HRV \(tage(.hrvSDNN)) Tage") }
        if tage(.sleepHours) > 0 { teile.append("Schlaf \(tage(.sleepHours)) Nächte") }
        if tage(.steps) > 0 { teile.append("Schritte \(tage(.steps)) Tage") }
        if !pw.ok.isEmpty { teile.append("Puls \(pw.ok.count) Messungen") }
        if teile.isEmpty { teile.append("Schlafphasen") }
        var satz = "Übernommen: " + teile.joined(separator: ", ") + "."
        if fehler > 0 { satz += " \(fehler) Zeilen nicht lesbar, z. B. „\(beispiel ?? "")“." }
        if let f = pw.fehler { satz += " " + f }
        return satz
    }
}

struct HealthDatenUebernehmenIntent: AppIntent {
    static var title: LocalizedStringResource = "Health-Daten übernehmen"
    static var description = IntentDescription("Übernimmt Ruhepuls, HRV, Schlaf, Schritte und Puls, die der Kurzbefehl aus Apple Health gelesen hat. Je Zeile „Datum;Wert;Quelle“, beim Schlaf „Beginn;Ende;Art;Quelle“, beim Puls erst alle Daten, dann alle Werte.")
    static var openAppWhenRun = false

    @Parameter(title: "Ruhepuls") var ruhepuls: String?
    @Parameter(title: "HRV") var hrv: String?
    @Parameter(title: "Schlaf") var schlaf: String?
    @Parameter(title: "Schritte") var schritte: String?
    @Parameter(title: "Puls") var puls: String?

    static var parameterSummary: some ParameterSummary {
        Summary("Health-Daten übernehmen") { \.$ruhepuls; \.$hrv; \.$schlaf; \.$schritte; \.$puls }
    }

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        let satz = KurzbefehlHealth.uebernehmen(ruhepuls: ruhepuls, hrv: hrv, schlaf: schlaf, schritte: schritte, puls: puls)
        return .result(dialog: IntentDialog(stringLiteral: satz))
    }
}
// Ende Version 3
