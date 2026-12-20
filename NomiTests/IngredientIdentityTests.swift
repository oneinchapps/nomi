import Foundation
import Testing
@testable import nomi

struct IngredientIdentityTests {
    @Test(arguments: [
        ("Zwiebeln", "Zwiebel"),
        ("Tomaten", "tomate"),
        ("Kartoffeln", "Kartoffel"),
        ("Eier", "Ei"),
        ("Wachteleier", "Wachtelei"),
        ("Äpfel", "Apfel"),
        ("Walnüsse", "Walnuss"),
        ("Walnuß", "Walnuss"),
        ("Pilze", "Pilz"),
        ("Chilis", "Chili"),
        ("Champignons", "Champignon"),
        ("Möhren", "Karotte"),
        ("Mohrrüben", "Möhre"),
        ("Porree", "Lauch"),
        ("Lauchzwiebeln", "Frühlingszwiebel"),
        ("Schlagsahne", "Sahne"),
        ("Paprikaschoten", "Paprika"),
        ("Crème fraîche", "Creme-Fraiche"),
        ("Zwiebel (gewürfelt)", "Zwiebeln"),
        ("frische Petersilie", "Petersilie"),
        ("glatte Petersilie, gehackt", "Petersilie"),
        ("Mehl (Type 405)", "Mehl"),
        ("natives Olivenöl extra", "Olivenöl"),
        ("Rote Zwiebeln", "Zwiebel (rot)"),
        ("Knoblauchzehen", "Knoblauch"),
        ("  Spaghetti ", "spaghetti"),
    ])
    func sameArticle(_ a: String, _ b: String) {
        #expect(IngredientIdentity.key(a) == IngredientIdentity.key(b), "\(a) ≠ \(b)")
    }

    @Test(arguments: [
        ("Rote Zwiebel", "Zwiebel"),
        ("getrocknete Tomaten", "Tomaten"),
        ("Zitronensaft", "Zitrone"),
        ("Eigelb", "Ei"),
        ("Olivenöl", "Öl"),
        ("Kirschtomaten", "Tomaten"),
        ("Reis", "Mais"),
        ("Butter", "Butterschmalz"),
    ])
    func differentArticles(_ a: String, _ b: String) {
        #expect(IngredientIdentity.key(a) != IngredientIdentity.key(b), "\(a) = \(b)")
    }

    @Test func unitInName() {
        #expect(IngredientIdentity.impliedUnit(in: "Knoblauchzehen")?.name == "Knoblauch")
        #expect(IngredientIdentity.impliedUnit(in: "Knoblauchzehe")?.unit == "Zehe")
        #expect(IngredientIdentity.impliedUnit(in: "Zehe") == nil)
        #expect(IngredientIdentity.impliedUnit(in: "Knoblauch") == nil)
    }
}

struct FuzzyShoppingMergeTests {
    let household = UUID()

    func item(_ name: String, _ quantity: Double? = nil, _ unit: String? = nil) -> ShoppingItem {
        ShoppingItem(householdId: household, name: name, quantity: quantity, unit: unit, aisle: Aisle.guess(for: name))
    }

    @Test func addsUpDifferentSpellings() {
        let existing = [item("Zwiebeln", 2), item("Möhren", 3), item("Petersilie", 1, "Bund")]
        let result = ShoppingMerge.merge(
            [
                Ingredient(name: "Zwiebel", quantity: 1, note: "gewürfelt"),
                Ingredient(name: "Karotten", quantity: 2),
                Ingredient(name: "frische Petersilie", quantity: 1, unit: "Bund"),
            ],
            recipeId: nil, into: existing, householdId: household
        )
        #expect(result.inserts.isEmpty)
        // Der Name auf der Liste bleibt, wie er war
        #expect(result.updates.map(\.name) == ["Zwiebeln", "Möhren", "Petersilie"])
        #expect(result.updates.map(\.quantity) == [3, 5, 2])
    }

    /// Unter dem Eintrag steht, wie die Positionen waren – in der Schreibweise aus dem Rezept
    @Test func remembersPartsWhenAddingUp() {
        let first = ShoppingMerge.merge([Ingredient(name: "Knoblauchzehen", quantity: 2)], recipeId: nil, into: [], householdId: household)
        let garlic = first.inserts[0]
        #expect(garlic.partsText == nil)
        let second = ShoppingMerge.merge([Ingredient(name: "Knoblauch", quantity: 1, unit: "Zehe")], recipeId: nil, into: [garlic], householdId: household)
        let merged = second.updates[0]
        #expect(merged.quantity == 3)
        #expect(merged.partsText?.replacingOccurrences(of: "\u{00A0}", with: " ") == "2 Knoblauchzehen + 1 Zehe Knoblauch")
        // Ein drittes Rezept hängt an
        let third = ShoppingMerge.merge([Ingredient(name: "Knoblauch", quantity: 0.5, unit: "Zehe")], recipeId: nil, into: [merged], householdId: household)
        #expect(third.updates[0].parts?.count == 3)
    }

    @Test func partsShowAmountsOnlyWhenNamesMatch() {
        let flour = ShoppingItem(householdId: household, name: "Mehl", quantity: 700, unit: "g", parts: [
            ShoppingPart(name: "Mehl", quantity: 0.5, unit: "kg"),
            ShoppingPart(name: "mehl", quantity: 200, unit: "g"),
        ])
        #expect(flour.partsText?.replacingOccurrences(of: "\u{00A0}", with: " ") == "500 g + 200 g")
        let salt = ShoppingItem(householdId: household, name: "Salz", quantity: 1, unit: "TL", parts: [
            ShoppingPart(name: "Salz"), ShoppingPart(name: "Meersalz", quantity: 1, unit: "TL"),
        ])
        #expect(salt.partsText?.replacingOccurrences(of: "\u{00A0}", with: " ") == "Salz + 1 TL Meersalz")
    }

    /// Alte Einträge ohne Positionen: ihr bisheriger Stand wird die erste
    @Test func oldItemsWithoutPartsStartWithTheirAmount() {
        let result = ShoppingMerge.merge([Ingredient(name: "Zwiebel", quantity: 1)], recipeId: nil, into: [item("Zwiebeln", 2)], householdId: household)
        #expect(result.updates[0].partsText?.replacingOccurrences(of: "\u{00A0}", with: " ") == "2 Zwiebeln + 1 Zwiebel")
    }

    /// Aus „Erledigt“ zurück: Das Gekaufte zählt nicht mehr, nur die neue Position
    @Test func reopenedItemStartsFreshParts() {
        var done = ShoppingItem(householdId: household, name: "Milch", quantity: 2, unit: "l", checked: true, parts: [
            ShoppingPart(name: "Milch", quantity: 1, unit: "l"), ShoppingPart(name: "Milch", quantity: 1, unit: "l"),
        ])
        done.checked = true
        let result = ShoppingMerge.merge([Ingredient(name: "Milch", quantity: 0.5, unit: "l")], recipeId: nil, into: [done], householdId: household)
        #expect(result.updates[0].parts?.count == 1)
        #expect(result.updates[0].partsText == nil)
    }

    @Test func pieceAndNoUnitAreTheSame() {
        let result = ShoppingMerge.merge([Ingredient(name: "Zitronen", quantity: 1, unit: "Stück")], recipeId: nil, into: [item("Zitrone", 2)], householdId: household)
        #expect(result.updates.first?.quantity == 3)
        #expect(result.inserts.isEmpty)
    }

    @Test func spoonsAreConverted() {
        // 2 EL + 1 TL = 7 TL; gleiche Löffel bleiben, wie sie sind
        let mixed = ShoppingMerge.merge([Ingredient(name: "Zucker", quantity: 1, unit: "TL")], recipeId: nil, into: [item("Zucker", 2, "EL")], householdId: household)
        #expect(mixed.updates.first?.amountText == "7 TL")
        let same = ShoppingMerge.merge([Ingredient(name: "Zucker", quantity: 1, unit: "EL")], recipeId: nil, into: [item("Zucker", 2, "EL")], householdId: household)
        #expect(same.updates.first?.amountText == "3 EL")
    }

    @Test func garlicClovesInTheName() {
        // Neu: „2 Knoblauchzehen“ wird „2 Zehen Knoblauch“
        let fresh = ShoppingMerge.merge([Ingredient(name: "Knoblauchzehen", quantity: 2)], recipeId: nil, into: [], householdId: household)
        #expect(fresh.inserts.first?.name == "Knoblauch")
        #expect(fresh.inserts.first?.amountText == "2 Zehen")

        // Und passt zu vorhandenen Zehen
        let more = ShoppingMerge.merge([Ingredient(name: "Knoblauchzehe", quantity: 1)], recipeId: nil, into: [item("Knoblauch", 2, "Zehe")], householdId: household)
        #expect(more.updates.first?.quantity == 3)

        // Alte Einträge „Knoblauchzehen“ ohne Einheit zählen als Zehen und heißen danach „Knoblauch“
        let legacy = ShoppingMerge.merge([Ingredient(name: "Knoblauch", quantity: 1, unit: "Zehe")], recipeId: nil, into: [item("Knoblauchzehen", 2)], householdId: household)
        #expect(legacy.updates.first?.name == "Knoblauch")
        #expect(legacy.updates.first?.amountText == "3 Zehen")
    }

    @Test func keepsDifferentArticlesApart() {
        let result = ShoppingMerge.merge([Ingredient(name: "rote Zwiebeln", quantity: 2)], recipeId: nil, into: [item("Zwiebeln", 2)], householdId: household)
        #expect(result.updates.isEmpty)
        #expect(result.inserts.count == 1)
    }

    @Test func reopensDoneItemWithOtherSpelling() {
        var done = item("Tomaten", 4)
        done.checked = true
        let result = ShoppingMerge.merge([Ingredient(name: "Tomate", quantity: 2)], recipeId: nil, into: [done], householdId: household)
        #expect(result.inserts.isEmpty)
        #expect(result.updates.first?.id == done.id)
        #expect(result.updates.first?.checked == false)
    }

    @Test func rememberedAisleCoversOtherSpellings() {
        let preference = AislePreference(householdId: household, nameKey: "zwiebeln", aisle: .sonstiges)
        let preferences = [IngredientIdentity.key(preference.nameKey): preference]
        let ingredients = ShoppingMerge.applyPreferences(preferences, to: [Ingredient(name: "Zwiebel", quantity: 1)])
        #expect(ingredients.first?.aisle == .sonstiges)
    }
}
