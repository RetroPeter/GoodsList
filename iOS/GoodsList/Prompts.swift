import SwiftUI

/// A question or notice that needs an answer before going on.
enum Prompt: Identifiable {
    case join(PendingJoin)
    case privacy(PrivacyNotice)
    case certificate(ServerCert)

    var id: String {
        switch self {
        case .join(let pending): "join-\(pending.id)"
        case .privacy(let notice): "privacy-\(notice.key)-\(notice.hash)"
        case .certificate(let cert): "certificate-\(cert.endpoint)-\(cert.fingerprint)"
        }
    }
}

/// Lists behind an opened link, not joined yet.
struct PendingJoin {
    let id = UUID()
    let server: String
    /// Empty = every list of the link is already here.
    let lists: [Membership]
    let isBundle: Bool
}

struct PrivacyNotice {
    /// Where the acknowledged hash is kept, per server.
    let key: String
    let hash: String
    let text: String
}

/// The last removal or move, offered for undo.
struct UndoNotice {
    enum Action {
        case removed(ShoppingItem)
        case moved(itemId: Int, target: Membership, operation: UUID)
    }

    let id = UUID()
    let action: Action

    var message: String {
        switch action {
        case .removed(let item): item.text.isEmpty ? loc("Foto entfernt") : loc("„%@“ entfernt", item.text)
        case .moved(_, let target, _): loc("Nach %@ verschoben", target.name)
        }
    }
}

/// Shows what the model has to say (`errorMessage`, `uploadOffer`, `prompt`), one at a
/// time and only in the topmost screen that has this modifier: two alerts at once (a
/// sheet and the screen below it) crash UIKit. Every screen that covers another one
/// needs it. Alerts and prompts close through their buttons, so the bindings ignore
/// being reset when the screen itself goes away: the next one then shows them.
struct DialogHost: ViewModifier {
    @EnvironmentObject private var model: AppModel
    @State private var owner = UUID()
    /// The screen is closing: the one below takes over.
    let closing: Bool

    private var isTop: Bool { model.screens.last == owner && !closing }
    private var showsError: Bool { isTop && model.errorMessage != nil && model.shownPrompt == nil }
    private var showsOffer: Bool {
        isTop && model.uploadOffer != nil && model.errorMessage == nil && model.shownPrompt == nil
    }
    private var shownPrompt: Prompt? {
        guard isTop, let prompt = model.prompt else { return nil }
        // Once open it stays, whatever else comes up.
        return model.shownPrompt == prompt.id || (model.errorMessage == nil && model.uploadOffer == nil) ? prompt : nil
    }

    func body(content: Content) -> some View {
        content
            .disabled(model.isUploading)
            .overlay {
                if model.isUploading {
                    ProgressView("Listen werden übertragen …")
                        .padding(24)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
                }
            }
            .modifier(ErrorAlert(isShown: showsError))
            .alert("Listen auf den Server übertragen?", isPresented: Binding(get: { showsOffer }, set: { _ in })) {
                Button("Nicht jetzt", role: .cancel) { model.uploadOffer = nil }
                Button("Übertragen") {
                    let lists = model.uploadOffer ?? []
                    Task { await model.upload(lists) }
                }
            } message: {
                Text(loc(
                    "Diese Listen liegen bisher nur auf diesem iPhone: %@. Sie werden mit allen Artikeln und Fotos auf %@ angelegt und lassen sich danach teilen.",
                    (model.uploadOffer ?? []).map(\.name).joined(separator: ", "),
                    model.uploadServer.map { Links.label($0.absoluteString) } ?? ""
                ))
            }
            .sheet(item: Binding(get: { shownPrompt }, set: { _ in })) { prompt in
                PromptView(prompt: prompt)
            }
            // Sheets appear after the screen that presents them, so the last one is on top.
            .onAppear { if !model.screens.contains(owner) { model.screens.append(owner) } }
            .onDisappear { model.screens.removeAll { $0 == owner } }
    }
}

private struct ErrorAlert: ViewModifier {
    @EnvironmentObject private var model: AppModel
    let isShown: Bool

    func body(content: Content) -> some View {
        content.alert("Hinweis", isPresented: Binding(get: { isShown }, set: { _ in })) {
            Button("OK", role: .cancel) { model.errorMessage = nil }
        } message: {
            Text(model.errorMessage ?? "")
        }
    }
}

extension View {
    /// `closing`: the screen is about to go away.
    func dialogHost(closing: Bool = false) -> some View {
        modifier(DialogHost(closing: closing))
    }
}

/// Closed by its buttons only: every prompt wants a decision.
private struct PromptView: View {
    @EnvironmentObject private var model: AppModel
    let prompt: Prompt

    var body: some View {
        Group {
            switch prompt {
            case .join(let pending): JoinPrompt(pending: pending)
            case .privacy(let notice): PrivacyPrompt(notice: notice)
            case .certificate(let cert): CertificatePrompt(cert: cert)
            }
        }
        .interactiveDismissDisabled()
        .modifier(ErrorAlert(isShown: model.errorMessage != nil && model.shownPrompt == prompt.id))
        .onAppear { model.shownPrompt = prompt.id }
        .onDisappear { if model.shownPrompt == prompt.id { model.shownPrompt = nil } }
    }
}

/// Before joining through a link: which lists, and on which server.
private struct JoinPrompt: View {
    @EnvironmentObject private var model: AppModel
    let pending: PendingJoin
    @State private var skipped: Set<String> = []

    private var chosen: [Membership] { pending.lists.filter { !skipped.contains($0.code) } }

    var body: some View {
        NavigationStack {
            AppForm {
                if pending.lists.isEmpty {
                    Text("Du hast bereits alle Listen dieses Links.")
                } else {
                    Section {
                        ForEach(pending.lists) { list in
                            if pending.isBundle {
                                Toggle(isOn: choice(list)) { Text(verbatim: list.name) }
                            } else {
                                Text(verbatim: list.name).font(.sans(.headline, .semibold))
                            }
                        }
                    } footer: {
                        Text(pending.isBundle
                            ? LocalizedStringKey("Wähle die Listen, denen du beitreten willst. Alle mit diesem Link können sie lesen und ändern.")
                            : LocalizedStringKey("Alle mit diesem Link oder Code können die Liste lesen und ändern."))
                    }
                    if !model.knownServers.contains(where: { $0.absoluteString == pending.server }) {
                        Section { LabeledContent("Server", value: Links.label(pending.server)) }
                    }
                }
            }
            .navigationTitle(LocalizedStringKey(pending.isBundle ? "Listen beitreten" : "Liste beitreten?"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(LocalizedStringKey(pending.lists.isEmpty ? "Schließen" : "Abbrechen")) { model.prompt = nil }
                }
                if !pending.lists.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Beitreten") {
                            let lists = chosen
                            Task { await model.confirmJoin(lists) }
                        }
                        .disabled(chosen.isEmpty || model.isBusy)
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func choice(_ list: Membership) -> Binding<Bool> {
        Binding(
            get: { !skipped.contains(list.code) },
            set: { if $0 { skipped.remove(list.code) } else { skipped.insert(list.code) } }
        )
    }
}

/// The server's privacy notice: on first use and after every change.
private struct PrivacyPrompt: View {
    @EnvironmentObject private var model: AppModel
    let notice: PrivacyNotice

    var body: some View {
        NavigationStack {
            PrivacyText(markdown: notice.text)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Verstanden") { model.acknowledge(notice) }
                    }
                }
        }
    }
}

/// Markdown with headings shown as plain lines; bold, links and paragraphs stay.
struct PrivacyText: View {
    let markdown: String

    private var text: AttributedString {
        let plain = markdown.replacingOccurrences(of: #"(?m)^#+\s*"#, with: "", options: .regularExpression)
        return (try? AttributedString(markdown: plain, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(plain)
    }

    var body: some View {
        ScrollView {
            Text(text)
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Palette.background.ignoresSafeArea())
        .navigationTitle("Datenschutz")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// A certificate iOS does not trust; the warning is stronger when it replaced a trusted one.
private struct CertificatePrompt: View {
    @EnvironmentObject private var model: AppModel
    let cert: ServerCert

    var body: some View {
        NavigationStack {
            AppForm {
                Section {
                    Text(cert.previous == nil
                        ? loc("%@ legt ein Zertifikat vor, dem iOS nicht vertraut, z. B. ein selbst signiertes. Fahre nur fort, wenn du den Server selbst betreibst und der Fingerabdruck zu seinem Zertifikat passt – sonst könnte jemand die Verbindung abfangen und deine Liste mitlesen und ändern.", cert.endpoint)
                        : loc("Das Zertifikat von %@ ist nicht das, dem du bisher vertraut hast. Das ist normal, wenn du es auf deinem Server erneuert hast. Wenn nicht, könnte jemand die Verbindung abfangen – dann nicht fortfahren.", cert.endpoint))
                }
                if !cert.subject.isEmpty {
                    Section { LabeledContent("Inhaber", value: cert.subject) }
                }
                fingerprint("SHA-256-Fingerabdruck", cert.fingerprint)
                if let previous = cert.previous { fingerprint("Bisher vertraut", previous) }
                Section {
                    Button("Diesem Zertifikat vertrauen", role: .destructive) { model.trust(cert) }
                }
            }
            .navigationTitle(LocalizedStringKey(cert.previous == nil ? "Unbekanntes Zertifikat" : "Zertifikat geändert!"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Abbrechen") { model.decline(cert) }
                }
            }
        }
    }

    private func fingerprint(_ title: LocalizedStringKey, _ value: String) -> some View {
        Section {
            Text(verbatim: value)
                .font(.system(.footnote, design: .monospaced))
                .textSelection(.enabled)
        } header: {
            Text(title)
        }
    }
}
