import XCTest

final class ShoppingFlowTests: NomiUITestCase {
    @MainActor
    func testShoppingListFromRecipeWithLivePartner() async throws {
        let app = try launchWithNewHousehold()

        // Einladungscode für die zweite Person merken
        let codeText = inviteCodeText(app)
        XCTAssertTrue(codeText.waitForExistence(timeout: 10))
        let inviteCode = codeText.label

        createRecipe(app, title: "Halloumi-Tacos", ingredients: "250 g Halloumi\n8 kleine Tortillas\n2 EL Olivenöl\nSalz")

        // Aus dem Rezept auf die Liste – Gewürze & Öle sind abgewählt
        app.buttons.containing(NSPredicate(format: "label CONTAINS %@", "Halloumi-Tacos")).firstMatch.tap()
        app.buttons["Einkaufen"].tap()
        XCTAssertTrue(app.staticTexts["Gewürze & Öle sind abgewählt – die habt ihr meist schon."].waitForExistence(timeout: 15))
        snapshot(app, "30-add-to-list")
        app.buttons["2 Zutaten hinzufügen"].tap()

        // Einkaufsliste nach Abteilungen
        app.tab("Einkauf").tap()
        XCTAssertTrue(app.buttons["item-Halloumi"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["item-kleine Tortillas"].exists)
        XCTAssertTrue(app.staticTexts["KÜHLREGAL"].exists)
        XCTAssertTrue(app.staticTexts["BACKWAREN"].exists)
        XCTAssertFalse(app.buttons["item-Olivenöl"].exists)

        // Freitext, und Zusammenführen: noch einmal Halloumi → 500 g statt zweiter Zeile
        let field = app.textFields["Was fehlt? z. B. 2 l Milch"]
        field.tap()
        field.typeText("2 l Milch\n")
        field.typeText("250 g Halloumi\n")
        XCTAssertTrue(app.buttons["item-Milch"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["item-Halloumi"].label.contains("500 g"), "Halloumi wurde nicht zusammengeführt: \(app.buttons["item-Halloumi"].label)")

        // Abhaken
        app.buttons["item-Milch"].tap()
        // „Erledigt“ ist zugeklappt: Milch verschwindet aus der Liste
        let cart = app.buttons["cart-toggle"]
        XCTAssertTrue(cart.waitForExistence(timeout: 3))
        XCTAssertTrue(cart.label.contains("ERLEDIGT · 1"), cart.label)
        XCTAssertEqual(cart.value as? String, "zugeklappt")
        XCTAssertFalse(app.buttons["item-Milch"].exists)
        snapshot(app, "31-shopping-list")
        cart.tap()
        XCTAssertTrue(app.buttons["item-Milch"].waitForExistence(timeout: 3))
        snapshot(app, "31b-cart-open")

        // Zweite Person, live: tritt bei, fügt hinzu, hakt ab, löscht
        let sam = try await apiSignIn(email: "sam-\(run)@nomi.test")
        let household = try await api("POST", "/rest/v1/rpc/join_household", body: ["code": inviteCode, "display_name": "Sam"], as: sam)
        let householdId = try XCTUnwrap(household["id"] as? String)

        let kaffee = try await api("POST", "/rest/v1/shopping_items", body: [
            "household_id": householdId, "name": "Kaffee", "aisle": "getraenke",
        ], as: sam)
        XCTAssertTrue(app.buttons["item-Kaffee"].waitForExistence(timeout: 10), "Eintrag der anderen Person kommt nicht live an")
        // Beitritt kommt ebenfalls live an: Einladungskarte im Heute-Tab ist weg
        app.tab("Heute").tap()
        let invite = app.staticTexts["EINLADUNGSCODE"]
        await fulfillment(of: [expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: invite)], timeout: 10)
        app.tab("Einkauf").tap()

        let tortillas = try await api("GET", "/rest/v1/shopping_items?name=eq.kleine%20Tortillas&select=id", as: sam)
        let samRow = try await api("GET", "/rest/v1/household_members?display_name=eq.Sam&select=user_id", as: sam)
        let samId = try XCTUnwrap(samRow["user_id"] as? String)
        try await api("PATCH", "/rest/v1/shopping_items?id=eq.\(try XCTUnwrap(tortillas["id"] as? String))",
                      body: ["checked": true, "checked_by": samId], as: sam)
        XCTAssertTrue(app.descendants(matching: .any)["abgehakt von Sam"].waitForExistence(timeout: 10), "Abhaken der anderen Person kommt nicht live an")
        XCTAssertTrue(app.buttons["cart-toggle"].label.contains("ERLEDIGT · 2"))
        snapshot(app, "32-live-partner")

        try await api("DELETE", "/rest/v1/shopping_items?id=eq.\(try XCTUnwrap(kaffee["id"] as? String))", as: sam)
        let gone = NSPredicate(format: "exists == false")
        await fulfillment(of: [expectation(for: gone, evaluatedWith: app.buttons["item-Kaffee"])], timeout: 10)

        // Erledigte entfernen
        app.buttons["Leeren"].tap()
        let cartGone = expectation(for: gone, evaluatedWith: app.buttons["item-Milch"])
        await fulfillment(of: [cartGone], timeout: 5)
    }

    @MainActor
    func testCartHasRoomAtEndOfLongList() async throws {
        // Prüft den Abstand zur Tab-Leiste unten – die gibt es auf dem iPad nicht
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad, "Keine Tab-Leiste unten auf dem iPad")
        let app = try launchWithNewHousehold()
        let codeText = inviteCodeText(app)
        XCTAssertTrue(codeText.waitForExistence(timeout: 10))

        // Lange Liste über die zweite Person, ein Eintrag schon erledigt
        let sam = try await apiSignIn(email: "sam-\(run)@nomi.test")
        let household = try await api("POST", "/rest/v1/rpc/join_household", body: ["code": codeText.label, "display_name": "Sam"], as: sam)
        let householdId = try XCTUnwrap(household["id"] as? String)
        let names = ["Äpfel", "Bananen", "Brot", "Butter", "Eier", "Gurke", "Joghurt", "Kaffee", "Käse", "Milch",
                     "Nudeln", "Paprika", "Reis", "Salat", "Tomaten", "Zwiebeln"]
        for name in names {
            _ = try await api("POST", "/rest/v1/shopping_items", body: [
                "household_id": householdId, "name": name, "aisle": "sonstiges", "checked": name == "Milch",
            ], as: sam)
        }

        app.tab("Einkauf").tap()
        XCTAssertTrue(app.buttons["item-Äpfel"].waitForExistence(timeout: 10))
        // Ganz nach unten scrollen; vorher legt die Liste „Erledigt“ noch gar nicht an
        for _ in 0..<3 { app.swipeUp() }
        try await Task.sleep(for: .seconds(1))
        let cart = app.buttons["cart-toggle"]
        XCTAssertTrue(cart.waitForExistence(timeout: 5))
        snapshot(app, "31c-cart-closed-bottom")

        let gap = app.tabBars.firstMatch.frame.minY - cart.frame.maxY
        XCTAssertGreaterThanOrEqual(gap, 40, "„Erledigt“ klebt an der Tab-Leiste (Abstand \(gap) pt)")
    }

    @MainActor
    func testLiveShoppingWithPartner() async throws {
        let app = try launchWithNewHousehold()
        let codeText = inviteCodeText(app)
        XCTAssertTrue(codeText.waitForExistence(timeout: 10))

        let sam = try await apiSignIn(email: "sam-\(run)@nomi.test")
        let household = try await api("POST", "/rest/v1/rpc/join_household", body: ["code": codeText.label, "display_name": "Sam"], as: sam)
        let householdId = try XCTUnwrap(household["id"] as? String)
        var ids: [String: String] = [:]
        for (name, aisle) in [("Bananen", "obst_gemuese"), ("Äpfel", "obst_gemuese"), ("Brot", "backwaren"),
                              ("Milch", "kuehlregal"), ("Joghurt", "kuehlregal")] {
            let row = try await api("POST", "/rest/v1/shopping_items", body: ["household_id": householdId, "name": name, "aisle": aisle], as: sam)
            ids[name] = row["id"] as? String
        }
        let samRow = try await api("GET", "/rest/v1/household_members?display_name=eq.Sam&select=user_id", as: sam)
        let samId = try XCTUnwrap(samRow["user_id"] as? String)

        app.tab("Einkauf").tap()
        let start = app.buttons["live-start"]
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        snapshot(app, "36-live-start")
        start.tap()

        // Erste Abteilung, Fortschritt im Kopf
        XCTAssertTrue(app.staticTexts["Obst & Gemüse"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["live-progress"].label.contains("0 VON 5"), app.staticTexts["live-progress"].label)
        snapshot(app, "37-live-first-aisle")

        // Letztes Offene der Abteilung abhaken → weiter zur nächsten
        app.buttons["live-item-Bananen"].tap()
        app.buttons["live-item-Äpfel"].tap()
        XCTAssertTrue(app.staticTexts["Backwaren"].waitForExistence(timeout: 5), "Nicht zur nächsten Abteilung gesprungen")

        // Sam hakt im Kühlregal ab und kommt live an
        app.buttons["live-next"].tap()
        XCTAssertTrue(app.staticTexts["Kühlregal"].waitForExistence(timeout: 5))
        try await api("PATCH", "/rest/v1/shopping_items?id=eq.\(try XCTUnwrap(ids["Milch"]))",
                      body: ["checked": true, "checked_by": samId], as: sam)
        let milk = app.buttons["live-item-Milch"]
        await fulfillment(of: [expectation(for: NSPredicate(format: "value == 'erledigt'"), evaluatedWith: milk)], timeout: 6)
        XCTAssertTrue(app.descendants(matching: .any)["abgehakt von Sam"].exists)
        XCTAssertTrue(app.staticTexts["live-progress"].label.contains("3 VON 5"), app.staticTexts["live-progress"].label)
        snapshot(app, "38-live-partner")

        // Auge: Erledigtes ausblenden – Milch verschwindet, sobald sie nicht mehr aufleuchtet
        let eye = app.buttons["live-toggle-cart"]
        XCTAssertEqual(eye.label, "Erledigtes ausblenden")
        eye.tap()
        let gone = NSPredicate(format: "exists == false")
        await fulfillment(of: [expectation(for: gone, evaluatedWith: milk)], timeout: 8)
        XCTAssertTrue(app.buttons["live-item-Joghurt"].exists)
        XCTAssertEqual(eye.label, "Erledigtes einblenden")
        snapshot(app, "38b-live-cart-hidden")
        eye.tap()
        XCTAssertTrue(milk.waitForExistence(timeout: 3))
        eye.tap() // für den Rest wieder ausgeblendet: Abgehaktes verschwindet beim Tippen

        // Rest abhaken → alles erledigt
        app.buttons["live-item-Joghurt"].tap()
        await fulfillment(of: [expectation(for: gone, evaluatedWith: app.buttons["live-item-Joghurt"])], timeout: 3)
        XCTAssertTrue(app.staticTexts["Alles aus dieser Abteilung ist erledigt."].waitForExistence(timeout: 3))
        app.buttons["live-prev"].tap()
        XCTAssertTrue(app.staticTexts["Backwaren"].waitForExistence(timeout: 5))
        app.buttons["live-item-Brot"].tap()
        XCTAssertTrue(app.staticTexts["Alles erledigt!"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["5 Dinge, Sam hat 1 davon geholt."].exists)
        snapshot(app, "39-live-done")

        // Liste leeren und zurück
        app.buttons["live-finish-clear"].tap()
        XCTAssertTrue(app.staticTexts["Einkauf"].firstMatch.waitForExistence(timeout: 5))
        await fulfillment(of: [expectation(for: gone, evaluatedWith: app.buttons["item-Brot"])], timeout: 5)
        let left = try await apiList("/rest/v1/shopping_items?household_id=eq.\(householdId)&select=id", as: sam)
        XCTAssertTrue(left.isEmpty, "Liste wurde nicht geleert")
    }

    @MainActor
    func testLiveShoppingMoveAndMappings() async throws {
        let app = try launchWithNewHousehold()
        let codeText = inviteCodeText(app)
        XCTAssertTrue(codeText.waitForExistence(timeout: 10))
        let sam = try await apiSignIn(email: "sam-\(run)@nomi.test")
        let household = try await api("POST", "/rest/v1/rpc/join_household", body: ["code": codeText.label, "display_name": "Sam"], as: sam)
        let householdId = try XCTUnwrap(household["id"] as? String)
        // Vesper Käse falsch einsortiert, Kaffee schon erledigt
        for (name, aisle, checked) in [("Bananen", "obst_gemuese", false), ("Vesper Käse", "obst_gemuese", false), ("Kaffee", "getraenke", true)] {
            _ = try await api("POST", "/rest/v1/shopping_items", body: ["household_id": householdId, "name": name, "aisle": aisle, "checked": checked], as: sam)
        }

        app.tab("Einkauf").tap()
        let start = app.buttons["live-start"]
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        start.tap()

        // Nur Abteilungen mit Offenem: Getränke (nur Kaffee, schon erledigt) fehlt
        XCTAssertTrue(app.staticTexts["Obst & Gemüse"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Abteilung 1 von 1"].exists || app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'Abteilung 1 von 1'")).firstMatch.exists)
        XCTAssertTrue(app.staticTexts["live-progress"].label.contains("0 VON 2"), app.staticTexts["live-progress"].label)

        // Halten → Kategorien als Chips, ohne abzuhaken
        let cheese = app.buttons["live-item-Vesper Käse"]
        cheese.press(forDuration: 1.0)
        XCTAssertTrue(app.staticTexts["In welche Abteilung?"].waitForExistence(timeout: 5))
        XCTAssertEqual(cheese.value as? String, "offen", "Halten hat abgehakt")
        snapshot(app, "40-live-category-picker")
        app.buttons["Kühlregal"].tap()

        // Hinweis, dann hinspringen
        let jump = app.buttons["live-moved-jump"]
        XCTAssertTrue(jump.waitForExistence(timeout: 5))
        snapshot(app, "41-live-moved")
        jump.tap()
        XCTAssertTrue(app.staticTexts["Kühlregal"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["live-item-Vesper Käse"].exists)
        app.buttons["live-close"].tap()

        // Zahnrad → Zuordnungen: Vesper Käse ist gemerkt
        app.buttons["Einstellungen fürs Einkaufen"].tap()
        app.buttons["settings-mappings"].tap()
        let mapping = app.buttons["mapping-Vesper Käse"]
        XCTAssertTrue(mapping.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["KÜHLREGAL"].exists)
        snapshot(app, "42-mappings")

        // Vorab anlegen: Laugenbrezel → Backwaren
        app.buttons["mapping-add"].tap()
        app.alerts.textFields.firstMatch.typeText("Laugenbrezel")
        app.alerts.buttons["Sichern"].tap()
        XCTAssertTrue(app.staticTexts["In welche Abteilung?"].waitForExistence(timeout: 5))
        app.buttons["Backwaren"].tap()
        XCTAssertTrue(app.buttons["mapping-Laugenbrezel"].waitForExistence(timeout: 5))

        // Vergessen per Wischen
        mapping.swipeLeft()
        app.buttons["Vergessen"].tap()
        let gone = NSPredicate(format: "exists == false")
        await fulfillment(of: [expectation(for: gone, evaluatedWith: mapping)], timeout: 5)

        let prefs = try await apiList("/rest/v1/aisle_preferences?household_id=eq.\(householdId)&select=name_key,aisle", as: sam)
        XCTAssertEqual(prefs.count, 1)
        XCTAssertEqual(prefs.first?["name_key"] as? String, "laugenbrezel")
        XCTAssertEqual(prefs.first?["aisle"] as? String, "backwaren")
    }

    @MainActor
    func testDoneItemComesBackInsteadOfDuplicate() async throws {
        let app = try launchWithNewHousehold()
        app.tab("Einkauf").tap()
        let field = app.textFields["Was fehlt? z. B. 2 l Milch"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("1 l Milch\n")
        let milk = app.buttons["item-Milch"]
        XCTAssertTrue(milk.waitForExistence(timeout: 5))
        milk.tap()
        let cart = app.buttons["cart-toggle"]
        XCTAssertTrue(cart.waitForExistence(timeout: 3))
        XCTAssertTrue(cart.label.contains("ERLEDIGT · 1"), cart.label)

        // Noch mal Milch: kommt aus „Erledigt“ zurück, mit der neuen Menge, kein zweiter Eintrag
        field.tap()
        field.typeText("2 l Milch\n")
        await fulfillment(of: [expectation(for: NSPredicate(format: "value == 'offen'"), evaluatedWith: milk)], timeout: 5)
        XCTAssertTrue(milk.label.contains("2 l"), milk.label)
        await fulfillment(of: [expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: cart)], timeout: 5)
        XCTAssertEqual(app.buttons.matching(identifier: "item-Milch").count, 1)
        snapshot(app, "43-done-item-reopened")

        // Zusammengezählt: klein darunter, wie die Positionen waren
        field.tap()
        field.typeText("500 ml Milch\n")
        await fulfillment(of: [expectation(for: NSPredicate(format: "label CONTAINS '2,5 l'"), evaluatedWith: milk)], timeout: 5)
        XCTAssertTrue(milk.label.replacingOccurrences(of: "\u{00A0}", with: " ").contains("2 l + 500 ml"), milk.label)
        field.typeText("2 Knoblauchzehen\n")
        field.typeText("1 Zehe Knoblauch\n")
        let garlic = app.buttons["item-Knoblauch"]
        XCTAssertTrue(garlic.waitForExistence(timeout: 5))
        let partsShown = NSPredicate { _, _ in
            garlic.label.replacingOccurrences(of: "\u{00A0}", with: " ").contains("2 Knoblauchzehen + 1 Zehe Knoblauch")
        }
        await fulfillment(of: [expectation(for: partsShown, evaluatedWith: garlic)], timeout: 5)
        XCTAssertTrue(garlic.label.contains("3 Zehen"), garlic.label)
        snapshot(app, "43b-parts")
    }

    @MainActor
    func testAutocompleteKeepsAmount() throws {
        let app = try launchWithNewHousehold()
        createRecipe(app, title: "Tomatensuppe", ingredients: "1 Dose San-Marzano-Tomaten\n1 Zwiebel")
        app.tab("Einkauf").tap()

        // Menge tippen, Name aus den Vorschlägen – auch Zutaten aus euren Rezepten
        let field = app.textFields["Was fehlt? z. B. 2 l Milch"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("2 Dosen San")
        let fromRecipe = app.buttons["Vorschlag: 2 Dosen San-Marzano-Tomaten"]
        XCTAssertTrue(fromRecipe.waitForExistence(timeout: 3))
        snapshot(app, "33-autocomplete")
        fromRecipe.tap()
        XCTAssertTrue(app.buttons["item-San-Marzano-Tomaten"].waitForExistence(timeout: 5))
        XCTAssertEqual(field.value as? String, "Was fehlt? z. B. 2 l Milch", "Feld wurde nach dem Vorschlag nicht geleert")

        // Grundwortschatz, Umlaute egal
        field.typeText("1 l hafe")
        let oat = app.buttons["Vorschlag: 1 l Hafermilch"]
        XCTAssertTrue(oat.waitForExistence(timeout: 3))
        oat.tap()
        XCTAssertTrue(app.buttons["item-Hafermilch"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["item-Hafermilch"].label.contains("1 l"))
    }

    @MainActor
    func testDragItemToAnotherAisleIsRemembered() throws {
        // Ziehen zwischen Abteilungen gibt es nur in der Liste (iPhone); das iPad nutzt das Menü beim Halten
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad, "Auf dem iPad: Abteilung über das Menü, siehe testStoresWithOwnOrderAndCategories")
        let app = try launchWithNewHousehold()
        app.tab("Einkauf").tap()
        let field = app.textFields["Was fehlt? z. B. 2 l Milch"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("Kombucha\n")
        field.typeText("Milch\n")
        field.typeText("Bananen\n")
        app.staticTexts["Einkauf"].firstMatch.tap() // Tastatur weg
        let kombucha = app.buttons["item-Kombucha"]
        XCTAssertTrue(kombucha.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["SONSTIGES"].exists)

        // Halten und auf die Milch ziehen → Kühlregal
        // Langsam ziehen: Wer zu schnell ist, bekommt im Simulator nur das Halte-Menü
        kombucha.press(forDuration: 0.8, thenDragTo: app.buttons["item-Milch"], withVelocity: .slow, thenHoldForDuration: 0.5)
        let gone = NSPredicate(format: "exists == false")
        if XCTWaiter.wait(for: [expectation(for: gone, evaluatedWith: app.staticTexts["SONSTIGES"])], timeout: 5) != .completed {
            snapshot(app, "fail-drag")
            XCTFail("Kombucha wurde nicht verschoben")
        }
        snapshot(app, "34-dragged-aisle")

        // Leere Abteilungen per Wischen nach rechts
        app.buttons["item-Bananen"].swipeRight()
        XCTAssertTrue(app.buttons["Abteilung"].waitForExistence(timeout: 3))
        snapshot(app, "34b-swipe-aisle")
        app.buttons["Abteilung"].tap()
        app.buttons["Getränke"].tap()
        XCTAssertTrue(app.staticTexts["GETRÄNKE"].waitForExistence(timeout: 5))
        snapshot(app, "35-aisle-dialog-done")

        // Gemerkt: neu eingetippte Kombucha landet gleich im Kühlregal
        kombucha.swipeLeft()
        app.buttons["Löschen"].tap()
        XCTAssertTrue(XCTWaiter.wait(for: [expectation(for: gone, evaluatedWith: kombucha)], timeout: 5) == .completed)
        field.tap()
        field.typeText("Kombucha\n")
        XCTAssertTrue(kombucha.waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["SONSTIGES"].exists, "Abteilung wurde nicht gemerkt")
    }

    @MainActor
    func testStoresWithOwnOrderAndCategories() throws {
        let app = try launchWithNewHousehold()
        app.tab("Einkauf").tap()
        let field = app.textFields["Was fehlt? z. B. 2 l Milch"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("Bananen\n")
        field.typeText("Milch\n")
        field.typeText("Orangensaft\n")
        XCTAssertTrue(app.buttons["item-Orangensaft"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Sortiert für")).firstMatch.exists)

        // Zahnrad → Supermarkt anlegen
        app.buttons["Einstellungen fürs Einkaufen"].tap()
        app.buttons["Supermarkt hinzufügen"].tap()
        app.alerts.textFields.firstMatch.typeText("Rewe")
        app.alerts.buttons["Sichern"].tap()
        let rewe = app.collectionViews.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Rewe")).firstMatch
        XCTAssertTrue(rewe.waitForExistence(timeout: 5))
        snapshot(app, "36-shopping-settings")

        // Reihenfolge: Getränke am Griff ganz nach oben ziehen
        rewe.tap()
        let drinks = app.cells.containing(.staticText, identifier: "Getränke").firstMatch
        let first = app.cells.containing(.staticText, identifier: "Obst & Gemüse").firstMatch
        XCTAssertTrue(drinks.waitForExistence(timeout: 5))
        drinks.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5))
            .press(forDuration: 0.5, thenDragTo: first.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.2)), withVelocity: .slow, thenHoldForDuration: 0.5)
        XCTAssertLessThan(drinks.frame.minY, first.frame.minY, "Getränke steht nicht oben")
        snapshot(app, "37-store-order")
        app.navigationBars.buttons.element(boundBy: 0).tap()

        // Kategorien: eigene anlegen, feste umbenennen
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Kategorien bearbeiten")).firstMatch.tap()
        app.buttons["Kategorie hinzufügen"].tap()
        app.alerts.textFields.firstMatch.typeText("Bio-Ecke")
        app.alerts.buttons["Sichern"].tap()
        XCTAssertTrue(app.staticTexts["Bio-Ecke"].waitForExistence(timeout: 5))
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Kühlregal")).firstMatch.tap()
        let nameField = app.alerts.textFields.firstMatch
        // Alten Namen löschen (Cursor steht am Ende)
        nameField.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: "Kühlregal".count) + "Kühltheke")
        app.alerts.buttons["Sichern"].tap()
        XCTAssertTrue(app.staticTexts["Kühltheke"].waitForExistence(timeout: 5))
        snapshot(app, "38-categories")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.navigationBars.buttons["Fertig"].firstMatch.tap()

        // Liste in Rewe-Reihenfolge, mit neuem Namen
        let picker = app.buttons["Sortiert für Rewe"]
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        let drinksHeader = app.staticTexts["GETRÄNKE"]
        XCTAssertTrue(drinksHeader.waitForExistence(timeout: 5))
        XCTAssertLessThan(drinksHeader.frame.minY, app.staticTexts["OBST & GEMÜSE"].frame.minY)
        XCTAssertTrue(app.staticTexts["KÜHLTHEKE"].exists)

        // In die eigene Kategorie legen
        chooseAisle(app, item: app.buttons["item-Milch"])
        app.buttons["Bio-Ecke"].tap()
        XCTAssertTrue(app.staticTexts["BIO-ECKE"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["KÜHLTHEKE"].exists)
        snapshot(app, "39-list-by-store")
    }

    @MainActor
    func testDragPlanEntryToAnotherDay() throws {
        let app = try launchWithNewHousehold()
        createRecipe(app, title: "Linsensuppe", ingredients: "200 g rote Linsen")

        app.tab("Woche").tap()
        // Montag planen
        let planMonday = app.buttons["Gericht für Montag planen"]
        XCTAssertTrue(planMonday.waitForExistence(timeout: 5))
        planMonday.tap()
        let pick = app.collectionViews.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Linsensuppe")).firstMatch
        XCTAssertTrue(pick.waitForExistence(timeout: 5))
        pick.tap()

        let entry = app.buttons["plan-Linsensuppe"]
        XCTAssertTrue(entry.waitForExistence(timeout: 5))
        func header(_ weekday: String) -> XCUIElement {
            app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", weekday + ",")).firstMatch
        }
        // iPad quer: Tage als Spalten nebeneinander (Board), sonst untereinander
        let board = app.windows.firstMatch.frame.width >= 1100
        func isOn(_ day: String, before next: String) -> Bool {
            board
                ? entry.frame.midX > header(day).frame.minX && entry.frame.midX < header(next).frame.minX
                : entry.frame.minY > header(day).frame.minY && entry.frame.minY < header(next).frame.minY
        }
        XCTAssertTrue(isOn("Montag", before: "Dienstag"))

        // Halten und auf den Mittwoch ziehen
        entry.press(forDuration: 0.8, thenDragTo: header("Mittwoch"), withVelocity: .slow, thenHoldForDuration: 0.5)
        let onWednesday = NSPredicate { _, _ in isOn("Mittwoch", before: "Donnerstag") }
        if XCTWaiter.wait(for: [expectation(for: onWednesday, evaluatedWith: entry)], timeout: 5) != .completed {
            snapshot(app, "fail-plan-drag")
            XCTFail("Eintrag wurde nicht auf den Mittwoch verschoben")
        }
        snapshot(app, "44-week-dragged")

        // Bleibt nach dem Neuladen dort (gespeichert)
        app.buttons["Nächste Woche"].tap()
        let back = app.buttons["Zur aktuellen Woche"]
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        sleep(1) // Der Knopf kommt animiert herein; ein früher Tipp geht ins Leere
        back.tap()
        XCTAssertTrue(entry.waitForExistence(timeout: 5))
        XCTAssertTrue(isOn("Mittwoch", before: "Donnerstag"))

        // Wischen: nach links die nächste Woche, nach rechts zurück
        swipeWeek(app, toNext: true)
        XCTAssertTrue(app.staticTexts["Nächste Woche"].waitForExistence(timeout: 3), "Wischen nach links blättert nicht weiter")
        XCTAssertFalse(entry.exists)
        snapshot(app, "45-week-swiped")
        swipeWeek(app, toNext: false)
        XCTAssertTrue(app.staticTexts["Diese Woche"].waitForExistence(timeout: 3), "Wischen nach rechts blättert nicht zurück")
        XCTAssertTrue(entry.waitForExistence(timeout: 5))
    }

    @MainActor
    func testWeekPlanAndShoppingForTheWeek() async throws {
        let app = try launchWithNewHousehold()
        createRecipe(app, title: "Shakshuka", ingredients: "6 Eier\n1 Dose Tomaten\n1 Paprika")

        app.tab("Woche").tap()
        if !app.staticTexts["Diese Woche"].waitForExistence(timeout: 5) {
            snapshot(app, "fail-week")
            XCTFail("Wochenplan nicht sichtbar: \(app.staticTexts.allElementsBoundByIndex.prefix(12).map(\.label))")
            return
        }
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Gericht für")).firstMatch.tap()
        // Auf die Liste im Sheet beschränken – die Rezept-Kachel im (verborgenen) Rezepte-Tab ist auch ein Button
        let pick = app.collectionViews.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Shakshuka")).firstMatch
        XCTAssertTrue(pick.waitForExistence(timeout: 5))
        snapshot(app, "41-recipe-picker")
        pick.tap()

        XCTAssertTrue(app.buttons.containing(NSPredicate(format: "label CONTAINS %@", "FÜR ZWEI")).firstMatch.waitForExistence(timeout: 5))
        snapshot(app, "40-week")

        // Nächste Woche ist leer, zurück zur aktuellen
        app.buttons["Nächste Woche"].tap()
        XCTAssertTrue(app.staticTexts["Nächste Woche"].waitForExistence(timeout: 3))
        snapshot(app, "43-next-week")
        XCTAssertFalse(app.buttons["Zutaten der Woche einkaufen"].exists)
        app.buttons["Zur aktuellen Woche"].tap()

        let shopWeek = app.buttons["Zutaten der Woche einkaufen"]
        XCTAssertTrue(shopWeek.waitForExistence(timeout: 5))
        while !shopWeek.isHittable { app.swipeUp() }
        snapshot(app, "42-week-scrolled")
        shopWeek.tap()
        app.buttons["3 Zutaten hinzufügen"].tap()

        app.tab("Einkauf").tap()
        XCTAssertTrue(app.buttons["item-Eier"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["item-Tomaten"].exists)
        XCTAssertTrue(app.buttons["item-Paprika"].exists)
    }
}
