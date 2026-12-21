import SwiftUI

/// Shows `errorMessage`, but only in the topmost screen that has this
/// modifier: two alerts at once (a sheet and the screen below it) crash UIKit.
struct ErrorAlert: ViewModifier {
    @EnvironmentObject private var model: AppModel
    @State private var owner = UUID()

    func body(content: Content) -> some View {
        content.alert("Hinweis", isPresented: Binding(
            get: { model.errorMessage != nil && model.alertOwners.last == owner },
            set: { if !$0 { model.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) { model.errorMessage = nil }
        } message: {
            Text(model.errorMessage ?? "")
        }
        // Sheets appear after the screen that presents them, so the last one is on top.
        .onAppear { model.alertOwners.append(owner) }
        .onDisappear { model.alertOwners.removeAll { $0 == owner } }
    }
}

/// Asks before lists kept only on this device move to the server; blocks the screen while they move.
struct UploadOfferAlert: ViewModifier {
    @EnvironmentObject private var model: AppModel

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
            .alert("Listen auf den Server übertragen?", isPresented: Binding(
                get: { model.uploadOffer != nil },
                set: { if !$0 { model.uploadOffer = nil } }
            )) {
                Button("Nicht jetzt", role: .cancel) { model.uploadOffer = nil }
                Button("Übertragen") {
                    // Read now: closing the alert clears the offer.
                    let lists = model.uploadOffer ?? []
                    Task { await model.upload(lists) }
                }
            } message: {
                Text(loc(
                    "Diese Listen liegen bisher nur auf diesem iPhone: %@. Sie werden mit allen Artikeln und Fotos auf %@ angelegt und lassen sich danach teilen.",
                    (model.uploadOffer ?? []).map(\.name).joined(separator: ", "),
                    model.serverAddress
                ))
            }
    }
}

extension View {
    func errorAlert() -> some View {
        modifier(ErrorAlert())
    }

    func uploadOffer() -> some View {
        modifier(UploadOfferAlert())
    }
}

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @AppStorage("swipeGestures") private var swipeGestures = true
    @State private var author = ""
    @State private var showShare = false
    @State private var leaving: Membership?
    @State private var server = ""

    var body: some View {
        NavigationStack {
            AppForm {
                personalSection
                listsSection
                serverSection
                aboutSection
            }
            .navigationTitle("Einstellungen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Fertig") { dismiss() }
                }
            }
            .sheet(isPresented: $showShare) {
                ShareView()
            }
            .confirmationDialog(
                "Liste auf diesem iPhone verlassen?",
                isPresented: Binding(get: { leaving != nil }, set: { if !$0 { leaving = nil } }),
                titleVisibility: .visible
            ) {
                Button("Verlassen", role: .destructive) {
                    if let leaving { model.leave(leaving.code) }
                    leaving = nil
                    if !model.hasLists { dismiss() }
                }
                Button("Abbrechen", role: .cancel) { leaving = nil }
            } message: {
                Text("Die Liste bleibt auf dem Server und für andere erhalten. Mit dem Code kannst du wieder beitreten.")
            }
            .errorAlert()
            .uploadOffer()
        }
    }

    /// Name, look, language and gestures in one card, as in Codex Culinarium.
    private var personalSection: some View {
        Section {
            Label {
                TextField("Dein Name (optional)", text: $author)
                    .onAppear { author = model.authorName }
                    .onChange(of: author) { _, value in
                        model.authorName = value
                        UserDefaults.standard.set(value, forKey: "authorName")
                    }
            } icon: {
                Image(systemName: "person")
            }
            Label {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Darstellung")
                    AppearanceControl().frame(maxWidth: 320)
                }
            } icon: {
                Image(systemName: "paintpalette")
            }
            Label {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Sprache")
                    LanguageControl(spelledOut: true).frame(width: 240)
                }
            } icon: {
                Image(systemName: "character.bubble")
            }
            Label {
                Toggle(isOn: $swipeGestures) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Wischgesten")
                        Text("Nach links wischen löscht einen Artikel, nach rechts wischen bearbeitet ihn.")
                            .font(.sans(.footnote))
                            .foregroundStyle(Palette.muted)
                    }
                }
            } icon: {
                Image(systemName: "hand.draw")
            }
        } header: {
            FormHeader("Persönlich")
        }
    }

    private var listsSection: some View {
        Section {
            ForEach(model.memberships) { entry in
                Button {
                    model.select(entry.code)
                } label: {
                    HStack {
                        Text(entry.name)
                        Spacer()
                        if entry.code == model.activeCode {
                            Image(systemName: "checkmark").foregroundStyle(.tint)
                        }
                    }
                }
                .foregroundStyle(.primary)
            }
            if let active = model.activeMembership, active.isLocal {
                Label("Nur auf diesem iPhone", systemImage: "iphone")
                    .foregroundStyle(.secondary)
            } else if let active = model.activeMembership {
                LabeledContent("Listen-Code", value: Links.formatCode(active.code))
                    .textSelection(.enabled)
                Button { showShare = true } label: {
                    Label("Teilen", systemImage: "square.and.arrow.up")
                }
                // Same as the Android app: a button, with a confirmation.
                Button(role: .destructive) { leaving = active } label: {
                    Label("Liste verlassen", systemImage: "rectangle.portrait.and.arrow.right")
                }
            }
        } header: {
            FormHeader("Meine Listen")
        }
    }

    @ViewBuilder private var serverSection: some View {
        if !model.hasServer {
            Section {
                TextField("https://liste.example.org", text: $server)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.URL)
                    .autocorrectionDisabled()
                Button("Server verwenden") {
                    let address = server
                    Task { await model.useServer(address) }
                }
                .disabled(server.trimmed.isEmpty || model.isBusy)
            } header: {
                FormHeader("Server")
            } footer: {
                Text("Ohne Server bleiben deine Listen nur auf diesem iPhone (ohne Backup). Mit Server lassen sie sich teilen; vorhandene Listen kannst du dorthin übertragen. Ohne http(s):// probiert die App zuerst https, dann http (http nur im Heimnetz).")
            }
        } else {
            Section {
                Label {
                    LabeledContent("Adresse", value: model.serverAddress)
                } icon: {
                    Image(systemName: "server.rack")
                }
                Button {
                    Task {
                        do {
                            try await model.refresh()
                            await model.loadMetadata()
                        } catch {
                            model.errorMessage = error.localizedDescription
                        }
                    }
                } label: {
                    Label("Verbindung aktualisieren", systemImage: "arrow.clockwise")
                }
            } header: {
                FormHeader("Server")
            }
        }
    }

    private var aboutSection: some View {
        Section {
            NavigationLink {
                AboutView()
            } label: {
                Label("Über GoodsList", systemImage: "info.circle")
            }
        } header: {
            FormHeader("Über")
        }
    }
}
