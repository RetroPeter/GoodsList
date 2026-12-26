import Foundation

/// The optional amount of an item ("2 kg"): quick-select units and the rules the server applies too.
enum Amount {
    static let maxLength = 20

    /// Chip order; German or English by the app language.
    static let unitsDe = ["Stück", "g", "kg", "ml", "l", "Pck.", "Glas", "Flasche"]
    static let unitsEn = ["pcs", "g", "kg", "ml", "l", "pack", "jar", "bottle"]

    /// In the language chosen in the app, as on Android and the web.
    static var units: [String] {
        AppLanguage.current == .de ? unitsDe : unitsEn
    }

    /// "2" + kg → "2 kg"; "2 kg" + l → "2 l" (a second unit replaces the first).
    static func withUnit(_ amount: String, _ unit: String) -> String {
        var number = amount.trimmed
        // Longest first so "kg" wins over "g"; only after a digit or a space, so "1 Bündel" keeps its "l".
        let known = Set(unitsDe + unitsEn).sorted { $0.count > $1.count }
        if let found = known.first(where: { unit in
            guard number.lowercased().hasSuffix(unit.lowercased()) else { return false }
            let before = number.dropLast(unit.count).last
            return before == nil || before!.isNumber || before!.isWhitespace
        }) {
            number = String(number.dropLast(found.count)).trimmed
        }
        return String((number.isEmpty ? unit : number + " " + unit).prefix(maxLength))
    }

    /// Like the server: whitespace collapsed; nil for no amount.
    static func normalize(_ amount: String) -> String? {
        let words = amount.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return words.isEmpty ? nil : String(words.prefix(maxLength))
    }

    /// For an edit: nil = unchanged, "" = removed, else the new amount.
    static func change(_ amount: String, old: String?) -> String? {
        let new = normalize(amount)
        return new == old ? nil : new ?? ""
    }
}
