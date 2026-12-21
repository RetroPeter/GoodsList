import SwiftUI
import UIKit

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @AppStorage("appearance") private var appearance = Appearance.system
    @AppStorage(AppLanguage.storageKey) private var language = AppLanguage.current.rawValue

    var body: some View {
        Group {
            if model.hasLists {
                GoodsListView()
            } else {
                WelcomeView()
            }
        }
        .font(.sans(.body))
        .tint(Palette.ink)
        .preferredColorScheme(appearance.scheme)
        // SwiftUI texts follow this locale; loc() reads the same setting.
        .environment(\.locale, Locale(identifier: language))
        // Rebuilt on a language change: texts made with loc() follow too.
        .id(language)
        .errorAlert()
        .uploadOffer()
    }
}

/// First start in the style of Codex Culinarium: everything centered, look and language at the bottom.
struct WelcomeView: View {
    @EnvironmentObject private var model: AppModel
    @State private var showingJoin = false

    var body: some View {
        ZStack {
            Palette.background.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 18) {
                    StackedLogo()
                        .padding(.top, 32)
                    Text("Die gemeinsame Einkaufsliste für Familie oder WG. Trag deinen Namen und deinen Server ein.")
                        .font(.sans(.body))
                        .foregroundStyle(Palette.muted)
                        .multilineTextAlignment(.center)
                    BorderField(label: "Dein Name", hint: "Steht bei den Einträgen, die du hinzufügst", text: $model.authorName)
                        .textInputAutocapitalization(.words)
                        .onChange(of: model.authorName) { _, value in
                            UserDefaults.standard.set(value, forKey: "authorName")
                        }
                    BorderField(
                        label: "Server",
                        hint: "Ohne http(s):// probiert die App zuerst https, dann http.",
                        text: $model.serverAddress
                    )
                    .textInputAutocapitalization(.never)
                    .keyboardType(.URL)
                    .autocorrectionDisabled()
                    Button {
                        Task { await model.createList(name: loc("Einkaufsliste")) }
                    } label: {
                        HStack {
                            if model.isBusy { ProgressView().tint(Palette.onButton) }
                            Text("Neue Liste erstellen")
                        }
                        .font(.sans(.headline, .semibold))
                        .foregroundStyle(Palette.onButton)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(Palette.button, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(model.isBusy || model.serverAddress.trimmed.isEmpty)
                    .opacity(model.serverAddress.trimmed.isEmpty ? 0.5 : 1)
                    Button("Einer Liste beitreten") { showingJoin = true }
                        .font(.sans(.subheadline, .semibold))
                        .foregroundStyle(Palette.ink)
                    VStack(spacing: 6) {
                        Text("Kein Server? Kein Problem.")
                            .foregroundStyle(Palette.muted)
                        Button("Ohne Server nutzen") { model.createLocalList(name: loc("Einkaufsliste")) }
                            .font(.sans(.headline, .semibold))
                            .foregroundStyle(Palette.ink)
                            .disabled(model.isBusy)
                        Text("Deine Listen bleiben nur auf diesem iPhone und sind in keinem Backup enthalten: Beim Löschen der App oder einem Gerätewechsel gehen sie verloren. Einen Server kannst du später in den Einstellungen eintragen.")
                            .font(.sans(.footnote))
                            .foregroundStyle(Palette.muted)
                            .multilineTextAlignment(.center)
                    }
                    .padding(.top, 8)
                    LookControls()
                        .padding(.top, 8)
                        .padding(.bottom, 24)
                }
                .frame(maxWidth: 480)
                .padding(.horizontal, 24)
                .frame(maxWidth: .infinity)
            }
        }
        .sheet(isPresented: $showingJoin) {
            JoinSheet()
        }
    }
}

/// Text field with its label on the border and the text in the middle, as in Codex Culinarium.
struct BorderField: View {
    let label: LocalizedStringKey
    let hint: LocalizedStringKey
    @Binding var text: String

    var body: some View {
        VStack(spacing: 6) {
            TextField("", text: $text)
                .multilineTextAlignment(.center)
                .font(.sans(.body))
                .foregroundStyle(Palette.ink)
                .padding(.horizontal, 14)
                .frame(minHeight: 52)
                .background(Palette.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Palette.line))
                .overlay(alignment: .top) {
                    Text(label)
                        .font(.sans(.caption, .medium))
                        .foregroundStyle(Palette.muted)
                        .padding(.horizontal, 6)
                        .background(Palette.background)
                        .offset(y: -8)
                        .accessibilityHidden(true)
                }
                .accessibilityLabel(label)
            Text(hint)
                .font(.sans(.footnote))
                .foregroundStyle(Palette.muted)
                .multilineTextAlignment(.center)
        }
        .padding(.top, 8)
    }
}

/// Join with a code, a share link, a bundle link or a goodslist:// link.
struct JoinSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var input = ""

    var body: some View {
        NavigationStack {
            AppForm {
                Section {
                    TextField("Code oder Einladungslink", text: $input, axis: .vertical)
                        .lineLimit(1...4)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button {
                        if let text = UIPasteboard.general.string { input = text }
                    } label: {
                        Label("Aus Zwischenablage einfügen", systemImage: "doc.on.clipboard")
                    }
                } footer: {
                    Text("Ein Einladungslink enthält den Server. Bei einem reinen Code wird der Server verwendet, den du zuvor eingetragen hast. Ein Bündel-Link fügt mehrere Listen auf einmal hinzu.")
                }
                Section {
                    Button("Beitreten") {
                        let text = input
                        Task {
                            await model.join(input: text)
                            if model.errorMessage == nil { dismiss() }
                        }
                    }
                    .disabled(input.trimmed.isEmpty || model.isBusy)
                }
            }
            .navigationTitle("Beitreten")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Schließen") { dismiss() }
                }
            }
            .errorAlert()
        }
        .presentationDetents([.medium, .large])
    }
}

struct NewListSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var local = false

    var body: some View {
        NavigationStack {
            AppForm {
                Section("Name der neuen Liste") {
                    TextField("z. B. Wochenende", text: $name)
                }
                // Without a server every new list stays on this device.
                if model.hasServer {
                    Section {
                        Toggle("Nur auf diesem iPhone (ohne Server)", isOn: $local)
                    }
                }
                Section {
                    Button("Liste erstellen") {
                        let title = name
                        if local || !model.hasServer {
                            model.createLocalList(name: title)
                            dismiss()
                            return
                        }
                        Task {
                            await model.createList(name: title)
                            if model.errorMessage == nil { dismiss() }
                        }
                    }
                    .disabled(name.trimmed.isEmpty || model.isBusy)
                }
            }
            .navigationTitle("Neue Liste")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Schließen") { dismiss() }
                }
            }
            .errorAlert()
        }
        .presentationDetents([.medium])
    }
}
