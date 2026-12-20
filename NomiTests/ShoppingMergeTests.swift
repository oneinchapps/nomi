import Foundation
import Testing
@testable import nomi

struct ShoppingMergeTests {
    let household = UUID()
    let recipeA = UUID()
    let recipeB = UUID()

    func item(_ name: String, _ quantity: Double? = nil, _ unit: String? = nil, checked: Bool = false, recipe: UUID? = nil) -> ShoppingItem {
        ShoppingItem(householdId: household, name: name, quantity: quantity, unit: unit, aisle: Aisle.guess(for: name), checked: checked, recipeId: recipe)
    }

    func ingredient(_ name: String, _ quantity: Double? = nil, _ unit: String? = nil) -> Ingredient {
        Ingredient(name: name, quantity: quantity, unit: unit)
    }

    @Test func addsUpSameNameAndUnit() {
        let existing = [item("Mehl", 200, "g", recipe: recipeA)]
        let result = ShoppingMerge.merge([ingredient("mehl", 300, "g")], recipeId: recipeA, into: existing, householdId: household)
        #expect(result.inserts.isEmpty)
        #expect(result.updates.count == 1)
        #expect(result.updates[0].quantity == 500)
        #expect(result.updates[0].id == existing[0].id)
        #expect(result.updates[0].recipeId == recipeA)
    }

    @Test func convertsKilogramsAndShowsThemNicely() {
        let existing = [item("Kartoffeln", 500, "g")]
        let result = ShoppingMerge.merge([ingredient("Kartoffeln", 1, "kg")], recipeId: nil, into: existing, householdId: household)
        #expect(result.updates.first?.quantity == 1500)
        #expect(result.updates.first?.unit == "g")
        #expect(result.updates.first?.amountText == "1,5 kg")
    }

    @Test func keepsDifferentUnitsApart() {
        let existing = [item("Olivenöl", 2, "EL")]
        let result = ShoppingMerge.merge([ingredient("Olivenöl", 100, "ml")], recipeId: nil, into: existing, householdId: household)
        #expect(result.updates.isEmpty)
        #expect(result.inserts.count == 1)
    }

    @Test func entryWithoutQuantityMatchesEverything() {
        // „Salz“ steht schon drauf → „1 TL Salz“ ergänzt die Menge statt eine zweite Zeile anzulegen
        let existing = [item("Salz")]
        let result = ShoppingMerge.merge([ingredient("Salz", 1, "TL")], recipeId: nil, into: existing, householdId: household)
        #expect(result.inserts.isEmpty)
        #expect(result.updates.first?.amountText == "1 TL")

        // Umgekehrt: „Salz“ ohne Menge zu „1 TL Salz“ ändert nichts
        let again = ShoppingMerge.merge([ingredient("Salz")], recipeId: nil, into: [item("Salz", 1, "TL")], householdId: household)
        #expect(again == ShoppingMerge.Result())
    }

    @Test func reopensDoneItemInsteadOfDuplicating() {
        var milk = item("Milch", 1, "l", checked: true)
        milk.checkedBy = UUID()
        let result = ShoppingMerge.merge([ingredient("milch", 2, "l"), ingredient("Milch", 500, "ml")], recipeId: recipeA, into: [milk], householdId: household)
        #expect(result.inserts.isEmpty)
        #expect(result.updates.count == 1)
        let reopened = result.updates[0]
        #expect(reopened.id == milk.id)
        #expect(!reopened.checked && reopened.checkedBy == nil)
        // Alte Menge war schon gekauft: zählt nur das Neue, im selben Schwung wird weiter zusammengeführt
        #expect(reopened.quantity == 2500 && reopened.unit == "ml")
    }

    @Test func openItemGoesBeforeDoneOne() {
        let existing = [item("Milch", 1, "l", checked: true), item("Milch", 1, "l")]
        let result = ShoppingMerge.merge([ingredient("Milch", 1, "l")], recipeId: nil, into: existing, householdId: household)
        #expect(result.updates.count == 1)
        #expect(result.updates[0].id == existing[1].id)
        #expect(result.updates[0].quantity == 2000)
    }

    @Test func mergesWithinOneBatch() {
        // Wochen-Einkauf: zwei Rezepte brauchen Zwiebeln
        let result = ShoppingMerge.merge(
            [ingredient("Zwiebeln", 2), ingredient("Knoblauch", 1, "Zehe"), ingredient("Zwiebeln", 1), ingredient("Knoblauch", 2, "Zehe")],
            recipeId: nil, into: [], householdId: household
        )
        #expect(result.updates.isEmpty)
        #expect(result.inserts.map(\.name) == ["Zwiebeln", "Knoblauch"])
        #expect(result.inserts.map(\.quantity) == [3, 3])
    }

    @Test func mixedRecipesLoseTheirRecipeReference() {
        let existing = [item("Zitrone", 1, recipe: recipeA)]
        let result = ShoppingMerge.merge([ingredient("Zitrone", 1)], recipeId: recipeB, into: existing, householdId: household)
        #expect(result.updates.first?.recipeId == nil)
    }

    @Test func usesIngredientAisleOrGuesses() {
        var withAisle = ingredient("Halloumi", 250, "g")
        withAisle.aisle = .kuehlregal
        let result = ShoppingMerge.merge([withAisle, ingredient("Spaghetti", 500, "g")], recipeId: nil, into: [], householdId: household)
        #expect(result.inserts.map(\.aisle) == [.kuehlregal, .trockenwaren])
    }
}

struct PlanCalendarTests {
    func date(_ s: String) -> Date {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f.date(from: s)!
    }

    @Test func weekStartsOnMonday() {
        // Sonntag, 1. November 2026, spätabends
        let start = PlanCalendar.startOfWeek(containing: date("2026-11-01 23:30"))
        #expect(PlanCalendar.key(for: start) == "2026-10-26")
        #expect(PlanCalendar.days(ofWeekStarting: start).map(PlanCalendar.key) == [
            "2026-10-26", "2026-10-27", "2026-10-28", "2026-10-29", "2026-10-30", "2026-10-31", "2026-11-01",
        ])
        #expect(PlanCalendar.weekNumber(of: start) == 44)
    }

    /// Das iPad bleibt über Nacht offen: Sonntag → Montag zieht die aktuelle Woche mit
    @Test func newWeekFollowsWhenCurrentWeekWasShown() {
        let sunday = date("2026-11-01 12:00"), monday = date("2026-11-02 00:01")
        let shown = PlanCalendar.startOfWeek(containing: sunday)
        let week = PlanCalendar.weekToShow(shown: shown, previousToday: sunday, today: monday)
        #expect(PlanCalendar.key(for: week) == "2026-11-02")
    }

    @Test func browsedWeekStaysUnlessAwayLong() {
        let tuesday = date("2026-10-27 12:00"), wednesday = date("2026-10-28 00:01")
        let browsed = PlanCalendar.startOfWeek(containing: date("2026-11-04 12:00"))
        // Zur nächsten Woche geblättert: bleibt über den Tageswechsel und nach kurzer Pause
        #expect(PlanCalendar.weekToShow(shown: browsed, previousToday: tuesday, today: wednesday) == browsed)
        #expect(PlanCalendar.weekToShow(shown: browsed, previousToday: tuesday, today: tuesday, awayFor: 60) == browsed)
        // Nach zehn Minuten weg: wieder die aktuelle
        let back = PlanCalendar.weekToShow(shown: browsed, previousToday: tuesday, today: tuesday, awayFor: 600)
        #expect(PlanCalendar.key(for: back) == "2026-10-26")
    }
}

struct MenuStateTests {
    let session = UUID(), household = UUID()
    let alex = UUID(), sam = UUID()

    func card(_ course: String?, _ position: Int) -> SessionCandidate {
        SessionCandidate(id: UUID(), sessionId: session, recipeId: nil, aiRecipe: nil, reason: nil, course: course, position: position)
    }

    func like(_ card: SessionCandidate, by user: UUID, _ liked: Bool = true) -> SessionVote {
        SessionVote(candidateId: card.id, sessionId: session, householdId: household, userId: user, liked: liked)
    }

    @Test func decidesCoursesAndShrinksTheDeck() {
        let soup = card("Vorspeise", 0), salad = card("Vorspeise", 1)
        let roast = card("Hauptgang", 2), risotto = card("Hauptgang", 3)
        let state = MenuState(
            courses: ["Vorspeise", "Hauptgang"],
            candidates: [risotto, roast, salad, soup],
            votes: [like(soup, by: alex), like(soup, by: sam), like(roast, by: alex)],
            memberCount: 2
        )
        #expect(state.isMenu)
        #expect(state.decided["Vorspeise"]?.id == soup.id)
        #expect(state.decided["Hauptgang"] == nil)
        // Vorspeise ist entschieden → Salat fällt raus; Alex hat Braten schon bewertet
        #expect(state.deck(for: alex).map(\.id) == [risotto.id])
        #expect(state.deck(for: sam).map(\.id) == [roast.id, risotto.id])
        #expect(state.dishes.map(\.course) == ["Vorspeise"])
    }

    @Test func singleDishHasNoCourses() {
        let a = card(nil, 0)
        let state = MenuState(courses: [], candidates: [a], votes: [], memberCount: 2)
        #expect(!state.isMenu)
        #expect(state.decided.isEmpty)
        #expect(state.deck(for: alex).count == 1)
    }
}

struct AislePreferenceTests {
    @Test func householdAislesWinOverGuessing() {
        let preferences = [IngredientIdentity.key("hafermilch"): AislePreference(householdId: UUID(), nameKey: "hafermilch", aisle: .kuehlregal)]
        let ingredients = ShoppingMerge.applyPreferences(preferences, to: [Ingredient(name: "Hafermilch ", quantity: 1, unit: "l"), Ingredient(name: "Brot")])
        #expect(ingredients[0].aisle == .kuehlregal)
        #expect(ingredients[1].aisle == nil)
        let result = ShoppingMerge.merge(ingredients, recipeId: nil, into: [], householdId: UUID())
        #expect(result.inserts.first { $0.name.hasPrefix("Hafermilch") }?.aisle == .kuehlregal)
    }
}

struct AisleMoveTests {
    // Obst: 0 Bananen: 1 | Kühlregal: 2 Milch: 3 | Sonstiges: 4 Kombucha: 5
    let headers: [Int: Aisle] = [0: .obstGemuese, 2: .kuehlregal, 4: .sonstiges]

    @Test func takesHeaderAboveDropPoint() {
        // Kombucha unter die Milch
        #expect(CategoryMove.target(movingFrom: 5, to: 4, headers: headers) == .kuehlregal)
        // Bananen ganz ans Ende
        #expect(CategoryMove.target(movingFrom: 1, to: 6, headers: headers) == .sonstiges)
        // Milch direkt unter die Überschrift „Obst“
        #expect(CategoryMove.target(movingFrom: 3, to: 1, headers: headers) == .obstGemuese)
    }

    @Test func topOfListMeansFirstAisle() {
        #expect(CategoryMove.target(movingFrom: 5, to: 0, headers: headers) == .obstGemuese)
    }
}
