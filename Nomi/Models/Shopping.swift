import Foundation

struct ShoppingItem: Codable, Identifiable, Hashable, Sendable {
    let id: UUID
    var householdId: UUID
    var name: String
    var quantity: Double?
    var unit: String?
    var aisle: Aisle
    var checked: Bool
    var checkedBy: UUID?
    var recipeId: UUID?
    /// Eigene Kategorie des Haushalts, geht vor `aisle`
    var categoryId: UUID?
    var createdAt: Date?
    /// Positionen, wie sie aus Rezepten oder der Eingabe kamen – ab zwei wurde zusammengezählt.
    /// nil bei Einträgen aus der Zeit davor
    var parts: [ShoppingPart]?

    init(
        id: UUID = UUID(),
        householdId: UUID,
        name: String,
        quantity: Double? = nil,
        unit: String? = nil,
        aisle: Aisle = .sonstiges,
        checked: Bool = false,
        checkedBy: UUID? = nil,
        recipeId: UUID? = nil,
        categoryId: UUID? = nil,
        createdAt: Date? = nil,
        parts: [ShoppingPart]? = nil
    ) {
        self.id = id
        self.householdId = householdId
        self.name = name
        self.quantity = quantity
        self.unit = unit
        self.aisle = aisle
        self.checked = checked
        self.checkedBy = checkedBy
        self.recipeId = recipeId
        self.categoryId = categoryId
        self.createdAt = createdAt
        self.parts = parts
    }

    var amountText: String {
        QuantityFormatter.amount(quantity, unit: unit)
    }

    /// „2 Knoblauchzehen + 1 Zehe Knoblauch“, „200 g + 300 g“ – nur, wenn mehrere Positionen zusammengezählt wurden.
    /// Heißen alle Positionen wie der Eintrag, reichen die Mengen; sonst stehen überall die Namen dabei.
    var partsText: String? {
        guard let parts, parts.count > 1 else { return nil }
        let allSameName = parts.allSatisfy {
            $0.quantity != nil && $0.name.compare(name, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
        }
        return parts.map { part in
            let amount = QuantityFormatter.amount(part.quantity, unit: part.unit)
            let text = allSameName ? amount : [amount, part.name].filter { !$0.isEmpty }.joined(separator: " ")
            // Umbrochen wird nur zwischen den Positionen, nicht mitten in „1 Zehe Knoblauch“
            return text.replacingOccurrences(of: " ", with: "\u{00A0}")
        }
        .joined(separator: " + ")
    }

    enum CodingKeys: String, CodingKey {
        case id, name, quantity, unit, aisle, checked, parts
        case householdId = "household_id"
        case checkedBy = "checked_by"
        case recipeId = "recipe_id"
        case categoryId = "category_id"
        case createdAt = "created_at"
    }

    /// created_at und added_by setzt die Datenbank.
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(householdId, forKey: .householdId)
        try c.encode(name, forKey: .name)
        try c.encode(quantity, forKey: .quantity)
        try c.encode(unit, forKey: .unit)
        try c.encode(aisle, forKey: .aisle)
        try c.encode(checked, forKey: .checked)
        try c.encode(checkedBy, forKey: .checkedBy)
        try c.encode(recipeId, forKey: .recipeId)
        // Nur wenn gesetzt: Beim Zusammenführen bleibt die Kategorie so unangetastet
        try c.encodeIfPresent(categoryId, forKey: .categoryId)
        // Immer, auch null: „Rückgängig“ setzt so auch die Positionen zurück
        try c.encode(parts, forKey: .parts)
    }
}

/// Eine Position vor dem Zusammenzählen, so wie sie aus Rezept oder Eingabe kam
struct ShoppingPart: Codable, Hashable, Sendable {
    var name: String
    var quantity: Double?
    var unit: String?
}

extension ShoppingItem {
    /// Feste Reihenfolge der Liste: älteste zuerst, bei gleicher Zeit alphabetisch.
    /// Was in einem Rutsch dazukommt (alle Zutaten eines Rezepts), hat in der Datenbank exakt dasselbe
    /// created_at. Bei Gleichstand liefert Postgres eine zufällige Reihenfolge, und jedes Abhaken (ein Update)
    /// verschiebt den Eintrag darin – ohne zweites Kriterium sortierte sich die Liste beim Abhaken um.
    nonisolated static func listOrder(_ a: ShoppingItem, _ b: ShoppingItem) -> Bool {
        let (timeA, timeB) = (a.createdAt ?? .distantPast, b.createdAt ?? .distantPast)
        if timeA != timeB { return timeA < timeB }
        switch a.name.localizedStandardCompare(b.name) {
        case .orderedAscending: return true
        case .orderedDescending: return false
        case .orderedSame: return a.id.uuidString < b.id.uuidString
        }
    }
}

/// Wiederkehrende Artikel (Milch, Eier …), die per Tap auf die Liste kommen.
struct StapleItem: Codable, Identifiable, Hashable, Sendable {
    let id: UUID
    var householdId: UUID
    var name: String
    var quantity: Double?
    var unit: String?
    var aisle: Aisle
    var position: Int

    init(id: UUID = UUID(), householdId: UUID, name: String, quantity: Double? = nil, unit: String? = nil, aisle: Aisle, position: Int = 0) {
        self.id = id
        self.householdId = householdId
        self.name = name
        self.quantity = quantity
        self.unit = unit
        self.aisle = aisle
        self.position = position
    }

    var ingredient: Ingredient {
        Ingredient(name: name, quantity: quantity, unit: unit, aisle: aisle)
    }

    enum CodingKeys: String, CodingKey {
        case id, name, quantity, unit, aisle, position
        case householdId = "household_id"
    }
}

// MARK: - Zusammenführen

/// Neue Zutaten in eine bestehende Liste einsortieren: Gleiches wird addiert statt doppelt geführt.
/// Was ein `ShoppingStore.add` verändert hat – genug, um es rückgängig zu machen.
struct ShoppingChange: Codable, Hashable, Sendable {
    var insertedIds: [UUID] = []
    /// Stand der zusammengeführten Einträge vor der Änderung
    var previous: [ShoppingItem] = []

    var isEmpty: Bool { insertedIds.isEmpty && previous.isEmpty }

    mutating func append(_ other: ShoppingChange) {
        insertedIds += other.insertedIds
        // Beim zweiten Zusammenführen desselben Eintrags zählt der allererste Stand
        previous += other.previous.filter { old in !previous.contains { $0.id == old.id } && !insertedIds.contains(old.id) }
    }

    enum CodingKeys: String, CodingKey {
        case insertedIds = "inserted_ids"
        case previous
    }
}

enum ShoppingMerge {
    struct Result: Equatable {
        var updates: [ShoppingItem] = []
        var inserts: [ShoppingItem] = []
    }

    /// Basis-Einheiten, damit „200 g“ und „0,3 kg“ zusammenpassen.
    private static let conversions: [String: (base: String, factor: Double)] = [
        "g": ("g", 1), "kg": ("g", 1000), "mg": ("g", 0.001),
        "ml": ("ml", 1), "l": ("ml", 1000), "cl": ("ml", 10),
    ]

    /// So wird ein Name gespeichert (z. B. in `aisle_preferences.name_key`): klein, einfache Leerzeichen.
    /// Zum Vergleichen gilt `same` – das erkennt auch andere Schreibweisen.
    static func key(_ name: String) -> String {
        name.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// Derselbe Artikel? „Zwiebeln“ und „Zwiebel, gewürfelt“ ja, „rote Zwiebel“ und „Zwiebel“ nein.
    static func same(_ a: String, _ b: String) -> Bool {
        IngredientIdentity.key(a) == IngredientIdentity.key(b)
    }

    private static func base(_ quantity: Double?, _ unit: String?) -> (Double?, String?) {
        guard let unit, let c = conversions[unit] else { return (quantity, unit) }
        return (quantity.map { $0 * c.factor }, c.base)
    }

    /// Menge eines Eintrags; „2 Knoblauchzehen“ ohne Einheit zählt in Zehen
    private static func amount(of item: ShoppingItem) -> (Double?, String?) {
        let (quantity, unit) = base(item.quantity, item.unit)
        if unit == nil, quantity != nil, let implied = IngredientIdentity.impliedUnit(in: item.name) {
            return (quantity, implied.unit)
        }
        return (quantity, unit)
    }

    /// Löffel lassen sich umrechnen: 1 EL = 3 TL
    private static let spoons: [String: Double] = ["EL": 3, "TL": 1]

    /// Zwei Mengen zusammenzählen, wenn die Einheiten zueinander passen; nil = passen nicht.
    /// „Stück“ und keine Einheit sind dasselbe; EL und TL werden nur bei gemischten Löffeln umgerechnet.
    static func sum(_ a: Double, _ unitA: String?, _ b: Double, _ unitB: String?) -> (Double, String?)? {
        let countA = unitA == "Stück" ? nil : unitA
        let countB = unitB == "Stück" ? nil : unitB
        if countA == countB { return (a + b, unitA ?? unitB) }
        if let unitA, let unitB, let factorA = spoons[unitA], let factorB = spoons[unitB] {
            return (a * factorA + b * factorB, "TL")
        }
        return nil
    }

    static func merge(
        _ ingredients: [Ingredient],
        recipeId: UUID?,
        into existing: [ShoppingItem],
        householdId: UUID
    ) -> Result {
        // Arbeitsliste aus offenen Einträgen. Erledigte werden nicht zusammengezählt (das war ein früherer
        // Einkauf), aber wieder geöffnet statt doppelt angelegt – jeder Artikel steht nur einmal auf der Liste.
        var open = existing.filter { !$0.checked }
        var done = existing.filter(\.checked)
        var updatedIds = Set<UUID>()
        var insertedIds = Set<UUID>()

        for ingredient in ingredients {
            var name = ingredient.name.trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty else { continue }
            // So, wie es im Rezept bzw. in der Eingabe stand – für die Einzelpositionen unter dem Eintrag
            let part = ShoppingPart(name: name, quantity: ingredient.quantity, unit: ingredient.unit)
            var (quantity, unit) = base(ingredient.quantity, ingredient.unit)
            // „2 Knoblauchzehen“ → „2 Zehen Knoblauch“, damit es zu „1 Zehe Knoblauch“ passt
            if unit == nil, quantity != nil, let implied = IngredientIdentity.impliedUnit(in: name) {
                name = implied.name
                unit = implied.unit
            }
            let identity = IngredientIdentity.key(name)

            // Passt, wenn Einheiten zusammenpassen oder eine Seite gar keine Menge hat („Salz“)
            let match = open.firstIndex { item in
                guard IngredientIdentity.key(item.name) == identity else { return false }
                let (existingQuantity, existingUnit) = amount(of: item)
                guard let existingQuantity, let quantity else { return true }
                return sum(existingQuantity, existingUnit, quantity, unit) != nil
            }
            if match == nil, let doneIndex = done.firstIndex(where: { IngredientIdentity.key($0.name) == identity }) {
                // Zurück aus „Erledigt“, mit der neu gebrauchten Menge
                var item = done.remove(at: doneIndex)
                item.checked = false
                item.checkedBy = nil
                item.quantity = quantity
                item.unit = unit
                item.recipeId = recipeId
                item.parts = [part]
                open.append(item)
                updatedIds.insert(item.id)
            } else if let index = match {
                var item = open[index]
                let (existingQuantity, existingUnit) = amount(of: item)
                if let quantity, let existingQuantity, let total = sum(existingQuantity, existingUnit, quantity, unit) {
                    // Einträge von vor den Einzelpositionen: ihr bisheriger Stand ist die erste
                    let before = item.parts.flatMap { $0.isEmpty ? nil : $0 }
                        ?? [ShoppingPart(name: item.name, quantity: item.quantity, unit: item.unit)]
                    item.parts = before + [part]
                    item.quantity = total.0
                    item.unit = total.1
                    // Steckte die Einheit im Namen („Knoblauchzehen“), steht sie jetzt davor
                    if let implied = IngredientIdentity.impliedUnit(in: item.name), implied.unit == total.1 {
                        item.name = implied.name
                    }
                } else if let quantity {
                    item.quantity = quantity
                    item.unit = unit
                    item.parts = [part]
                }
                if item.recipeId != recipeId { item.recipeId = nil }
                guard item != open[index] else { continue }
                open[index] = item
                if !insertedIds.contains(item.id) { updatedIds.insert(item.id) }
            } else {
                let item = ShoppingItem(
                    householdId: householdId,
                    name: name,
                    quantity: quantity,
                    unit: unit,
                    aisle: ingredient.aisle ?? Aisle.guess(for: name),
                    recipeId: recipeId,
                    parts: [part]
                )
                open.append(item)
                insertedIds.insert(item.id)
            }
        }

        return Result(
            updates: open.filter { updatedIds.contains($0.id) },
            inserts: open.filter { insertedIds.contains($0.id) }
        )
    }
}

// MARK: - Wochenplan

/// Mahlzeiten eines Tages. Mittag- und Abendessen gibt es immer, Frühstück bei Bedarf.
enum Meal: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case fruehstueck, mittag, abend

    var id: String { rawValue }

    var title: String {
        switch self {
        case .fruehstueck: "Frühstück"
        case .mittag: "Mittagessen"
        case .abend: "Abendessen"
        }
    }

    /// Kurz für Metazeilen und Auswahl: „Frühstück“, „Mittag“, „Abend“
    var short: String {
        switch self {
        case .fruehstueck: "Frühstück"
        case .mittag: "Mittag"
        case .abend: "Abend"
        }
    }

    /// Welche Mahlzeit gemeint ist, wenn jemand „heute“ sagt
    static func next(after date: Date = .now) -> Meal {
        PlanCalendar.calendar.component(.hour, from: date) < 14 ? .mittag : .abend
    }
}

struct MealPlanEntry: Codable, Identifiable, Hashable, Sendable {
    let id: UUID
    var householdId: UUID
    /// Postgres-`date`, z. B. „2026-10-26“
    var day: String
    var recipeId: UUID
    var servings: Int
    var note: String?
    var meal: Meal
    /// Reihenfolge der Gänge innerhalb der Mahlzeit
    var position: Int

    init(id: UUID = UUID(), householdId: UUID, day: String, recipeId: UUID, servings: Int, note: String? = nil, meal: Meal = .abend, position: Int = 0) {
        self.id = id
        self.householdId = householdId
        self.day = day
        self.recipeId = recipeId
        self.servings = servings
        self.note = note
        self.meal = meal
        self.position = position
    }

    enum CodingKeys: String, CodingKey {
        case id, day, servings, note, meal, position
        case householdId = "household_id"
        case recipeId = "recipe_id"
    }
}

extension MealPlanEntry {
    /// Auf einen anderen Tag oder in eine andere Mahlzeit verschieben. Dort kommt der Eintrag als letzter
    /// Gang ans Ende, damit nichts Geplantes überschrieben wird.
    func moved(toDay day: String, meal: Meal? = nil, among entries: [MealPlanEntry]) -> MealPlanEntry {
        var moved = self
        moved.day = day
        moved.meal = meal ?? self.meal
        let others = entries.filter { $0.id != id && $0.day == day && $0.meal == moved.meal }
        moved.position = (others.map(\.position).max() ?? -1) + 1
        return moved
    }
}

/// Wochen beginnen montags, Tage werden als „yyyy-MM-dd“ in lokaler Zeit gespeichert.
enum PlanCalendar {
    static var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.locale = Locale(identifier: "de_DE")
        c.firstWeekday = 2
        c.minimumDaysInFirstWeek = 4
        return c
    }

    static func startOfWeek(containing date: Date) -> Date {
        let c = calendar
        return c.date(from: c.dateComponents([.yearForWeekOfYear, .weekOfYear], from: date))!
    }

    static func days(ofWeekStarting start: Date) -> [Date] {
        (0..<7).map { calendar.date(byAdding: .day, value: $0, to: start)! }
    }

    static func key(for date: Date) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }

    /// Welche Woche nach einem Tageswechsel oder einer Pause gezeigt wird. Das Küchen-iPad bleibt tagelang offen:
    /// War die damals aktuelle Woche zu sehen oder war man lange weg, kommt die jetzt aktuelle –
    /// sonst bleibt die Woche, zu der man gerade geblättert hat.
    static func weekToShow(shown: Date, previousToday: Date, today: Date, awayFor: TimeInterval? = nil, resetAfter: TimeInterval = 600) -> Date {
        let current = startOfWeek(containing: today)
        if let awayFor, awayFor >= resetAfter { return current }
        if shown == startOfWeek(containing: previousToday) { return current }
        return shown
    }

    static func weekNumber(of date: Date) -> Int {
        calendar.component(.weekOfYear, from: date)
    }

    /// „2026-10-27“ → Mittag dieses Tages in lokaler Zeit; nil bei ungültigem Format
    static func date(forKey key: String) -> Date? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12))
    }
}

// MARK: - Eigene Abteilungen

/// Eine Abteilung, die der Haushalt per Ziehen festgelegt hat. Gilt für alle künftigen Einträge mit diesem Namen.
struct AislePreference: Codable, Hashable, Sendable {
    var householdId: UUID
    /// `ShoppingMerge.key` des Namens
    var nameKey: String
    var aisle: Aisle
    /// Eigene Kategorie, wenn dorthin gezogen
    var categoryId: UUID?

    enum CodingKeys: String, CodingKey {
        case aisle
        case householdId = "household_id"
        case nameKey = "name_key"
        case categoryId = "category_id"
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(householdId, forKey: .householdId)
        try c.encode(nameKey, forKey: .nameKey)
        try c.encode(aisle, forKey: .aisle)
        try c.encode(categoryId, forKey: .categoryId) // auch null schreiben
    }
}

extension ShoppingMerge {
    /// Eigene Abteilungen des Haushalts gehen vor Rezept, KI und Stichwort-Raten.
    /// `preferences` ist nach `IngredientIdentity.key` geordnet, damit „Zwiebeln“ auch für „Zwiebel“ gilt.
    static func applyPreferences(_ preferences: [String: AislePreference], to ingredients: [Ingredient]) -> [Ingredient] {
        guard !preferences.isEmpty else { return ingredients }
        return ingredients.map { ingredient in
            var ingredient = ingredient
            if let preference = preferences[IngredientIdentity.key(ingredient.name)] { ingredient.aisle = preference.aisle }
            return ingredient
        }
    }

    /// Neue Einträge in die gemerkte eigene Kategorie legen
    static func applyCategories(_ preferences: [String: AislePreference], to inserts: [ShoppingItem]) -> [ShoppingItem] {
        inserts.map { item in
            var item = item
            if let id = preferences[IngredientIdentity.key(item.name)]?.categoryId { item.categoryId = id }
            return item
        }
    }
}

