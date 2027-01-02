import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @AppStorage("swipeGestures") private var swipeGestures = true
    @AppStorage(TextSize.switchKey) private var largeText = false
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
        }
        .dialogHost()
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
            Label {
                VStack(alignment: .leading, spacing: 10) {
                    Toggle(isOn: $largeText) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Große Schrift")
                            Text("Für Liste, Eingabe und Hinzufügen")
                                .font(.sans(.footnote))
                                .foregroundStyle(Palette.muted)
                        }
                    }
                    if largeText { TextSizeControl().frame(maxWidth: 320) }
                }
            } icon: {
                Image(systemName: "textformat.size")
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
                        Text(verbatim: model.label(of: entry))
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

    private var serverSection: some View {
        Section {
            TextField("https://liste.example.org", text: $server)
                .textInputAutocapitalization(.never)
                .keyboardType(.URL)
                .autocorrectionDisabled()
                .accessibilityLabel("Server")
                .onAppear { if server.isEmpty { server = model.serverAddress } }
                .onChange(of: model.serverAddress) { _, address in server = address }
            Button("Server verwenden") {
                let address = server
                Task { await model.useServer(address) }
            }
            .disabled(server.trimmed.isEmpty || server.trimmed == model.serverAddress || model.isBusy)
            if model.activeMembership?.isLocal == false {
                Button {
                    Task { await model.reconnect() }
                } label: {
                    Label("Verbindung aktualisieren", systemImage: "arrow.clockwise")
                }
                .disabled(model.isBusy)
            }
        } header: {
            FormHeader("Server")
        } footer: {
            Text(model.hasServer
                ? LocalizedStringKey("Vorgabe für neue Listen. Gespeicherte Listen behalten ihren Server. Ohne http(s):// probiert die App zuerst https, dann http (http nur im Heimnetz).")
                : LocalizedStringKey("Ohne Server bleiben deine Listen nur auf diesem iPhone (ohne Backup). Mit Server lassen sie sich teilen; vorhandene Listen kannst du dorthin übertragen. Ohne http(s):// probiert die App zuerst https, dann http (http nur im Heimnetz)."))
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
