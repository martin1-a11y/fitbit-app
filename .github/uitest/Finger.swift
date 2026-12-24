import XCTest
final class Bilder: XCTestCase {
    let app = XCUIApplication(bundleIdentifier: "de.fitbittimer.app")
    override func setUp() { continueAfterFailure = true }
    func foto(_ n: String) { try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "/tmp/bilder/\(n).png")) }
    func start(_ tab: Int, _ seite: String, vorschau: Bool) {
        app.launchArguments = (vorschau ? ["--preview"] : []) + ["--tab", "\(tab)", "-AppleLanguages", "(de)", "-AppleLocale", "de_DE", "-fitbitTimer.trendReihenfolge", "Sleep", "-fitbitTimer.startseite", seite]
        app.launch(); sleep(4)
    }
    func zurueck() { app.navigationBars.buttons.element(boundBy: 0).tap(); sleep(2) }
    func knopf(_ n: String) -> XCUIElement { app.buttons[n].firstMatch }
    /// Kachel mit rundem Knopf: rechts oben, bzw. auf den Titel tippen
    func kachel(_ x: CGFloat, _ y: CGFloat) { app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)).tap(); sleep(2) }

    func test1Schlaf() {
        start(2, "puls:klein", vorschau: true); foto("s1-diagramm"); app.swipeUp(velocity: .slow); sleep(1); foto("s2-qualitaet"); app.swipeDown(); app.swipeDown(); sleep(1); knopf("Woche").tap(); sleep(2); foto("s4-woche"); knopf("Tag").tap(); sleep(2)
        app.swipeUp(velocity: .slow); sleep(1); foto("s2-qualitaet")
        app.swipeUp(velocity: .slow); sleep(1); foto("s3-phasen")
    }
    func test2Seiten() {
        start(0, "puls:klein|gewicht:klein|training:klein|akku:klein", vorschau: true)
        let akku = knopf("Akku vom Armband"); XCTAssertTrue(akku.waitForExistence(timeout: 5)); akku.tap(); sleep(2); foto("a1-akku"); zurueck()
        kachel(0.25, 0.25); foto("p1-puls-live"); zurueck()
        kachel(0.60, 0.245); foto("g0-gewicht-seite"); app.swipeUp(); sleep(1); foto("g0-gewicht-seite2")
    }
    func test3GewichtEcht() {
        start(0, "gewicht:breit|training:klein", vorschau: false); foto("g1-leer")
        kachel(0.5, 0.42); foto("g2-seite-leer")
        if knopf("Gewicht eintragen").exists { knopf("Gewicht eintragen").tap() } ; sleep(2)
        let feld = app.textFields.firstMatch; XCTAssertTrue(feld.waitForExistence(timeout: 5)); feld.tap(); feld.typeText("78,4"); foto("g3-eintragen")
        knopf("Mehr").tap(); knopf("Mehr").tap(); sleep(1); foto("g4-plus")
        knopf("Sichern").tap(); sleep(2); foto("g5-gesichert")
        XCTAssertTrue(app.staticTexts["78,6 kg"].exists || app.buttons.containing(NSPredicate(format: "label CONTAINS '78,6'")).firstMatch.exists)
        app.terminate(); app.launch(); sleep(4); foto("g6-neustart")
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS '78,6'")).firstMatch.exists)
        kachel(0.3, 0.35); sleep(1)
        app.buttons.containing(NSPredicate(format: "label CONTAINS '78,6'")).firstMatch.tap(); sleep(2); foto("g7-bearbeiten")
        knopf("Eintrag löschen").tap(); sleep(2); foto("g8-geloescht")
        XCTAssertFalse(app.buttons.containing(NSPredicate(format: "label CONTAINS '78,6'")).firstMatch.exists)
    }
    func test4Training() {
        start(0, "training:klein|puls:klein|schlaf:breit", vorschau: false); foto("t1")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.397, dy: 0.413)).tap(); sleep(2); foto("t2-start")
        XCTAssertTrue(app.staticTexts["Was machst du?"].exists)
        knopf("Laufen").tap(); sleep(3); foto("t3-laeuft")
        knopf("Schließen").tap(); sleep(2); foto("t4-kachel")
        app.tabBars.buttons["Wecker"].tap(); sleep(2); app.tabBars.buttons["Heute"].tap(); sleep(2); foto("t5-zurueck")
        // Beenden, sichern und unter „Einheiten“ ansehen
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.397, dy: 0.413)).tap(); sleep(2); knopf("Beenden").tap(); sleep(2); foto("t6-beenden"); knopf("Sichern").tap(); sleep(3); foto("t7-heute")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.37)).tap(); sleep(2); for _ in 0..<3 { app.swipeUp(); sleep(1) }
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Einheiten'")).firstMatch.tap(); sleep(2); foto("t8-einheiten")
        app.buttons.matching(NSPredicate(format: "label CONTAINS 'Laufen'")).firstMatch.tap(); sleep(3); foto("t9-seite")
        XCTAssertTrue(app.staticTexts["Laufen"].exists)
    }
    func test5Anpassen() {
        start(0, "gewicht:klein|puls:klein|akku:klein", vorschau: true); knopf("Anpassen").tap(); sleep(2); foto("n1-anpassen"); start(0, "schlaf:breit|schlaf:klein|puls:breit", vorschau: true); foto("n2-schlaf")
    }
}

final class Google: XCTestCase {
    let app = XCUIApplication(bundleIdentifier: "de.fitbittimer.app")
    func foto(_ n: String) { try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "/tmp/bilder/\(n).png")) }
    func finde(_ t: String) -> XCUIElement { app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", t)).firstMatch }
    func start(_ tab: Int, _ seite: String = "puls:breit|training:klein|gewicht:klein|training:breit") {
        app.launchArguments = ["--tab", "\(tab)", "-AppleLanguages", "(de)", "-AppleLocale", "de_DE", "-fitbitTimer.googleClientID", "123-abc.apps.googleusercontent.com", "-testZugang", "dauer",
                               "-fitbitTimer.trendReihenfolge", "Heart rate", "-fitbitTimer.startseite", seite]
        app.launch(); sleep(5)
    }
    func zurueck() { app.navigationBars.buttons.element(boundBy: 0).tap(); sleep(2) }
    func test1Training() {
        continueAfterFailure = true
        start(0); sleep(40); foto("h0-heute")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.42)).tap(); sleep(3)
        app.buttons["Früher"].firstMatch.tap(); sleep(2); foto("h1-gestern"); app.swipeUp(velocity: .slow); sleep(1); foto("h2-gestern-zeilen")
        XCTAssertTrue(finde("Training ansehen: Krafttraining").exists); XCTAssertTrue(finde("Training ansehen: Radfahren").exists)
        XCTAssertFalse(finde("Training ansehen: Gehen").exists)
        finde("Training ansehen: Krafttraining").tap(); sleep(4); foto("h3-kraft"); app.swipeUp(); sleep(1); foto("h4-kraft-zonen")
        app.buttons["Bearbeiten"].firstMatch.tap(); sleep(2); app.swipeUp(); sleep(1); foto("h5-bearbeiten")
        app.sliders.firstMatch.adjust(toNormalizedSliderPosition: 0.7); app.steppers.buttons.element(boundBy: 0).tap(); sleep(1)
        app.buttons["Sichern"].firstMatch.tap(); sleep(4); app.swipeDown(); sleep(1); foto("h6-geaendert"); zurueck()
        finde("Training ansehen: Radfahren").tap(); sleep(3); foto("h7-rad"); app.swipeUp(); sleep(1)
        app.buttons["Einheit löschen"].firstMatch.tap(); sleep(1); foto("h8-loeschen"); app.buttons["Löschen"].firstMatch.tap(); sleep(2)
        XCTAssertFalse(finde("Training ansehen: Radfahren").exists); foto("h9-ohne-rad")
        // Neu starten und noch einmal abrufen: Änderung und Löschung müssen bleiben
        app.terminate(); start(3); for _ in 0..<5 { if app.staticTexts["Google Health"].firstMatch.isHittable { break }; app.swipeUp(velocity: .slow); sleep(1) }
        app.staticTexts["Google Health"].firstMatch.tap(); sleep(2); app.buttons["Jetzt abrufen"].firstMatch.tap(); sleep(6); foto("i0-google")
        app.switches["Auch Gehen übernehmen"].firstMatch.switches.firstMatch.tap(); sleep(2)
        app.terminate(); start(0); app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.42)).tap(); sleep(3)
        app.buttons["Früher"].firstMatch.tap(); sleep(2); app.swipeUp(velocity: .slow); sleep(1); foto("i1-nach-abruf")
        XCTAssertTrue(finde("1 h 15 min").exists, "Änderung weg"); XCTAssertFalse(finde("Training ansehen: Radfahren").exists); XCTAssertTrue(finde("Training ansehen: Gehen").exists)
    }
    func test2Einheiten() {
        start(0, "training:klein|puls:klein"); sleep(25); foto("j0")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.37)).tap(); sleep(3); foto("j1-training")
        for _ in 0..<3 { app.swipeUp(); sleep(1) }
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Einheiten'")).firstMatch.tap(); sleep(2); foto("j2-einheiten")
        app.buttons.matching(NSPredicate(format: "label CONTAINS 'Laufen'")).firstMatch.tap(); sleep(4); foto("j3-laufen"); app.swipeUp(); sleep(1); foto("j4-laufen-zonen")
    }
}

/// Neue Kachelgröße, auf einem iPhone mit 375 Punkten Breite
final class Schmal: XCTestCase {
    let app = XCUIApplication(bundleIdentifier: "de.fitbittimer.app")
    override func setUp() { continueAfterFailure = true }
    func foto(_ n: String) { try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "/tmp/bilder/\(n).png")) }
    func start(_ seite: String?, vorschau: Bool = true, tab: Int = 0) {
        app.launchArguments = (vorschau ? ["--preview"] : []) + ["--tab", "\(tab)", "-AppleLanguages", "(de)", "-AppleLocale", "de_DE", "-fitbitTimer.trendReihenfolge", "Sleep"] + (seite.map { ["-fitbitTimer.startseite", $0] } ?? [])
        app.launch(); sleep(4)
    }
    func griff(_ n: String) -> XCUIElement { app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Größe von \(n) ändern")).firstMatch }
    let alle = "gewicht:flach|akku:flach|puls:flach|schritte:flach|training:flach|habits:flach|wecker:flach|schlaf:flach|erholung:flach|hrv:flach|ruhepuls:flach|koerper:flach|schlafmitte:flach|akku:klein"
    func test1Alle() {
        start(alle); foto("k1-alle"); app.swipeUp(); sleep(1); foto("k1-alle-unten")
        XCUIDevice.shared.appearance = .light; sleep(1); foto("k2-hell"); XCUIDevice.shared.appearance = .dark
        start(alle, vorschau: false); foto("k3-leer")
        start("gewicht:flach|akku:flach|puls:klein|schlaf:breit|training:flach|schritte:klein|hrv:flach"); foto("k4-gemischt")
    }
    func test2Aendern() {
        start("gewicht:klein|akku:klein|schlaf:breit|puls:flach"); app.buttons["Anpassen"].firstMatch.tap(); sleep(2); foto("k5-anpassen")
        XCTAssertEqual(griff("Gewicht").value as? String, "Klein")
        for soll in ["Breit", "Flach", "Klein"] { griff("Gewicht").tap(); sleep(1); XCTAssertEqual(griff("Gewicht").value as? String, soll) }
        func zug(_ n: String, _ dx: CGFloat, _ dy: CGFloat, _ soll: String) { let c = griff(n).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)); c.press(forDuration: 0.05, thenDragTo: c.withOffset(CGVector(dx: dx, dy: dy))); sleep(1); XCTAssertEqual(griff(n).value as? String, soll, "\(n) \(dx) \(dy)") }
        zug("Akku", 0, -70, "Flach"); foto("k6-flach"); zug("Akku", 0, 60, "Klein"); zug("Akku", app.frame.maxX - griff("Akku").frame.midX - 2, 0, "Breit"); zug("Akku", -90, 0, "Klein"); zug("Akku", 0, -70, "Flach")
        // Lücke unter der flachen Kachel: Puls von unten hineinziehen
        XCTAssertGreaterThan(griff("Puls").frame.minY, griff("Schlaf").frame.minY); foto("k7-vorher")
        let o = app.coordinate(withNormalizedOffset: .zero), p = griff("Puls").frame, z = griff("Akku").frame
        o.withOffset(CGVector(dx: p.midX - 70, dy: p.midY - 20)).press(forDuration: 0.5, thenDragTo: o.withOffset(CGVector(dx: z.midX - 70, dy: z.midY + 60)), withVelocity: .slow, thenHoldForDuration: 0.6); sleep(2); foto("k8-gestapelt")
        XCTAssertLessThan(griff("Puls").frame.minY, griff("Schlaf").frame.minY); XCTAssertEqual(griff("Puls").frame.midX, griff("Akku").frame.midX, accuracy: 3); XCTAssertGreaterThan(griff("Puls").frame.minY, griff("Akku").frame.minY)
        app.buttons["Hinzufügen"].firstMatch.tap(); sleep(2); app.buttons["Flach"].firstMatch.tap(); sleep(1); foto("k9-hinzufuegen")
    }
    func test6Alt() { start("gewicht:schmal|akku:schmal|puls:klein|habits:schmal"); foto("m3-alt") }  // so gespeichert in 1.1.107
    func test3Merken() {
        app.launchArguments = ["-AppleLanguages", "(de)", "-AppleLocale", "de_DE"]; app.launch(); sleep(4)
        func auf() { for _ in 0..<8 where !app.buttons["Anpassen"].firstMatch.isHittable { app.swipeUp(); sleep(1) }; app.buttons["Anpassen"].firstMatch.tap(); sleep(2) }
        auf(); let vorher = griff("Gewicht").value as? String; griff("Gewicht").tap(); sleep(1); let neu = griff("Gewicht").value as? String; XCTAssertNotEqual(vorher, neu)
        app.buttons["Fertig"].firstMatch.tap(); sleep(1); app.terminate(); app.launch(); sleep(4); auf(); XCTAssertEqual(griff("Gewicht").value as? String, neu, "nicht gemerkt"); foto("l1-gemerkt")
    }
    func test4Knoepfe() {
        start("gewicht:flach|training:flach|akku:flach|hrv:flach", vorschau: false)
        app.buttons["Gewicht eintragen"].firstMatch.tap(); sleep(2); foto("l2-wiegen"); XCTAssertTrue(app.buttons["Sichern"].exists); app.buttons["Abbrechen"].firstMatch.tap(); sleep(1)
        app.buttons["Einheit starten"].firstMatch.tap(); sleep(2); XCTAssertTrue(app.staticTexts["Was machst du?"].exists); app.buttons["Schließen"].firstMatch.tap(); sleep(1)
        app.staticTexts["Gewicht"].firstMatch.tap(); sleep(2); foto("l3-gewicht-seite")
    }
    func test5Schlaf() { start("schlaf:breit|schlaf:klein"); foto("m0-kachel"); start("puls:klein", tab: 2); foto("m1-schlaf"); app.swipeUp(velocity: .slow); sleep(1); foto("m2-qualitaet") }
}

final class Neu: XCTestCase {
    let app = XCUIApplication(bundleIdentifier: "de.fitbittimer.app")
    override func setUp() { continueAfterFailure = true }
    func foto(_ n: String) { try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "/tmp/bilder/\(n).png")) }
    func start(_ seite: String?, vorschau: Bool = true, tab: Int = 0) {
        app.launchArguments = (vorschau ? ["--preview"] : []) + ["--tab", "\(tab)", "-AppleLanguages", "(de)", "-AppleLocale", "de_DE", "-fitbitTimer.trendReihenfolge", "Sleep"] + (seite.map { ["-fitbitTimer.startseite", $0] } ?? [])
        app.launch(); sleep(4)
    }
    func griff(_ n: String) -> XCUIElement { app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Größe von \(n) ändern")).firstMatch }
    let alle = "gewicht:flach|akku:flach|puls:flach|schritte:flach|training:flach|habits:flach|wecker:flach|schlaf:flach|erholung:flach|hrv:flach|ruhepuls:flach|koerper:flach|schlafmitte:flach|akku:klein"
    let neue = ["timer", "gym", "letztes", "schlafqualitaet", "wochenschritte", "form", "habits"]
    func seite(_ g: String) -> String { neue.map { $0 + ":" + g }.joined(separator: "|") }
    func test1Neu() {
        start(seite("flach")); foto("q1-schmal"); start(seite("klein")); foto("q2-klein"); app.swipeUp(); sleep(1); foto("q2-klein-unten")
        start(seite("breit")); foto("q3-breit"); app.swipeUp(velocity: .slow); sleep(1); foto("q3-breit-2"); app.swipeUp(); sleep(1); foto("q3-breit-3")
        start(seite("klein"), vorschau: false); foto("q4-leer")
    }
    func test2Oeffnen() {
        start("timer:flach|gym:flach|letztes:flach|schlafqualitaet:flach|form:flach|wochenschritte:flach")
        func auf(_ n: String, _ bild: String) { app.buttons.matching(NSPredicate(format: "label CONTAINS %@", n)).firstMatch.tap(); sleep(3); foto(bild) }
        auf("Zuletzt", "r3-training"); XCTAssertTrue(app.buttons["Bearbeiten"].exists); app.navigationBars.buttons.element(boundBy: 0).tap(); sleep(2)
        auf("Qualität", "r4-qualitaet"); app.navigationBars.buttons.element(boundBy: 0).tap(); sleep(2)
    }
    func test3Habits() {
        for g in ["klein", "flach"] {
            start("habits:" + g); foto("u1-" + g)
            let h = app.buttons.matching(NSPredicate(format: "value IN {'Offen', 'Erledigt'}")).firstMatch
            guard h.exists else { XCTFail("kein Habit zum Abhaken (" + g + ")"); continue }
            let vorher = h.value as? String; h.tap(); sleep(1); foto("u2-" + g)
            XCTAssertNotEqual(app.buttons.matching(NSPredicate(format: "value IN {'Offen', 'Erledigt'}")).firstMatch.value as? String, vorher)
            XCTAssertTrue(app.staticTexts["Heute"].exists || app.navigationBars["Heute"].exists)
        }
    }
    func hinweis(_ bild: String) {
        // Im Vorschau-Modus wird nichts gesendet, der Hinweis muss trotzdem kommen
        XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout: 6), bild); foto(bild); if app.alerts.firstMatch.exists { app.alerts.buttons["OK"].tap() }; sleep(1)
    }
    func test4Timer() {
        start("timer:flach|akku:flach|gewicht:klein"); foto("w1-flach")
        app.buttons["Zeit wählen"].firstMatch.tap(); sleep(1); foto("w2-menue"); app.buttons["20 min"].firstMatch.tap(); sleep(1); XCTAssertEqual(app.buttons["Zeit wählen"].firstMatch.value as? String, "20 min")
        app.buttons["Timer starten"].firstMatch.tap(); hinweis("w3-gestartet")
        start("timer:klein"); foto("w4-klein"); XCTAssertTrue(app.staticTexts["20"].firstMatch.exists, "Zeit nicht gemerkt")
        app.buttons["Mehr"].firstMatch.tap(); sleep(1); XCTAssertTrue(app.staticTexts["25"].firstMatch.exists); app.buttons["Weniger"].firstMatch.tap(); sleep(1)
        app.buttons["Timer starten"].firstMatch.tap(); hinweis("w5-klein")
        start("timer:breit"); app.buttons["15 min"].firstMatch.tap(); sleep(1); foto("w6-breit"); XCTAssertTrue(app.buttons["15 min"].firstMatch.isSelected)
        app.staticTexts["FITBIT-TIMER"].firstMatch.exists ? app.staticTexts["FITBIT-TIMER"].firstMatch.tap() : app.staticTexts["Fitbit-Timer"].firstMatch.tap(); sleep(3); foto("w7-seite")
        app.pickerWheels.element(boundBy: 0).adjust(toPickerWheelValue: "1"); app.pickerWheels.element(boundBy: 1).adjust(toPickerWheelValue: "25"); sleep(1); foto("w8-raeder")
        app.buttons["Auf dem Armband starten"].firstMatch.tap(); sleep(3); foto("w9-gesendet")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Vorschau-Modus'")).firstMatch.exists)
        app.navigationBars.buttons.element(boundBy: 0).tap(); sleep(2); foto("w10-zurueck"); XCTAssertTrue(app.staticTexts["1:25"].firstMatch.exists)
    }
    func test5Laeuft() {
        // Eingetragener Timer von eben, als liefe er: nur die Anzeige
        for g in ["flach", "klein", "breit"] {
            app.launchArguments = ["--preview", "--laeuft", "--tab", "0", "-AppleLanguages", "(de)", "-AppleLocale", "de_DE", "-fitbitTimer.startseite", "timer:" + g]
            app.launch(); sleep(4); foto("x-" + g); XCTAssertTrue(app.buttons["Timer löschen"].firstMatch.exists)
        }
    }
    func test6Wecker() {
        start(nil, tab: 1); foto("y1-wecker")
        let vorher = app.switches.count; XCTAssertGreaterThan(vorher, 0)
        app.cells.firstMatch.swipeLeft(); sleep(1); foto("y2-wischen"); app.buttons["Löschen"].firstMatch.tap(); sleep(2); foto("y3")
        if app.buttons["Wecker löschen"].firstMatch.exists { app.buttons["Wecker löschen"].firstMatch.tap(); sleep(2) }
        foto("y4-geloescht"); XCTAssertEqual(app.switches.count, vorher - 1); XCTAssertTrue(app.switches.count == 0 || app.switches.firstMatch.isEnabled)
    }
}
