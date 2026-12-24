// Version 7 · Zusatz zu Pebble: einbauen.sh ersetzt damit in App/UI/TrendsScreen.swift die Blöcke MetricTrendView,
// DeltaChip, MetricChart und WeeklyLoadCard sowie das Diagramm unter „Training“. Wird NICHT als eigene Datei mitgebaut.
// - Zeitraum Woche / 4 Wochen / 12 Wochen, immer ganze Wochen ab Montag. Blättern mit den Pfeilen oder durch Wischen
// - Finger kurz auf dem Diagramm halten: oben steht der Wert des Tages, dann durch die Tage ziehen. Antippen hält ihn fest.
// - Bei einer Woche steht darunter jeder Tag einzeln
// - Schlaf hat zusätzlich „Tag“ mit den Schlafphasen (SchlafTagAnsicht aus Tagesverlauf.swift)

private extension Calendar {
    func plus(_ tage: Int, _ datum: Date) -> Date { date(byAdding: .day, value: tage, to: datum)! }
}

private func tagText(_ datum: Date, _ stil: Date.FormatStyle) -> String { datum.formatted(stil.locale(Sprache.locale)) }

/// Ganze Kalenderwochen von Montag bis Sonntag, die letzte ist die laufende (oder `zurueck` Zeiträume früher).
private struct Zeitraum {
    let tage: Int
    let start: Date
    let ende: Date  // erster Tag danach
    init(wochen: Int, zurueck: Int) {
        let kalender = Calendar.current
        tage = wochen * 7
        let heute = kalender.startOfDay(for: Date())
        let seitMontag = (kalender.component(.weekday, from: heute) + 5) % 7
        ende = kalender.plus(7 - seitMontag - zurueck * tage, heute)
        start = kalender.plus(-tage, ende)
    }
    var alleTage: [Date] { (0..<tage).map { Calendar.current.plus($0, start) } }
    /// In der laufenden Woche heute, sonst der Sonntag.
    var letzter: Date { min(Calendar.current.plus(-1, ende), Calendar.current.startOfDay(for: Date())) }
    /// So viele Zeiträume kann man zurückblättern, bis `erster` zu sehen ist.
    static func aeltester(wochen: Int, erster: Date?) -> Int {
        guard let erster else { return 0 }
        let jetzt = Zeitraum(wochen: wochen, zurueck: 0)
        let tage = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: erster), to: jetzt.ende).day ?? 0
        return max(0, (tage - 1) / jetzt.tage)
    }
    func enthaelt(_ datum: Date) -> Bool { datum >= start && datum < ende }
    var name: String {
        if letzter == start { return tagText(start, .dateTime.day().month(.abbreviated)) }
        return tagText(start, .dateTime.day().month(.abbreviated)) + " – " + tagText(letzter, .dateTime.day().month(.abbreviated))
    }
}

/// Mitte des Tages: Balken und Punkte sitzen damit mittig über ihrem Datum.
private func mittag(_ tag: Date) -> Date { tag.addingTimeInterval(12 * 3600) }

private extension MetricKind {
    var alsBalken: Bool { self == .steps || self == .sleepHours }
    /// Zahl und Einheit getrennt, Schlaf in Stunden und Minuten.
    func anzeige(_ wert: Double) -> (zahl: String, einheit: String) {
        switch self {
        case .sleepHours: return (dauer(wert), "")
        case .sleepMidpoint: return (Format.clock(hours: wert), T("", "Uhr"))
        default: return (Int(wert.rounded()).formatted(.number.locale(Sprache.locale)), unit)
        }
    }
    func text(_ wert: Double) -> String {
        let a = anzeige(wert)
        return a.einheit.isEmpty ? a.zahl : a.zahl + " " + a.einheit
    }
    func unterschied(_ wert: Double) -> String {
        let zeichen = wert < 0 ? "−" : "+"
        switch self {
        case .sleepHours, .sleepMidpoint: return zeichen + dauer(abs(wert))
        default: return zeichen + Int(abs(wert).rounded()).formatted(.number.locale(Sprache.locale))
        }
    }
    private func dauer(_ stunden: Double) -> String {
        let minuten = Int((stunden * 60).rounded())
        return minuten < 60 ? "\(minuten) min" : "\(minuten / 60) h \(minuten % 60) min"
    }
}

private struct MetricTrendView: View {
    @EnvironmentObject private var library: AppStore
    let kind: MetricKind
    @Binding var weeks: Int
    /// Sichtbare Seite im Diagramm: 0 = laufender Zeitraum, 1 = einer früher …
    @State private var seite: Int? = 0
    @State private var gewaehlt: Date?
    @AppStorage("fitbitTimer.schlafTag") private var schlafTag = true

    var body: some View {
        if kind == .sleepHours, schlafTag {
            SchlafTagAnsicht { zeitraumWahl }
            SourceCard(kind: kind)
        } else {
            wochenansicht
        }
    }

    /// 0 = Tag, gibt es nur beim Schlaf. `weeks` bleibt dabei stehen, denn es gilt für alle Trends.
    private var zeitraumWahl: some View {
        let wahl = Binding(get: { kind == .sleepHours && schlafTag ? 0 : weeks }, set: { neu in
            if kind == .sleepHours { schlafTag = neu == 0 }
            if neu > 0 { weeks = neu }
        })
        return Picker(T("Range", "Zeitraum"), selection: wahl) {
            if kind == .sleepHours { Text(T("Day", "Tag")).tag(0) }
            Text(T("Week", "Woche")).tag(1); Text(T("4 weeks", "4 Wochen")).tag(4); Text(T("12 weeks", "12 Wochen")).tag(12)
        }
        .pickerStyle(.segmented)
    }

    @ViewBuilder private var wochenansicht: some View {
        let punkte = library.points(kind)
        let aeltester = Zeitraum.aeltester(wochen: weeks, erster: punkte.map(\.date).min())
        let zurueck = min(max(seite ?? 0, 0), aeltester)
        let zeitraum = Zeitraum(wochen: weeks, zurueck: zurueck)
        let sichtbar = punkte.filter { zeitraum.enthaelt($0.date) }
        let signal = kind == .sleepMidpoint ? nil : FitnessMath.signal(kind, punkte)
        Card {
            Eyebrow(kind.title)
            kopf(sichtbar)
            if punkte.isEmpty {
                Text(leer).font(.subheadline).foregroundStyle(Tone.ink2).frame(maxWidth: .infinity, minHeight: 160)
            } else {
                blaettern(zeitraum, zurueck: zurueck, aeltester: aeltester)
                seiten(punkte, aeltester: aeltester, signal: signal)
            }
            zeitraumWahl.padding(.top, 14)
            if !sichtbar.isEmpty { eckwerte(sichtbar, punkte, zurueck: zurueck) }
        }
        .onChange(of: weeks) { _, _ in seite = 0; gewaehlt = nil }
        .onChange(of: seite) { _, _ in gewaehlt = nil }
        if weeks == 1, !sichtbar.isEmpty { tagesliste(zeitraum, sichtbar) }
        if kind == .sleepMidpoint { rhythmus(punkte) }
        if let signal { ueblich(signal) }
        SourceCard(kind: kind)
    }

    /// Der heutige Tag läuft bei Schritten noch und würde den Schnitt drücken.
    private func fertige(_ punkte: [DailyMetric]) -> [DailyMetric] {
        guard kind == .steps else { return punkte }
        let ohneHeute = punkte.filter { !Calendar.current.isDateInToday($0.date) }
        return ohneHeute.isEmpty ? punkte : ohneHeute
    }

    // Oben: Durchschnitt des Zeitraums oder der gewählte Tag. Gleich hoch, damit beim Ziehen nichts springt.
    @ViewBuilder private func kopf(_ sichtbar: [DailyMetric]) -> some View {
        let zaehlt = fertige(sichtbar)
        let wert = gewaehlt.map { tag in sichtbar.first { Calendar.current.isDate($0.date, inSameDayAs: tag) }?.value }
            ?? FitnessMath.mean(zaehlt.map(\.value))
        let anzeige = wert.map(kind.anzeige)
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(anzeige?.zahl ?? "—").font(.figure(48)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                Text(anzeige?.einheit ?? "").font(.subheadline).foregroundStyle(Tone.ink2)
            }
            if let gewaehlt {
                let laeuft = kind == .steps && Calendar.current.isDateInToday(gewaehlt)
                Text(tagText(gewaehlt, .dateTime.weekday(.wide).day().month(.wide)) + (laeuft ? T(" · so far", " · bis jetzt") : ""))
                    .font(.footnote.weight(.semibold)).foregroundStyle(Tone.moss)
            } else {
                Text(schnittText(zaehlt.count, ohneHeute: zaehlt.count < sichtbar.count)).font(.footnote).foregroundStyle(Tone.ink2)
            }
        }
        .padding(.top, 6)
        .accessibilityElement(children: .combine)
    }
    private func schnittText(_ tage: Int, ohneHeute: Bool) -> String {
        if tage == 0 { return T("No data in this period", "Keine Daten in diesem Zeitraum") }
        return T("Average of \(tage) day\(tage == 1 ? "" : "s")", "Durchschnitt aus \(tage) \(tage == 1 ? "Tag" : "Tagen")")
            + (ohneHeute ? T(", without today", ", ohne heute") : "")
    }

    /// Eine Seite je Zeitraum, die älteste links. Echtes iOS-Blättern: folgt dem Finger und rastet ein.
    private func seiten(_ punkte: [DailyMetric], aeltester: Int, signal: BodySignal?) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 0) {
                ForEach(Array((0...aeltester).reversed()), id: \.self) { nummer in
                    let zeitraum = Zeitraum(wochen: weeks, zurueck: nummer)
                    TagesDiagramm(kind: kind, punkte: punkte.filter { zeitraum.enthaelt($0.date) }, alle: punkte, zeitraum: zeitraum, signal: signal,
                                  ziel: kind == .steps ? Double(library.data.goal) : nil, gewaehlt: $gewaehlt)
                        .padding(.top, 10)
                        .containerRelativeFrame(.horizontal)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $seite)
        .defaultScrollAnchor(.trailing)
        .frame(height: 230)
        .id(weeks)
    }

    private func blaettern(_ zeitraum: Zeitraum, zurueck: Int, aeltester: Int) -> some View {
        HStack {
            pfeil("chevron.left", T("Earlier", "Früher"), aktiv: zurueck < aeltester) { withAnimation(.snappy) { seite = zurueck + 1 } }
            Spacer()
            Text(zeitraum.name).font(.footnote.weight(.medium)).monospacedDigit().foregroundStyle(Tone.ink)
            Spacer()
            pfeil("chevron.right", T("Later", "Später"), aktiv: zurueck > 0) { withAnimation(.snappy) { seite = zurueck - 1 } }
        }
        .padding(.top, 14)
    }
    private func pfeil(_ symbol: String, _ name: String, aktiv: Bool, _ aktion: @escaping () -> Void) -> some View {
        Button(action: aktion) {
            Image(systemName: symbol).font(.footnote.weight(.semibold)).foregroundStyle(aktiv ? Tone.moss : Tone.ink3.opacity(0.5))
                .frame(width: 36, height: 32).background(Tone.sunken, in: Capsule())
        }
        .buttonStyle(PressStyle()).disabled(!aktiv).accessibilityLabel(name)
    }

    // Höchster / niedrigster Tag und Vergleich mit dem Zeitraum davor
    @ViewBuilder private func eckwerte(_ sichtbar: [DailyMetric], _ punkte: [DailyMetric], zurueck: Int) -> some View {
        let zaehlt = fertige(sichtbar), davor = Zeitraum(wochen: weeks, zurueck: zurueck + 1)
        let frueher = punkte.filter { davor.enthaelt($0.date) }
        let mitte = kind == .sleepMidpoint
        HStack(alignment: .top, spacing: 8) {
            if let tief = zaehlt.min(by: { $0.value < $1.value }), let hoch = zaehlt.max(by: { $0.value < $1.value }) {
                eckwert(mitte ? T("Latest", "Spätester") : T("Highest", "Höchster"), kind.anzeige(hoch.value).zahl, tagText(hoch.date, .dateTime.weekday(.abbreviated).day().month(.abbreviated)))
                eckwert(mitte ? T("Earliest", "Frühester") : T("Lowest", "Niedrigster"), kind.anzeige(tief.value).zahl, tagText(tief.date, .dateTime.weekday(.abbreviated).day().month(.abbreviated)))
            }
            // Nur vergleichen, wenn beide Zeiträume mindestens zur Hälfte gefüllt sind
            if min(zaehlt.count, frueher.count) * 2 >= davor.tage, let neu = FitnessMath.mean(zaehlt.map(\.value)), let alt = FitnessMath.mean(frueher.map(\.value)) {
                // Unter 2 % ist es keine echte Veränderung, dann neutral
                let gut = abs(neu - alt) < 0.02 * abs(alt) ? nil : kind.higherIsBetter.map { $0 == (neu >= alt) }
                eckwert(T("Change", "Veränderung"), kind.unterschied(neu - alt), weeks == 1 ? T("vs week before", "zur Woche davor") : T("vs \(weeks) weeks before", "zu den \(weeks) Wochen davor"),
                        farbe: gut == false ? Tone.signal : gut == true ? Tone.moss : Tone.ink)
            }
        }
        .padding(.top, 16)
    }
    private func eckwert(_ name: String, _ wert: String, _ dazu: String, farbe: Color = Tone.ink) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name).font(.caption).foregroundStyle(Tone.ink2)
            Text(wert).font(.figure(20)).monospacedDigit().foregroundStyle(farbe).lineLimit(1).minimumScaleFactor(0.7)
            Text(dazu).font(.caption2).foregroundStyle(Tone.ink2).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    // Jeder Tag der Woche einzeln, der neueste oben
    private func tagesliste(_ zeitraum: Zeitraum, _ sichtbar: [DailyMetric]) -> some View {
        let hoechster = max(sichtbar.map(\.value).max() ?? 1, 1)
        return Card {
            Eyebrow(T("Day by day", "Tag für Tag"))
            VStack(spacing: 0) {
                ForEach(Array(zeitraum.alleTage.filter { $0 <= zeitraum.letzter }.reversed()), id: \.self) { tag in
                    let wert = sichtbar.first { Calendar.current.isDate($0.date, inSameDayAs: tag) }?.value
                    let heute = Calendar.current.isDateInToday(tag)
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(heute ? T("Today", "Heute") : tagText(tag, .dateTime.weekday(.wide))).font(.subheadline.weight(.medium)).foregroundStyle(Tone.ink)
                            Text(tagText(tag, .dateTime.day().month(.wide))).font(.caption).foregroundStyle(Tone.ink2)
                        }
                        .frame(width: 104, alignment: .leading)
                        if kind.alsBalken {
                            GeometryReader { flaeche in
                                Capsule().fill(Tone.moss.opacity(0.8)).frame(width: flaeche.size.width * CGFloat((wert ?? 0) / hoechster))
                            }
                            .frame(height: 6)
                        } else { Spacer() }
                        Text(wert.map(kind.text) ?? "—").font(.subheadline.weight(.semibold)).monospacedDigit()
                            .foregroundStyle(wert == nil ? Tone.ink3 : Tone.ink).fixedSize()
                            .frame(minWidth: 112, alignment: .trailing)
                    }
                    .padding(.vertical, 9)
                    .accessibilityElement(children: .combine)
                    if tag != zeitraum.start { Divider() }
                }
            }
            .padding(.top, 8)
        }
    }

    @ViewBuilder private func rhythmus(_ punkte: [DailyMetric]) -> some View {
        if let schwankung = FitnessMath.regularity(punkte) {
            Card {
                Eyebrow(T("Regularity", "Rhythmus"))
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("±\(Int(schwankung.rounded()))").font(.figure(40)).monospacedDigit()
                    Text(T("min night to night", "Min. von Nacht zu Nacht")).font(.subheadline).foregroundStyle(Tone.ink2)
                }.padding(.top, 6)
                Text(T("Variation of your sleep midpoint over two weeks. Steadier timing supports your body clock.",
                       "So stark schwankt die Mitte deines Schlafs über zwei Wochen. Weniger ist besser für die innere Uhr.")).font(.footnote).foregroundStyle(Tone.ink2).padding(.top, 6)
                if let jetlag = FitnessMath.socialJetlag(punkte) {
                    Divider().padding(.vertical, 12)
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(MetricKind.sleepHours.text(jetlag)).font(.figure(28)).monospacedDigit()
                        Text(T("social jetlag", "sozialer Jetlag")).font(.subheadline).foregroundStyle(Tone.ink2)
                    }
                    Text(T("Gap between your weekend and weekday sleep midpoints (Wittmann et al., 2006). Smaller is gentler on your body clock.",
                           "Abstand zwischen deiner Schlafmitte am Wochenende und unter der Woche (Wittmann et al., 2006). Kleiner ist besser.")).font(.caption).foregroundStyle(Tone.ink2).padding(.top, 6)
                }
            }
        }
    }

    private func ueblich(_ signal: BodySignal) -> some View {
        Card {
            Eyebrow(T("Your usual range", "Dein üblicher Bereich"))
            RangeBar(low: signal.low, high: signal.high, value: signal.recent, outside: signal.shown(kind.decimals) != .within).padding(.top, 14)
            HStack {
                Text(kind.anzeige(signal.low).zahl + " – " + kind.text(signal.high)).font(.subheadline.weight(.medium))
                Spacer()
                Text(T("from \(signal.baselineDays) days", "aus \(signal.baselineDays) Tagen")).font(.caption).foregroundStyle(Tone.ink2)
            }.padding(.top, 10)
            Text(T("The dot is your average of the last 7 days.", "Der Punkt ist dein Schnitt der letzten 7 Tage.") + " " + hinweis).font(.footnote).foregroundStyle(Tone.ink2).padding(.top, 8)
        }
    }

    private var leer: String {
        kind == .steps
            ? T("Daily steps appear as you sync your band or connect Google Health (Band → Google Health).", "Schritte erscheinen, sobald du das Armband aktualisierst oder Google Health verbindest (Armband → Google Health).")
            : T("No data yet. It comes from Google Health (Band → Google Health).", "Noch keine Daten. Sie kommen aus Google Health (Armband → Google Health).")
    }
    private var hinweis: String {
        switch kind {
        case .hrvSDNN where library.points(.hrvSDNN).last?.sourceID == GoogleHealth.quelle:
            return T("Google measures HRV as RMSSD. Older values from Apple Health are SDNN and not comparable.", "Google gibt die HRV als RMSSD an. Ältere Werte aus Apple Health sind SDNN und damit nicht vergleichbar.")
        case .hrvSDNN: return T("HRV is compared on a log scale with a ±0.5 SD band. Apple Health stores SDNN, so values aren’t comparable with RMSSD-based apps.",
                                "Apple Health speichert die HRV als SDNN. Mit Apps, die RMSSD nutzen, sind die Werte nicht vergleichbar.")
        case .restingPulse: return T("A resting heart rate above your usual range for several days often follows hard training, poor sleep, alcohol or illness.",
                                     "Liegt der Ruhepuls mehrere Tage darüber, steckt oft hartes Training, schlechter Schlaf, Alkohol oder eine Krankheit dahinter.")
        case .sleepHours: return T("Adults are advised to sleep at least 7 hours regularly (AASM/SRS consensus).", "Erwachsenen werden mindestens 7 Stunden Schlaf empfohlen (AASM/SRS).")
        case .steps: return T("More daily steps are linked to lower mortality, with benefits levelling off around 8,000–10,000 steps.",
                              "Mehr Schritte sind gesünder, ab etwa 8.000–10.000 am Tag bringt mehr kaum noch etwas.")
        case .sleepMidpoint: return ""
        }
    }
}

private struct TagesDiagramm: View {
    let kind: MetricKind
    let punkte: [DailyMetric]
    let alle: [DailyMetric]
    let zeitraum: Zeitraum
    let signal: BodySignal?
    let ziel: Double?
    @Binding var gewaehlt: Date?

    var body: some View {
        Chart {
            if let signal {
                RectangleMark(xStart: .value("Start", zeitraum.start), xEnd: .value("Ende", zeitraum.ende),
                              yStart: .value("Von", signal.low), yEnd: .value("Bis", signal.high))
                    .foregroundStyle(Tone.mossSoft.opacity(0.6))
            }
            if let gewaehlt, zeitraum.enthaelt(gewaehlt) {
                RuleMark(x: .value("Tag", mittag(gewaehlt))).foregroundStyle(Tone.ink3).lineStyle(StrokeStyle(lineWidth: 1))
            }
            ForEach(punkte) { punkt in
                if kind.alsBalken {
                    BarMark(x: .value("Tag", mittag(punkt.date)), y: .value(kind.unit, punkt.value), width: .fixed(balkenbreite))
                        .cornerRadius(zeitraum.tage > 28 ? 1 : 4)
                        .foregroundStyle(Tone.moss.opacity(hervorgehoben(punkt) ? 1 : 0.35))
                } else {
                    PointMark(x: .value("Tag", mittag(punkt.date)), y: .value(kind.unit, punkt.value))
                        .foregroundStyle(Tone.moss.opacity(hervorgehoben(punkt) ? 1 : 0.4))
                        .symbolSize(gewaehlt != nil && hervorgehoben(punkt) ? 110 : zeitraum.tage == 7 ? 60 : zeitraum.tage == 28 ? 26 : 12)
                }
            }
            ForEach(linie) { punkt in
                LineMark(x: .value("Tag", mittag(punkt.date)), y: .value("Schnitt", punkt.value))
                    .foregroundStyle(kind.alsBalken ? Tone.ink : Tone.moss)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round)).interpolationMethod(.monotone)
            }
            if let ziel {
                RuleMark(y: .value("Ziel", ziel)).foregroundStyle(Tone.ink2).lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    .annotation(position: .top, alignment: .leading, spacing: 2) {
                        // Mit Hintergrund, damit es auch auf einem hohen Balken lesbar bleibt
                        Text(T("Goal", "Ziel")).font(.caption2).foregroundStyle(Tone.ink2)
                            .padding(.horizontal, 4).background(Tone.surface.opacity(0.85), in: Capsule())
                    }
            }
        }
        .chartXScale(domain: zeitraum.start...zeitraum.ende)
        .chartYScale(domain: .automatic(includesZero: kind.alsBalken))
        .chartYAxis {
            AxisMarks(position: .trailing, values: kind == .sleepHours ? .stride(by: 2) : .automatic(desiredCount: 4)) { wert in
                AxisGridLine().foregroundStyle(Tone.hairline)
                AxisValueLabel { if let v = wert.as(Double.self) { Text(yText(v)).font(.caption2).foregroundStyle(Tone.ink2) } }
            }
        }
        .chartXAxis {
            AxisMarks(values: zeitraum.tage == 7 ? xTage.map(mittag) : xTage) { wert in
                AxisValueLabel(anchor: zeitraum.tage == 7 ? .top : .topLeading, collisionResolution: .disabled) {
                    if let tag = wert.as(Date.self) { xText(tag) }
                }
            }
        }
        .tagWaehlen { gewaehlt = $0.map { tagInnerhalb($0) } } antippen: { datum in
            let tag = tagInnerhalb(datum)
            gewaehlt = gewaehlt == tag ? nil : tag
        }
        .sensoryFeedback(.selection, trigger: gewaehlt)
        .accessibilityLabel(T("\(kind.title), daily values", "\(kind.title), Tageswerte"))
    }

    private var balkenbreite: CGFloat { zeitraum.tage == 7 ? 24 : zeitraum.tage == 28 ? 7 : 2.5 }
    private func hervorgehoben(_ punkt: DailyMetric) -> Bool { gewaehlt.map { Calendar.current.isDate($0, inSameDayAs: punkt.date) } ?? true }
    private func tagInnerhalb(_ datum: Date) -> Date {
        let tag = Calendar.current.startOfDay(for: datum)
        return min(max(tag, zeitraum.start), zeitraum.letzter)
    }

    private func yText(_ wert: Double) -> String {
        switch kind {
        case .sleepMidpoint: return Format.clock(hours: wert)
        case .sleepHours: return "\(Int(wert)) h"
        default: return wert.formatted(.number.precision(.fractionLength(0)).locale(Sprache.locale))
        }
    }
    /// Woche: jeder Tag. Sonst die Montage, bei 12 Wochen jeder dritte.
    private var xTage: [Date] {
        if zeitraum.tage == 7 { return zeitraum.alleTage }
        let montage = zeitraum.alleTage.filter { Calendar.current.component(.weekday, from: $0) == 2 }
        return zeitraum.tage == 28 ? montage : montage.enumerated().filter { $0.offset % 3 == 0 }.map(\.element)
    }
    @ViewBuilder private func xText(_ tag: Date) -> some View {
        if zeitraum.tage == 7 {
            let heute = Calendar.current.isDateInToday(tag)
            VStack(spacing: 1) {
                Text(tagText(tag, .dateTime.weekday(.abbreviated))).font(.caption.weight(heute ? .bold : .medium)).foregroundStyle(heute ? Tone.moss : tag > Date() ? Tone.ink3 : Tone.ink)
                Text(tagText(tag, .dateTime.day())).font(.caption2).foregroundStyle(Tone.ink2)
            }
        } else {
            Text(tagText(tag, .dateTime.day().month(.abbreviated))).font(.caption2).foregroundStyle(Tone.ink2)
        }
    }

    /// Woche: Punkte verbinden. Sonst der gleitende 7-Tage-Schnitt, wo mindestens vier Tage da sind.
    private struct Punkt: Identifiable { let date: Date; let value: Double; var id: Date { date } }
    private var linie: [Punkt] {
        if zeitraum.tage == 7 { return kind.alsBalken ? [] : punkte.map { Punkt(date: $0.date, value: $0.value) } }
        return punkte.compactMap { punkt in
            let ab = Calendar.current.plus(-6, punkt.date)
            let fenster = alle.filter { $0.date >= ab && $0.date <= punkt.date }
            guard fenster.count >= 4, let schnitt = FitnessMath.mean(fenster.map(\.value)) else { return nil }
            return Punkt(date: punkt.date, value: schnitt)
        }
    }
}

// MARK: - Finger auf dem Diagramm

// Beides ohne „private“, Tagesverlauf.swift benutzt es auch.
extension View {
    /// `ziehen` bekommt beim Halten das Datum unter dem Finger und nil beim Loslassen, `antippen` das Datum beim Tippen.
    func tagWaehlen(ziehen: @escaping (Date?) -> Void, antippen: @escaping (Date) -> Void) -> some View {
        chartOverlay { proxy in
            GeometryReader { flaeche in
                let datum: (CGPoint) -> Date? = { ort in
                    guard let rahmen = proxy.plotFrame.map({ flaeche[$0] }), rahmen.width > 1 else { return nil }
                    return proxy.value(atX: min(max(ort.x - rahmen.minX, 0), rahmen.width - 1), as: Date.self)
                }
                Fingerflaeche(gehalten: { ort in if let d = datum(ort) { ziehen(d) } }, losgelassen: { ziehen(nil) },
                              angetippt: { ort in if let d = datum(ort) { antippen(d) } })
            }
        }
    }
}

/// Durchsichtige Fläche mit UIKit-Gesten, weil sich nur so Halten, Blättern und Scrollen sauber trennen lassen:
/// Wer die Geste zuerst erkennt, sperrt die anderen.
struct Fingerflaeche: UIViewRepresentable {
    let gehalten: (CGPoint) -> Void
    let losgelassen: () -> Void
    let angetippt: (CGPoint) -> Void

    final class Coordinator: NSObject {
        var flaeche: Fingerflaeche
        init(_ flaeche: Fingerflaeche) { self.flaeche = flaeche }

        @objc func halten(_ geste: UILongPressGestureRecognizer) {
            switch geste.state {
            case .began, .changed: flaeche.gehalten(geste.location(in: geste.view))
            case .ended, .cancelled, .failed: flaeche.losgelassen()
            default: break
            }
        }
        @objc func tippen(_ geste: UITapGestureRecognizer) { flaeche.angetippt(geste.location(in: geste.view)) }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIView(context: Context) -> UIView {
        let ansicht = UIView()
        ansicht.backgroundColor = .clear
        let halten = UILongPressGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.halten))
        halten.minimumPressDuration = 0.25
        let tippen = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tippen))
        ansicht.addGestureRecognizer(halten)
        ansicht.addGestureRecognizer(tippen)
        return ansicht
    }
    func updateUIView(_ ansicht: UIView, context: Context) { context.coordinator.flaeche = self }
}

// MARK: - Training

/// Form, Fitness und Ermüdung der letzten acht Wochen, oben die Werte von heute oder vom gewählten Tag.
private struct TrainingsDiagramm: View {
    let staende: [TrainingState]
    @State private var gewaehlt: Date?

    var body: some View {
        if let erster = staende.first, let letzter = staende.last {
            let stand = gewaehlt.flatMap { tag in staende.first { $0.date == tag } } ?? letzter
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 22) {
                    wert(T("Form", "Form"), Format.signed(stand.form))
                    wert(T("Fitness", "Fitness"), "\(Int(stand.fitness.rounded()))")
                    wert(T("Fatigue", "Ermüdung"), "\(Int(stand.fatigue.rounded()))")
                }
                Text(gewaehlt == nil ? T("Today", "Heute") : tagText(stand.date, .dateTime.weekday(.wide).day().month(.wide)))
                    .font(.footnote.weight(gewaehlt == nil ? .regular : .semibold)).foregroundStyle(gewaehlt == nil ? Tone.ink2 : Tone.moss).padding(.top, 6)
                Chart {
                    if let gewaehlt { RuleMark(x: .value("Tag", gewaehlt)).foregroundStyle(Tone.ink3).lineStyle(StrokeStyle(lineWidth: 1)) }
                    ForEach(staende) { s in
                        LineMark(x: .value("Tag", s.date), y: .value("Fitness", s.fitness), series: .value("Reihe", "Fitness"))
                            .foregroundStyle(Tone.moss).lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round)).interpolationMethod(.monotone)
                        LineMark(x: .value("Tag", s.date), y: .value("Ermüdung", s.fatigue), series: .value("Reihe", "Ermüdung"))
                            .foregroundStyle(Tone.ink2).lineStyle(StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [3, 3])).interpolationMethod(.monotone)
                    }
                    if gewaehlt != nil {
                        PointMark(x: .value("Tag", stand.date), y: .value("Fitness", stand.fitness)).foregroundStyle(Tone.moss).symbolSize(70)
                        PointMark(x: .value("Tag", stand.date), y: .value("Ermüdung", stand.fatigue)).foregroundStyle(Tone.ink2).symbolSize(50)
                    }
                }
                .chartXScale(domain: erster.date...max(letzter.date, erster.date.addingTimeInterval(86400)))
                .chartYAxis { AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { _ in AxisGridLine().foregroundStyle(Tone.hairline); AxisValueLabel().font(.caption2).foregroundStyle(Tone.ink2) } }
                .chartXAxis {
                    // Höchstens vier echte Tage, sonst steht bei kurzem Zeitraum mehrfach dasselbe Datum
                    AxisMarks(preset: .aligned, values: stride(from: 0, to: staende.count, by: max(1, (staende.count + 3) / 4)).map { staende[$0].date }) { _ in
                        AxisValueLabel(format: .dateTime.day().month(.abbreviated).locale(Sprache.locale)).font(.caption2).foregroundStyle(Tone.ink2)
                    }
                }
                .tagWaehlen { gewaehlt = $0.map(naechster) } antippen: { datum in
                    let tag = naechster(datum)
                    gewaehlt = gewaehlt == tag ? nil : tag
                }
                .sensoryFeedback(.selection, trigger: gewaehlt)
                .frame(height: 180).padding(.top, 14)
                HStack(spacing: 14) {
                    legende(Tone.moss, T("Fitness · 42-day", "Fitness · 42 Tage"))
                    legende(Tone.ink2, T("Fatigue · 7-day", "Ermüdung · 7 Tage"))
                }.padding(.top, 10)
            }
        }
    }
    private func naechster(_ datum: Date) -> Date {
        staende.min { abs($0.date.timeIntervalSince(datum)) < abs($1.date.timeIntervalSince(datum)) }!.date
    }
    private func wert(_ name: String, _ zahl: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(zahl).font(.figure(34)).monospacedDigit()
            Text(name).font(.caption).foregroundStyle(Tone.ink2)
        }
    }
    private func legende(_ farbe: Color, _ text: String) -> some View {
        HStack(spacing: 5) { Capsule().fill(farbe).frame(width: 12, height: 4); Text(text).font(.caption2).foregroundStyle(Tone.ink2) }
    }
}

/// Belastung der letzten acht Kalenderwochen.
private struct WeeklyLoadCard: View {
    @EnvironmentObject private var library: AppStore
    @State private var gewaehlt: Date?
    private struct Woche: Identifiable { let start: Date; let last: Double; var id: Date { start }; var mitte: Date { start.addingTimeInterval(3.5 * 86400) } }

    var body: some View {
        let kalender = Calendar.current
        let diese = kalender.dateInterval(of: .weekOfYear, for: Date())!.start
        let wochen = (0..<8).reversed().map { zurueck -> Woche in
            let start = kalender.plus(-7 * zurueck, diese), ende = kalender.plus(7, start)
            return Woche(start: start, last: library.data.workouts.filter { $0.date >= start && $0.date < ende }.compactMap(\.load).reduce(0, +))
        }
        if wochen.contains(where: { $0.last > 0 }) {
            let woche = wochen.first { $0.start == gewaehlt } ?? wochen.last!
            Card {
                Eyebrow(T("Weekly load", "Belastung pro Woche"))
                Text(Int(woche.last).formatted(.number.locale(Sprache.locale))).font(.figure(34)).monospacedDigit().padding(.top, 6)
                Text(woche.start == diese ? T("This week", "Diese Woche")
                     : tagText(woche.start, .dateTime.day().month(.abbreviated)) + " – " + tagText(kalender.plus(6, woche.start), .dateTime.day().month(.abbreviated)))
                    .font(.footnote.weight(gewaehlt == nil ? .regular : .semibold)).foregroundStyle(gewaehlt == nil ? Tone.ink2 : Tone.moss)
                Chart(wochen) { w in
                    BarMark(x: .value("Woche", w.mitte), y: .value("Belastung", w.last), width: .fixed(22))
                        .cornerRadius(4).foregroundStyle(Tone.moss.opacity(w.start == woche.start ? 1 : 0.35))
                }
                .chartXScale(domain: wochen[0].start...kalender.plus(7, diese))
                .chartYAxis(.hidden)
                .chartXAxis {
                    AxisMarks(values: wochen.enumerated().filter { $0.offset % 2 == 1 }.map(\.element.mitte)) { wert in
                        AxisValueLabel(anchor: .top, collisionResolution: .disabled) {
                            if let mitte = wert.as(Date.self) {
                                Text(tagText(mitte.addingTimeInterval(-3.5 * 86400), .dateTime.day().month(.abbreviated))).font(.caption2).foregroundStyle(Tone.ink2)
                            }
                        }
                    }
                }
                .tagWaehlen { gewaehlt = $0.map { naechste($0, wochen) } } antippen: { datum in
                    let start = naechste(datum, wochen)
                    gewaehlt = gewaehlt == start ? nil : start
                }
                .sensoryFeedback(.selection, trigger: gewaehlt)
                .frame(height: 130).padding(.top, 12)
            }
        }
    }
    private func naechste(_ datum: Date, _ wochen: [Woche]) -> Date {
        wochen.min { abs($0.mitte.timeIntervalSince(datum)) < abs($1.mitte.timeIntervalSince(datum)) }!.start
    }
}

// Ende Version 7 (TrendsDiagramm)

