import Foundation

/// Wann zwei Zutaten „dasselbe“ sind, auch wenn sie verschieden geschrieben werden:
/// „2 Zwiebeln“ und „1 Zwiebel, gewürfelt“, „Möhren“ und „Karotte“, „Crème fraîche“ und „Creme-Fraiche“,
/// „2 Knoblauchzehen“ und „1 Zehe Knoblauch“.
///
/// Der Schlüssel ist nur zum Vergleichen da, nie zum Anzeigen. Er muss nicht schön sein, nur für beide Seiten
/// gleich: Jedes Wort wird auf einen Stamm gekürzt („tomaten“ und „tomate“ → „tomat“), Füllwörter fallen weg,
/// die Wörter werden sortiert und zusammengeschrieben („Rote Zwiebeln“ und „Zwiebel (rot)“ → „rotzwiebel“).
/// Unterscheidende Zusätze wie „rot“ oder „getrocknet“ bleiben – rote Zwiebeln sind keine Zwiebeln.
nonisolated enum IngredientIdentity {
    static func key(_ name: String) -> String {
        // „Knoblauchzehen“ ist Knoblauch – die Zehe ist die Einheit, nicht der Artikel
        let words = words(of: impliedUnit(in: name)?.name ?? name)
        let kept = words.filter { !fillers.contains($0) }
        // Besteht der Name nur aus Füllwörtern („Gehacktes“), lieber alles behalten als nichts
        let stems = (kept.isEmpty ? words : kept).map { stem(of: $0) }
        return stems.map { synonyms[$0] ?? $0 }.sorted().joined()
    }

    /// Einheit, die im Namen steckt: „Knoblauchzehen“ → Knoblauch in Zehen.
    /// `name` ist der Name ohne die Einheit, in der Schreibweise des Originals.
    static func impliedUnit(in name: String) -> (name: String, unit: String)? {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        for (suffix, unit) in nameUnits {
            guard let range = trimmed.range(of: suffix, options: [.caseInsensitive, .anchored, .backwards]) else { continue }
            let rest = trimmed[..<range.lowerBound].trimmingCharacters(in: .whitespaces.union(.init(charactersIn: "-")))
            guard rest.count >= 3 else { continue }
            return (rest, unit)
        }
        return nil
    }

    // MARK: - Wörter

    private static func words(of name: String) -> [String] {
        var text = name.lowercased()
        // Nur fremde Akzente weg (crème → creme); ä, ö, ü und ß bleiben, sonst wäre „Möhre“ ein anderes Wort
        for (accented, plain) in accents { text = text.replacingOccurrences(of: accented, with: plain) }
        text = text.replacingOccurrences(of: "ß", with: "ss")
        let separators = CharacterSet.letters.inverted
        return text.components(separatedBy: separators)
            .filter { $0.count >= 2 }
            .map(adjectiveBase)
    }

    /// „rote“, „roter“, „frischen“ → „rot“, „frisch“ – nur bei bekannten Adjektiven, damit „Tomaten“ ein Nomen bleibt
    private static func adjectiveBase(_ word: String) -> String {
        if adjectives.contains(word) || fillers.contains(word) { return word }
        for ending in ["en", "em", "er", "es", "e"] where word.hasSuffix(ending) {
            let base = String(word.dropLast(ending.count))
            if adjectives.contains(base) || fillers.contains(base) { return base }
        }
        return word
    }

    /// Mehrzahl und Einzahl auf denselben Stamm: tomaten/tomate → tomat, zwiebeln/zwiebel → zwiebel,
    /// pilze/pilz → pilz, chilis/chili → chili. Unregelmäßiges (Äpfel, Nüsse, Eier) vorher per Tabelle.
    private static func stem(of word: String) -> String {
        var word = word
        for (plural, singular) in irregular where word.hasSuffix(plural) {
            word = String(word.dropLast(plural.count)) + singular
            break
        }
        for suffix in ["en", "n", "e", "s"] where word.hasSuffix(suffix) && word.count - suffix.count >= 3 {
            // „-ss“ (Nuss) und „-us“ (Couscous) sind keine Mehrzahl
            if suffix == "s", word.hasSuffix("ss") || word.hasSuffix("us") { break }
            // Ein einzelnes „-n“ ist nur nach l und r Mehrzahl (Zwiebeln, Kapern) – nicht bei Champignon
            if suffix == "n", !(word.hasSuffix("ln") || word.hasSuffix("rn")) { continue }
            return String(word.dropLast(suffix.count))
        }
        return word
    }

    // MARK: - Tabellen

    private static let accents: [(String, String)] = [
        ("é", "e"), ("è", "e"), ("ê", "e"), ("ë", "e"), ("à", "a"), ("â", "a"), ("á", "a"),
        ("î", "i"), ("ï", "i"), ("í", "i"), ("ô", "o"), ("ó", "o"), ("û", "u"), ("ú", "u"),
        ("ç", "c"), ("ñ", "n"),
    ]

    /// Zusätze, die nichts am Einkauf ändern
    private static let fillers: Set<String> = [
        "frisch", "gehackt", "gewürfelt", "fein", "grob", "klein", "gross", "mittelgross", "geschält",
        "gerieben", "gepresst", "geschnitten", "halbiert", "geviertelt", "reif", "bio", "optional",
        "ca", "etwa", "zimmerwarm", "weich", "kalt", "glatt", "zum", "zur", "für", "nach", "belieben",
        "geschmack", "garnieren", "servieren", "bestreuen", "braten", "etwas", "einige", "evtl",
        "nativ", "extra", "type", "typ",
    ]

    /// Unterscheidende Adjektive – bleiben im Schlüssel, aber ohne Endung
    private static let adjectives: Set<String> = [
        "rot", "gelb", "grün", "weiss", "schwarz", "braun", "getrocknet", "gemahlen", "geräuchert",
        "tiefgekühlt", "tk", "mehlig", "festkochend", "vorwiegend", "süss", "sauer", "scharf", "mild",
        "jung", "alt", "gesalzen", "ungesalzen", "geröstet", "passiert", "stückig", "griechisch", "light",
    ]

    /// Unregelmäßige Mehrzahl, als Endung (auch in Wortzusammensetzungen: Walnüsse, Wachteleier)
    private static let irregular: [(String, String)] = [
        ("äpfel", "apfel"), ("nüsse", "nuss"), ("blätter", "blatt"), ("kräuter", "kraut"),
        ("eier", "ei"), ("würste", "wurst"), ("hühner", "huhn"),
    ]

    /// Gleiche Sache, anderes Wort – auf Stämme bezogen (nach `stem`)
    private static let synonyms: [String: String] = [
        "karott": "möhr", "mohrrüb": "möhr", "porre": "lauch", "lauchzwiebel": "frühlingszwiebel",
        "schlagsahn": "sahn", "paprikaschot": "paprika", "erdapfel": "kartoffel", "paradeiser": "tomat",
        "topf": "quark", "cocktailtomat": "kirschtomat", "cherrytomat": "kirschtomat", "rauk": "rucola",
    ]

    /// Einheiten, die im Namen stecken können, längste Endung zuerst
    private static let nameUnits: [(String, String)] = [("zehen", "Zehe"), ("zehe", "Zehe")]
}
