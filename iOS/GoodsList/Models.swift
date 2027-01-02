import Foundation

/// Language of the app, chosen on the welcome screen and in the settings.
enum AppLanguage: String, CaseIterable {
    case de, en

    static let storageKey = "language"

    /// The chosen language, else German for a German device.
    static var current: AppLanguage {
        if let saved = UserDefaults.standard.string(forKey: storageKey), let language = AppLanguage(rawValue: saved) {
            return language
        }
        return Locale.preferredLanguages.first?.hasPrefix("de") == true ? .de : .en
    }

    var bundle: Bundle {
        Bundle.main.path(forResource: rawValue, ofType: "lproj").flatMap(Bundle.init(path:)) ?? .main
    }
}

/// Localized text for plain `String` values; SwiftUI literals follow the `locale`
/// the root view sets. The German text is the key; Localizable.strings holds the translations.
func loc(_ key: String) -> String {
    AppLanguage.current.bundle.localizedString(forKey: key, value: nil, table: nil)
}

func loc(_ key: String, _ args: CVarArg...) -> String {
    String(format: loc(key), arguments: args)
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

struct Membership: Codable, Identifiable, Hashable {
    let code: String
    var name: String
    /// Kept only on this device (no server). Optional: older saved lists and server answers lack it.
    var local: Bool? = nil
    /// Address of its server. Optional: lists saved up to 1.5.6 lack it, they share one server.
    var server: String? = nil
    var id: String { code }
    var isLocal: Bool { local == true }
}

struct CreatedList: Decodable {
    let code: String
    let name: String
}

struct ListData: Decodable {
    var name: String
    var items: [ShoppingItem]
    var photos: [RememberedPhoto]?
    var revision: Int
}

struct ItemPhoto: Codable, Hashable {
    let id: Int
    let name: String
    let thumb: Bool
}

struct ShoppingItem: Identifiable, Codable, Hashable {
    var id: Int
    var text: String
    var emoji: String?
    var createdAt: Int?
    var author: String?
    var done: Bool
    var photo: ItemPhoto?
    /// Optional amount ("2 kg"); part of the duplicate check.
    var amount: String?

    /// Emoji and text, as they are typed.
    var displayText: String { [emoji, text].compactMap { $0 }.joined(separator: " ") }

    /// For an edit: nil = unchanged (keeps the emoji too), else the new text.
    func changedText(_ new: String) -> String? { new.trimmed == text ? nil : new.trimmed }
}

struct RememberedPhoto: Identifiable, Codable, Hashable {
    let id: Int
    let name: String
    let label: String
    let thumb: Bool
    let createdAt: Int?
}

/// POST /items: the items that were created (duplicates of open items are skipped).
struct AddResponse: Decodable {
    let created: [ShoppingItem]
    let skipped: Int?
    let revision: Int?
}

struct PhotoCreated: Decodable {
    let created: [ShoppingItem]
    let revision: Int
    let photoLimitReached: Bool?
}

struct EventsResponse: Decodable {
    let revision: Int
}

struct APIInfo: Decodable {
    /// "GoodsList"; servers up to 1.5.5 do not send it.
    let name: String?
    let version: String?
    let apiUrl: String?
    let shareUrl: String?
    let wordsHash: String?
    /// Nil = the server has no privacy notice.
    let privacy: Privacy?

    struct Privacy: Decodable {
        let hash: String
    }

    /// Servers without a name are known by the word list only GoodsList announces.
    var isGoodsList: Bool {
        if let name { return name == "GoodsList" }
        return version != nil && wordsHash != nil
    }
}

struct Word: Decodable, Hashable, Identifiable {
    let word: String
    let emoji: String?
    var id: String { word }
}

struct WordsResponse: Decodable {
    let hash: String
    let words: [Word]
}

struct BundleResponse: Decodable {
    let lists: [Membership]
}

struct BundleToken: Decodable {
    let token: String
}

struct BundleLinks {
    let web: String
    let app: String
}

struct EmojiEntry: Decodable, Identifiable, Hashable {
    let e: String
    let g: String
    let en: String
    let de: String
    let k: String
    var id: String { e }
}

struct EmojiCatalog: Decodable {
    let emojis: [EmojiEntry]
}

struct TransferRequest: Encodable {
    let operationId: UUID
    let expected: ShoppingItem
    let text: String?
    let persist: Bool?
    let amount: String?
}

struct APIErrorBody: Decodable {
    let detail: String?
}

/// Sizes of the large text; `factor` is how much the list rows, the input mask and the add button grow.
enum TextSize: String, CaseIterable {
    case large, larger, huge

    static let switchKey = "largeText"
    static let sizeKey = "textSize"

    var factor: CGFloat {
        switch self {
        case .large: 1.25
        case .larger: 1.5
        case .huge: 1.75
        }
    }

    /// 1 = usual size. The chosen size is kept while the switch is off.
    static func scale(on: Bool, size: String) -> CGFloat {
        on ? (TextSize(rawValue: size) ?? .large).factor : 1
    }
}
