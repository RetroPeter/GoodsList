import SwiftUI

/// Version and author, then support, licence and privacy as cards: stacked on
/// the iPhone, side by side on the iPad.
struct AboutView: View {
    @EnvironmentObject private var model: AppModel
    @State private var privacy: String?
    @State private var showPrivacy = false
    @Environment(\.horizontalSizeClass) private var sizeClass
    private let repo = "https://github.com/RetroPeter/GoodsList"

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                Image("Logo")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 88, height: 88)
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .accessibilityHidden(true)
                Text(verbatim: "GoodsList")
                    .font(.serif(30, relativeTo: .title))
                Text(loc("Version %@", version))
                    .foregroundStyle(Palette.muted)
                Text(verbatim: "© 2026 Peter Schäfer (RetroPeter)")
                textLink("www.RetroPeter.de", "https://www.retropeter.de")
                // iPad: the three cards side by side, iPhone: stacked.
                if sizeClass == .regular {
                    HStack(alignment: .top, spacing: 16) { cards }
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 14)
                } else {
                    VStack(spacing: 14) { cards }
                        .padding(.top, 14)
                }
            }
            .multilineTextAlignment(.center)
            .foregroundStyle(Palette.ink)
            .padding(24)
            .frame(maxWidth: sizeClass == .regular ? 960 : 560)
            .frame(maxWidth: .infinity)
        }
        .background(Palette.background.ignoresSafeArea())
        .navigationTitle("Über GoodsList")
        .navigationBarTitleDisplayMode(.inline)
        .task { privacy = await model.privacyText() }
        .sheet(isPresented: $showPrivacy) {
            NavigationStack {
                ScrollView {
                    Text(privacyText)
                        .padding(20)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .background(Palette.background.ignoresSafeArea())
                .navigationTitle("Datenschutz")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Fertig") { showPrivacy = false }
                    }
                }
            }
        }
    }

    @ViewBuilder private var cards: some View {
        card("Unterstützen") {
            Text("Wenn du das Projekt unterstützen willst, freue ich mich über einen Kaffee. GoodsList bleibt kostenlos und freie Software.")
            Spacer(minLength: 0)
            Link(destination: URL(string: "https://www.buymeacoffee.com/RetroPeter")!) {
                Label {
                    Text(verbatim: "Buy me a coffee")
                } icon: {
                    Image(systemName: "cup.and.saucer")
                }
                .font(.sans(.headline, .semibold))
                .foregroundStyle(Coffee.ink)
                .padding(.horizontal, 22)
                .padding(.vertical, 12)
                .background(Coffee.yellow, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
        card("Freie Software") {
            Text("Freie Software unter der GNU Affero General Public License, Version 3.")
            Spacer(minLength: 0)
            textLink("Quellcode", repo)
            textLink("Problem melden", repo + "/issues")
            textLink("Lizenzen", repo + "/blob/main/THIRD_PARTY_NOTICES.md")
        }
        card("Datenschutz") {
            Text("Die App spricht nur mit deinem eigenen Server. Sie enthält keine Werbung, keine Nutzungsanalyse und keine Absturzberichte.")
            Text("Auf dem Gerät speichert sie deinen Namen, deine Listen und deine Einstellungen.")
            if privacy != nil {
                Spacer(minLength: 0)
                Button { showPrivacy = true } label: {
                    Text("Datenschutzhinweis des Servers")
                        .font(.sans(.subheadline, .semibold))
                        .foregroundStyle(Palette.accentText)
                }
            }
        }
    }

    /// A centered card with a coral title; links and buttons sit at the bottom.
    private func card<Content: View>(_ title: LocalizedStringKey, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(spacing: 10) {
            FormHeader(title)
            content()
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Palette.line))
    }

    private func textLink(_ title: LocalizedStringKey, _ url: String) -> some View {
        Link(destination: URL(string: url)!) {
            Text(title)
                .font(.sans(.subheadline, .semibold))
                .foregroundStyle(Palette.accentText)
        }
    }

    /// Markdown with headings shown as plain lines; bold, links and paragraphs stay.
    private var privacyText: AttributedString {
        let text = (privacy ?? "").replacingOccurrences(of: #"(?m)^#+\s*"#, with: "", options: .regularExpression)
        return (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(text)
    }

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }
}
