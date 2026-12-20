import XCTest

/// Zustimmung vor Claude und ElevenLabs (Apple 5.1.2): gefragt wird beim ersten Mal, genau dort.
/// Die anderen Tests stimmen per NOMI_AUTO_CONSENT still zu; hier ist das aus.
final class ConsentUITests: NomiUITestCase {
    /// Erste Frage an nomi: Blatt erscheint, „Lieber nicht“ schickt nichts, „Einverstanden“ schon.
    /// Danach steht die Wahl im Profil, und ausgeschaltet fragt nomi wieder.
    @MainActor
    func testClaudeConsentInChatAndProfile() throws {
        let app = try launchWithNewHousehold(extraEnvironment: ["NOMI_AUTO_CONSENT": "0"])
        app.tab("nomi").tap()
        let input = app.textFields["Frag nomi"]
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        input.tap()
        input.typeText("Wie lange halten gekochte Eier im Kühlschrank?\n")

        let decline = app.buttons["consent-decline"]
        XCTAssertTrue(decline.waitForExistence(timeout: 10), "Kein Zustimmungs-Blatt vor der ersten Frage")
        XCTAssertTrue(app.staticTexts["Darf nomi dafür KI nutzen?"].exists)
        sleep(1)
        snapshot(app, "130-consent-claude")
        decline.tap()
        let declined = app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "Ohne dein Okay")).firstMatch
        XCTAssertTrue(declined.waitForExistence(timeout: 5), "Kein Hinweis nach „Lieber nicht“")
        snapshot(app, "131-consent-declined")

        // Nächster Versuch fragt wieder – diesmal einverstanden, nomi antwortet
        input.tap()
        input.typeText("Wie lange halten gekochte Eier im Kühlschrank?\n")
        let accept = app.buttons["consent-accept"]
        XCTAssertTrue(accept.waitForExistence(timeout: 10), "Nach „Lieber nicht“ fragt nomi nicht erneut")
        let replies = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "nomi: "))
        let before = replies.count
        accept.tap()
        let answered = expectation(for: NSPredicate(format: "count > %d", before), evaluatedWith: replies)
        XCTAssertEqual(XCTWaiter.wait(for: [answered], timeout: 90), .completed, "Keine Antwort nach dem Okay")
        XCTAssertFalse(declined.exists)

        // Im Profil: KI an, Stimme noch nicht gefragt (aus). Vorher ausrollen lassen – der Chat scrollt noch zur Antwort
        sleep(2)
        app.buttons["Haushalt und Konto"].firstMatch.tap()
        let claude = app.switches["consent-toggle-claude"]
        let voice = app.switches["consent-toggle-voice"]
        XCTAssertTrue(claude.waitForExistence(timeout: 10), "Schalter „KI-Antworten“ fehlt im Profil")
        XCTAssertEqual(claude.value as? String, "1")
        XCTAssertEqual(voice.value as? String, "0")

        // Ausschalten (Schalter selbst antippen, die Zeile reicht nicht) – dann fragt nomi beim nächsten Mal wieder
        claude.switches.firstMatch.tap()
        XCTAssertTrue(waitFor(claude, value: "0"))
        sleep(1)
        snapshot(app, "132-consent-settings")
        app.buttons["Fertig"].tap()
        input.tap()
        input.typeText("Und rohe Eier?\n")
        XCTAssertTrue(app.buttons["consent-decline"].waitForExistence(timeout: 10), "Ausgeschaltet fragt nomi nicht erneut")
        app.buttons["consent-decline"].tap()
    }

    /// Erste gesprochene Antwort im Kochmodus: eigene Frage zur Stimme. „iPhone-Stimme“ liest mit dem Gerät vor
    /// und fragt danach nicht mehr. Hier mit Stimme über die Function – abgelehnt wird, also kostet es nichts.
    @MainActor
    func testVoiceConsentAtFirstSpokenAnswer() throws {
        let app = try launchWithNewHousehold(extraEnvironment: [
            "NOMI_AUTO_CONSENT": "0",
            "NOMI_LOCAL_VOICE": "0",
            "NOMI_VOICE_TEST": "1",
            "NOMI_VOICE_SPEAK": "1",
            "NOMI_VOICE_SCRIPT": "Hey nomi, weiter|Hey nomi, zurück",
        ])
        createRecipe(app, title: "Rührei", ingredients: "3 Eier\nSalz", steps: ["Eier verquirlen und stocken lassen."])
        app.buttons.containing(NSPredicate(format: "label CONTAINS %@", "Rührei")).firstMatch.tap()
        let cook = app.buttons["Jetzt kochen"]
        XCTAssertTrue(cook.waitForExistence(timeout: 5))
        cook.tap()
        app.buttons["voice-toggle"].tap()
        let chefi = app.buttons["voice-chefi"]
        XCTAssertTrue(chefi.waitForExistence(timeout: 3))
        chefi.tap()

        let decline = app.buttons["consent-decline"]
        XCTAssertTrue(decline.waitForExistence(timeout: 10), "Keine Frage zur Stimme vor der ersten Ansage")
        XCTAssertTrue(app.staticTexts["Soll nomi mit eigener Stimme sprechen?"].exists)
        sleep(1)
        snapshot(app, "133-consent-voice")
        decline.tap()
        XCTAssertTrue(app.staticTexts["SCHRITT 1 VON 1"].waitForExistence(timeout: 5), "„weiter“ geht nach der Frage nicht weiter")

        // Zweite Ansage: nicht mehr fragen. Erst warten, bis die erste Antwort (Gerätestimme) durch ist
        let gone = NSPredicate(format: "exists == false")
        let reply = app.descendants(matching: .any)["voice-reply"]
        XCTAssertEqual(XCTWaiter.wait(for: [expectation(for: gone, evaluatedWith: reply)], timeout: 30), .completed)
        chefi.tap()
        XCTAssertTrue(app.staticTexts["VORBEREITUNG"].waitForExistence(timeout: 10), "„zurück“ kommt nicht an")
        XCTAssertFalse(app.buttons["consent-decline"].waitForExistence(timeout: 2), "Nach „iPhone-Stimme“ fragt nomi erneut")
    }

    @MainActor
    private func waitFor(_ element: XCUIElement, value: String) -> Bool {
        let done = expectation(for: NSPredicate(format: "value == %@", value), evaluatedWith: element)
        return XCTWaiter.wait(for: [done], timeout: 5) == .completed
    }
}
