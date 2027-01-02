import SwiftUI
import UIKit

/// Navy and coral, the same palette as Codex Culinarium. Every color follows light and dark mode.
enum Palette {
    static let background = dynamic(0xF8F4EA, 0x0F1A28)
    static let card = dynamic(0xFFFDF8, 0x16263A)
    static let soft = dynamic(0xF1EBDD, 0x1F3149)
    static let ink = dynamic(0x16324F, 0xF1EBDD)
    static let muted = dynamic(0x4E5D70, 0xA9B6C6)
    static let line = dynamic(0xE2D9C6, 0x2A3D56)
    static let accent = Color(hex: 0xE07A5F)
    static let accentText = dynamic(0xB4513A, 0xF2967D)
    /// Buttons: navy on parchment, parchment on navy.
    static let button = dynamic(0x16324F, 0xF1EBDD)
    static let onButton = dynamic(0xF8F4EA, 0x0F1A28)
    static let ok = dynamic(0x2E7D4F, 0x7CC79A)
    /// The add button: coral with navy text in both modes.
    static let onAccent = Color(hex: 0x16324F)

    private static func dynamic(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light) })
    }
}

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}

extension Color {
    init(hex: UInt32) { self.init(uiColor: UIColor(hex: hex)) }
}

/// Fraunces for headings, Instrument Sans for everything else; both scale with Dynamic Type.
extension Font {
    static func serif(_ size: CGFloat, relativeTo style: Font.TextStyle = .title) -> Font {
        .custom("Fraunces-SemiBold", size: size, relativeTo: style)
    }

    /// [scale]: large text multiplies the size; it still follows Dynamic Type.
    static func sans(_ style: Font.TextStyle, _ weight: Font.Weight = .regular, scale: CGFloat = 1) -> Font {
        let name = switch weight {
        case .semibold, .bold, .heavy, .black: "InstrumentSans-SemiBold"
        case .medium: "InstrumentSans-Medium"
        default: "InstrumentSans-Regular"
        }
        return .custom(name, size: baseSize(style) * scale, relativeTo: style)
    }

    /// System font for symbols and emoji beside large text; at scale 1 the plain text style.
    static func system(_ style: Font.TextStyle, scale: CGFloat) -> Font {
        scale == 1 ? .system(style) : .system(size: baseSize(style) * scale, weight: style == .headline ? .semibold : .regular)
    }

    /// Default point sizes of the text styles at the standard Dynamic Type size.
    private static func baseSize(_ style: Font.TextStyle) -> CGFloat {
        switch style {
        case .largeTitle: 34
        case .title: 28
        case .title2: 22
        case .title3: 20
        case .headline, .body: 17
        case .callout: 16
        case .subheadline: 15
        case .footnote: 13
        case .caption: 12
        case .caption2: 11
        default: 17
        }
    }
}

enum Appearance: String, CaseIterable {
    case system, light, dark

    var scheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }

    var label: LocalizedStringKey {
        switch self {
        case .system: "System"
        case .light: "Hell"
        case .dark: "Dunkel"
        }
    }
}

/// A Form in the app's colors: parchment page, card-colored rows, instead of
/// the system's white and gray.
struct AppForm<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        Form {
            Group { content }
                .listRowBackground(Palette.card)
        }
        .scrollContentBackground(.hidden)
        .background(Palette.background)
    }
}

/// The yellow and near-black of the "Buy me a coffee" brand, the same everywhere.
enum Coffee {
    static let yellow = Color(hex: 0xFFDD00)
    static let ink = Color(hex: 0x0D0C22)
}

/// Appearance and language, as in Codex Culinarium: navy marks the chosen option.
struct LookControls: View {
    var body: some View {
        VStack(spacing: 12) {
            AppearanceControl()
            LanguageControl()
                .frame(width: 180)
        }
    }
}

struct AppearanceControl: View {
    @AppStorage("appearance") private var appearance = Appearance.system

    var body: some View {
        Segmented(options: Appearance.allCases, selected: $appearance) { Text($0.label) }
    }
}

extension TextSize {
    var label: LocalizedStringKey {
        switch self {
        case .large: "Groß"
        case .larger: "Sehr groß"
        case .huge: "Riesig"
        }
    }
}

/// The three sizes of the large text; the settings show it while the switch is on.
struct TextSizeControl: View {
    @AppStorage(TextSize.sizeKey) private var size = TextSize.large.rawValue

    var body: some View {
        Segmented(options: TextSize.allCases, selected: Binding(
            get: { TextSize(rawValue: size) ?? .large },
            set: { size = $0.rawValue }
        )) { Text($0.label) }
    }
}

private struct TextScaleKey: EnvironmentKey {
    static let defaultValue: CGFloat = 1
}

extension EnvironmentValues {
    /// 1 = usual size; large text multiplies the list rows, the input mask and the add button by this.
    var textScale: CGFloat {
        get { self[TextScaleKey.self] }
        set { self[TextScaleKey.self] = newValue }
    }
}

/// [spelledOut]: "Deutsch" and "English" (settings) instead of "DE" and "EN".
struct LanguageControl: View {
    var spelledOut = false
    @AppStorage(AppLanguage.storageKey) private var language = AppLanguage.current.rawValue

    var body: some View {
        Segmented(options: AppLanguage.allCases, selected: Binding(
            get: { AppLanguage(rawValue: language) ?? .current },
            set: { language = $0.rawValue }
        )) { option in
            // Each language in its own name, whatever the app's language.
            Text(verbatim: spelledOut ? (option == .de ? "Deutsch" : "English") : option.rawValue.uppercased())
        }
    }
}

/// Section title in a form: small coral capitals, as in Codex Culinarium.
struct FormHeader: View {
    let title: LocalizedStringKey

    init(_ title: LocalizedStringKey) { self.title = title }

    var body: some View {
        Text(title)
            .font(.sans(.footnote, .semibold))
            .tracking(1)
            .textCase(.uppercase)
            .foregroundStyle(Palette.accentText)
    }
}

private struct Segmented<Option: Hashable, Content: View>: View {
    let options: [Option]
    @Binding var selected: Option
    @ViewBuilder let label: (Option) -> Content

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.self) { option in
                let active = option == selected
                Button { selected = option } label: {
                    label(option)
                        .font(.sans(.subheadline, .semibold))
                        .foregroundStyle(active ? Palette.onButton : Palette.muted)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(active ? Palette.button : Palette.soft)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(active ? .isSelected : [])
                if option != options.last { Palette.line.frame(width: 1) }
            }
        }
        .clipShape(Capsule())
        .overlay(Capsule().stroke(Palette.line))
    }
}

/// Logo with the small coral "Shopping list" line over "GoodsList", as on the web sign-in.
struct StackedLogo: View {
    var body: some View {
        VStack(spacing: 4) {
            Image("Logo")
                .resizable()
                .scaledToFit()
                .frame(width: 96, height: 96)
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .padding(.bottom, 12)
                .accessibilityHidden(true)
            Text("Einkaufsliste")
                .textCase(.uppercase)
                .font(.sans(.footnote, .semibold))
                .tracking(3)
                .foregroundStyle(Palette.accentText)
            Text(verbatim: "GoodsList")
                .font(.serif(40, relativeTo: .largeTitle))
                .foregroundStyle(Palette.ink)
        }
    }
}
