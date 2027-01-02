import SwiftUI

enum ActiveSheet: Identifiable {
    case settings
    case share
    case add
    case photo
    case library
    case newList
    case join
    case editItem(ShoppingItem)
    case viewPhoto(String)

    var id: String {
        switch self {
        case .settings: return "settings"
        case .share: return "share"
        case .add: return "add"
        case .photo: return "photo"
        case .library: return "library"
        case .newList: return "newList"
        case .join: return "join"
        case .editItem(let item): return "edit-\(item.id)"
        case .viewPhoto(let name): return "photo-\(name)"
        }
    }
}

struct GoodsListView: View {
    @EnvironmentObject private var model: AppModel
    @AppStorage("swipeGestures") private var swipeGestures = true
    @AppStorage(TextSize.switchKey) private var largeText = false
    @AppStorage(TextSize.sizeKey) private var textSize = TextSize.large.rawValue
    // Live reordering: the open items in their current drag order.
    @State private var dragId: Int?
    @State private var dragStart: [Int] = []
    @State private var localOrder: [Int]?
    @State private var rowHeights: [Int: CGFloat] = [:]
    @State private var sheet: ActiveSheet?
    @State private var showRename = false
    @State private var renamedTitle = ""
    @State private var showDelete = false

    /// 1 = usual size; large text enlarges the rows, the add button and the input masks.
    private var textScale: CGFloat { TextSize.scale(on: largeText, size: textSize) }

    var body: some View {
        NavigationStack {
            List {
                openSection
                doneSection
                emptySection
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .environment(\.textScale, textScale)
            // Room below the last row so the add button never covers it.
            .safeAreaInset(edge: .bottom, spacing: 0) { Color.clear.frame(height: 84 * textScale) }
            .overlay(alignment: .bottomTrailing) { addButton }
            .overlay(alignment: .bottom) { undoNotice }
            .scrollDisabled(dragId != nil)
            .background(Palette.background.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            // Like Codex Culinarium: the title sits on the parchment page, no bar.
            .toolbarBackground(Palette.background, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .modifier(HeaderItems(leading: listMenu, cloud: cloudButton, settings: settingsButton))
            .sheet(item: $sheet) { active in
                sheetContent(active).environment(\.textScale, textScale)
            }
            .alert("Liste umbenennen", isPresented: $showRename) {
                TextField("Listenname", text: $renamedTitle)
                Button("Abbrechen", role: .cancel) {}
                Button("Speichern") { Task { await model.rename(renamedTitle) } }
            }
            .alert("Liste wirklich löschen?", isPresented: $showDelete) {
                Button("Abbrechen", role: .cancel) {}
                Button("Löschen", role: .destructive) { Task { await model.deleteActiveList() } }
            } message: {
                Text(model.isLocal
                     ? loc("Die Liste „%@“ wird mit allen Artikeln und Fotos von diesem iPhone gelöscht. Die Daten können nicht wiederhergestellt werden.", model.listName)
                     : loc("Die Liste „%@“ wird mit allen Artikeln und Fotos für alle Beteiligten endgültig gelöscht. Die Daten können nicht wiederhergestellt werden.", model.listName))
            }
            .refreshable {
                await model.reload()
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                VStack(spacing: 0) {
                    headerBar
                    offlineBanner
                }
            }
        }
    }

    // MARK: - Header

    private var settingsButton: some View {
        Button { sheet = .settings } label: {
            headerIcon("Settings", color: Palette.ink)
        }
        .accessibilityLabel("Einstellungen")
    }

    /// Counts, share and photos under the list name.
    private var headerBar: some View {
        HStack(spacing: 8) {
            Text(loc("%lld offen · %lld erledigt", model.openItems.count, model.doneItems.count))
                .font(.sans(.subheadline))
                .foregroundStyle(Palette.muted)
                .lineLimit(1)
            Spacer(minLength: 0)
            // A list on this iPhone has no code to share.
            if model.activeMembership?.isLocal == false {
                Button { sheet = .share } label: {
                    headerLabel("Teilen", systemImage: "square.and.arrow.up")
                }
            }
            Button { sheet = .library } label: {
                headerLabel("Fotos", systemImage: "photo")
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 4)
        .padding(.bottom, 10)
        .background(Palette.background)
    }

    private func headerLabel(_ title: LocalizedStringKey, systemImage: String) -> some View {
        Label(title, systemImage: systemImage)
            .font(.sans(.subheadline, .semibold))
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Palette.card, in: Capsule())
            .overlay(Capsule().stroke(Palette.line))
    }

    private enum Cloud {
        case done, syncing, offline

        var image: String {
            switch self {
            case .done: "CloudDone"
            case .syncing: "CloudSync"
            case .offline: "CloudOff"
            }
        }

        var label: LocalizedStringKey {
            switch self {
            case .done: "Verbunden"
            case .syncing: "Gleicht ab"
            case .offline: "Server nicht erreichbar"
            }
        }

        var color: Color {
            switch self {
            case .done: Palette.ok
            case .syncing: Palette.ink
            case .offline: Palette.muted
            }
        }
    }

    /// nil = the list lives only on this iPhone: nothing to sync, no cloud.
    private var cloud: Cloud? {
        if model.isLocal { return nil }
        if model.isOffline { return .offline }
        return model.isBusy || model.pendingCount > 0 ? .syncing : .done
    }

    /// Connection of a server list, as in Codex Culinarium; a tap loads the list again.
    @ViewBuilder private var cloudButton: some View {
        if let cloud {
            Button {
                if cloud == .offline {
                    model.errorMessage = model.offlineReason
                        ?? loc("Server nicht erreichbar – Änderungen werden später abgeglichen")
                }
                Task { await model.reload() }
            } label: {
                headerIcon(cloud.image, color: cloud.color)
            }
            .accessibilityLabel(cloud.label)
        }
    }

    /// A plain icon with a full-size tap area, as in Codex Culinarium.
    private func headerIcon(_ image: String, color: Color) -> some View {
        Image(image)
            .renderingMode(.template)
            .resizable()
            .frame(width: 26, height: 26)
            .foregroundStyle(color)
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
    }

    @ViewBuilder private var offlineBanner: some View {
        if model.isOffline {
            let count = model.pendingCount
            let message: String = model.offlineReason ?? (count == 0
                ? loc("Offline – Änderungen werden synchronisiert, sobald du verbunden bist.")
                : count == 1
                    ? loc("Offline – 1 Änderung wird synchronisiert, sobald du verbunden bist.")
                    : loc("Offline – %lld Änderungen werden synchronisiert, sobald du verbunden bist.", count))
            HStack(spacing: 8) {
                Image(systemName: "wifi.slash")
                Text(message)
                    .font(.sans(.footnote))
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.thinMaterial)
        }
    }

    // MARK: - Toolbar

    private var listMenu: some View {
        Menu {
            ForEach(model.memberships) { entry in
                Button {
                    model.select(entry.code)
                } label: {
                    if entry.code == model.activeCode {
                        Label(model.label(of: entry), systemImage: "checkmark")
                    } else {
                        Text(verbatim: model.label(of: entry))
                    }
                }
            }
            Divider()
            Button { sheet = .newList } label: { Label("Neue Liste …", systemImage: "plus") }
            Button { sheet = .join } label: { Label("Liste beitreten …", systemImage: "person.badge.plus") }
            Button {
                renamedTitle = model.listName
                showRename = true
            } label: { Label("Liste umbenennen", systemImage: "pencil") }
            if model.isLocal && model.hasServer {
                Button { model.offerUpload() } label: { Label("Auf Server übertragen", systemImage: "icloud.and.arrow.up") }
            }
            Divider()
            Button(role: .destructive) {
                showDelete = true
            } label: {
                Label(LocalizedStringKey(model.isLocal ? "Liste löschen" : "Liste verlassen und löschen"), systemImage: "trash")
            }
        } label: {
            // Same as the Android app: name of the current list, arrow.
            HStack(spacing: 6) {
                Text(model.listName)
                    .font(.serif(30, relativeTo: .largeTitle))
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.caption.weight(.bold))
            }
            .foregroundStyle(Palette.ink)
        }
        .accessibilityLabel("Listen")
    }

    // MARK: - Sections

    /// One rounded card per row, like the Android app.
    private func cardRow<Content: View>(dimmed: Bool = false, @ViewBuilder _ content: () -> Content) -> some View {
        content()
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(dimmed ? Palette.soft : Palette.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Palette.line))
            .opacity(dimmed ? 0.7 : 1)
            .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
    }

    private var addButton: some View {
        Button { sheet = .add } label: {
            Label("Hinzufügen", systemImage: "plus")
                .font(.sans(.headline, .semibold, scale: textScale))
                .foregroundStyle(Palette.onAccent)
                .padding(.horizontal, 22 * textScale)
                .padding(.vertical, 16 * textScale)
                .background(Palette.accent, in: Capsule())
                .shadow(color: .black.opacity(0.18), radius: 6, y: 3)
        }
        .padding(.trailing, 16)
        .padding(.bottom, 16)
        .accessibilityLabel("Hinzufügen")
    }

    /// "Removed ..." or "Moved to ..." with undo, above the add button; goes away by itself.
    @ViewBuilder private var undoNotice: some View {
        if let notice = model.notice {
            HStack(spacing: 12) {
                Text(verbatim: notice.message)
                    .font(.sans(.subheadline))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(2)
                Spacer(minLength: 0)
                Button("Rückgängig") { Task { await model.undo() } }
                    .font(.sans(.subheadline, .semibold))
                    .foregroundStyle(Palette.accentText)
                    .disabled(model.isBusy)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(Palette.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Palette.line))
            .shadow(color: .black.opacity(0.18), radius: 6, y: 3)
            .frame(maxWidth: 480)
            .padding(.horizontal, 16)
            .padding(.bottom, 84)
            .task(id: notice.id) {
                try? await Task.sleep(for: .seconds(10))
                if !Task.isCancelled { model.dismissNotice() }
            }
        }
    }

    @ViewBuilder private var openSection: some View {
        if !model.openItems.isEmpty {
            Section {
                ForEach(displayedOpen) { item in
                    row(item, handle: true)
                }
                Text("Tippen zum Abhaken · ✎ bearbeiten · ≡ ziehen zum Sortieren")
                    .font(.sans(.caption))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .multilineTextAlignment(.center)
                    .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            } header: {
                Text("Noch zu besorgen").sectionTitle()
            }
            .listSectionSeparator(.hidden)
        }
    }

    @ViewBuilder private var doneSection: some View {
        if !model.doneItems.isEmpty {
            Section {
                ForEach(model.doneItems) { item in
                    row(item, handle: false)
                }
            } header: {
                HStack {
                    Text(loc("Erledigt (%lld)", model.doneItems.count)).sectionTitle()
                    Spacer()
                    Button("Alle entfernen") {
                        Task { await model.clearDone() }
                    }
                    .font(.sans(.subheadline, .semibold))
                    .foregroundStyle(Palette.accentText)
                    .textCase(nil)
                }
            }
            .listSectionSeparator(.hidden)
        }
    }

    @ViewBuilder private var emptySection: some View {
        if model.items.isEmpty {
            if model.isLoaded {
                ContentUnavailableView(
                    "Noch nichts auf der Liste",
                    systemImage: "cart",
                    description: Text("Füge oben deine ersten Einkäufe hinzu.")
                )
                .listRowBackground(Color.clear)
            } else {
                HStack {
                    Spacer()
                    ProgressView()
                    Spacer()
                }
                .listRowBackground(Color.clear)
            }
        }
    }

    // MARK: - Rows and sheets

    private var displayedOpen: [ShoppingItem] {
        let open = model.openItems
        guard let ids = localOrder else { return open }
        let byId = Dictionary(open.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let mapped = ids.compactMap { byId[$0] }
        return mapped.count == open.count ? mapped : open
    }

    /// The handle follows the finger: neighbours swap places as it passes them.
    private func dragChanged(_ item: ShoppingItem, _ dy: CGFloat) {
        if dragId == nil {
            dragId = item.id
            dragStart = model.openItems.map(\.id)
        }
        guard dragId == item.id, let start = dragStart.firstIndex(of: item.id) else { return }
        var index = start
        var rest = dy
        if dy > 0 {
            while index < dragStart.count - 1 {
                let h = rowHeights[dragStart[index + 1]] ?? 74
                guard rest > h / 2 else { break }
                rest -= h
                index += 1
            }
        } else {
            while index > 0 {
                let h = rowHeights[dragStart[index - 1]] ?? 74
                guard -rest > h / 2 else { break }
                rest += h
                index -= 1
            }
        }
        var order = dragStart
        order.insert(order.remove(at: start), at: index)
        if localOrder != order {
            withAnimation(.easeInOut(duration: 0.18)) { localOrder = order }
        }
    }

    private func dragEnded(_ item: ShoppingItem) {
        guard dragId == item.id else { return }
        let order = localOrder
        let unchanged = order == nil || order == dragStart
        dragId = nil
        if unchanged {
            localOrder = nil
            return
        }
        Task {
            await model.applyOrder(moved: item.id, order: order ?? [])
            localOrder = nil
        }
    }

    private func row(_ item: ShoppingItem, handle: Bool) -> some View {
        cardRow(dimmed: item.done) {
            ItemRow(
                item: item,
                showsHandle: handle,
                onDrag: { dragChanged(item, $0) },
                onDrop: { dragEnded(item) },
                toggle: { Task { await model.toggle(item) } },
                edit: { sheet = .editItem(item) },
                remove: { Task { await model.delete(item) } },
                showPhoto: {
                    if let photo = item.photo { sheet = .viewPhoto(photo.name) }
                }
            )
        }
        .scaleEffect(dragId == item.id ? 1.03 : 1)
        .shadow(color: .black.opacity(dragId == item.id ? 0.22 : 0), radius: 8, y: 3)
        .zIndex(dragId == item.id ? 1 : 0)
        .background(GeometryReader { proxy in
            Color.clear.onAppear { rowHeights[item.id] = proxy.size.height + 8 }
        })
        .swipeActions(edge: .trailing) {
            if swipeGestures {
                Button(role: .destructive) {
                    Task { await model.delete(item) }
                } label: {
                    Label("Löschen", systemImage: "trash")
                }
            }
        }
        .swipeActions(edge: .leading) {
            if swipeGestures {
                Button {
                    sheet = .editItem(item)
                } label: {
                    Label("Bearbeiten", systemImage: "pencil")
                }
                .tint(.blue)
            }
        }
    }

    @ViewBuilder private func sheetContent(_ active: ActiveSheet) -> some View {
        switch active {
        case .settings:
            SettingsView()
        case .share:
            ShareView()
        case .add:
            AddItemSheet(openPhoto: { sheet = .photo }, openLibrary: { sheet = .library })
        case .photo:
            PhotoAddSheet()
        case .library:
            LibrarySheet()
        case .newList:
            NewListSheet()
        case .join:
            JoinSheet()
        case .editItem(let item):
            ItemEditSheet(item: item)
        case .viewPhoto(let name):
            FullPhotoView(name: name)
        }
    }
}

extension Text {
    func sectionTitle() -> some View {
        self.font(.serif(18, relativeTo: .headline))
            .foregroundStyle(Palette.ink)
            .textCase(nil)
    }
}

struct ItemRow: View {
    let item: ShoppingItem
    let showsHandle: Bool
    var onDrag: (CGFloat) -> Void = { _ in }
    var onDrop: () -> Void = {}
    let toggle: () -> Void
    let edit: () -> Void
    let remove: () -> Void
    let showPhoto: () -> Void

    @Environment(\.textScale) private var scale
    @Environment(\.horizontalSizeClass) private var sizeClass

    /// The two largest sizes put amount and author on lines of their own.
    private var stacked: Bool { scale >= TextSize.larger.factor }
    /// On an iPhone they leave no room beside the name either: the buttons get a line of their own and grow with it.
    private var buttonsBelow: Bool { stacked && sizeClass == .compact }

    var body: some View {
        if scale == 1 {
            HStack(spacing: 6) {
                tapTarget {
                    HStack(spacing: 12) {
                        badge
                        VStack(alignment: .leading, spacing: 2) {
                            name
                            author
                        }
                        Spacer(minLength: 0)
                        amount
                    }
                }
                buttons(scale: 1)
            }
        } else {
            // Large text: the name keeps the whole line, amount and author follow below it.
            VStack(alignment: .trailing, spacing: 0) {
                HStack(spacing: 6) {
                    tapTarget {
                        HStack(spacing: 12) {
                            badge
                            VStack(alignment: .leading, spacing: 6) {
                                name
                                if stacked {
                                    amount
                                    author
                                } else {
                                    ViewThatFits(in: .horizontal) {
                                        HStack(spacing: 8) {
                                            amount
                                            author
                                        }
                                        VStack(alignment: .leading, spacing: 4) {
                                            amount
                                            author
                                        }
                                    }
                                }
                            }
                            Spacer(minLength: 0)
                        }
                    }
                    if !buttonsBelow { buttons(scale: 1) }
                }
                if buttonsBelow {
                    HStack(spacing: 6) { buttons(scale: 1 + (scale - 1) / 2) }
                }
            }
        }
    }

    /// Tap = check off / back on; VoiceOver reads badge, name and amount as one button.
    private func tapTarget(@ViewBuilder _ content: () -> some View) -> some View {
        content()
            .contentShape(Rectangle())
            .onTapGesture { toggle() }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
    }

    private var name: some View {
        Text(item.text)
            .font(.sans(.body, .semibold, scale: scale))
            .foregroundStyle(item.done ? Palette.muted : Palette.ink)
            .strikethrough(item.done)
    }

    @ViewBuilder private var author: some View {
        if let author = item.author, !author.isEmpty {
            Text("Hinzugefügt von \(author)")
                .font(.sans(.caption, scale == 1 ? .regular : .medium, scale: scale))
                .foregroundStyle(Palette.muted)
        }
    }

    @ViewBuilder private var amount: some View {
        if let amount = item.amount {
            Text(amount)
                .font(.sans(.subheadline, .semibold, scale: scale))
                .foregroundStyle(item.done ? Palette.muted : Palette.accentText)
                .lineLimit(1)
                .padding(.horizontal, 10 * scale)
                .padding(.vertical, 3 * scale)
                .overlay(Capsule().stroke(item.done ? Palette.line : Palette.accent))
        }
    }

    @ViewBuilder private func buttons(scale: CGFloat) -> some View {
        iconButton("pencil", label: "Bearbeiten", scale: scale, action: edit)
        iconButton("trash", label: "Löschen", scale: scale, action: remove)
        if showsHandle {
            Image(systemName: "line.3.horizontal")
                .font(.system(.body, scale: scale))
                .foregroundStyle(.secondary)
                .frame(width: 36 * scale, height: 40 * scale)
                .contentShape(Rectangle())
                .highPriorityGesture(
                    DragGesture(minimumDistance: 1, coordinateSpace: .global)
                        .onChanged { onDrag($0.translation.height) }
                        .onEnded { _ in onDrop() }
                )
                .accessibilityLabel("Verschieben")
        }
    }

    private func iconButton(_ symbol: String, label: LocalizedStringKey, scale: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(.body, scale: scale))
                .foregroundStyle(.secondary)
                .frame(width: 36 * scale, height: 40 * scale)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(label)
    }

    @ViewBuilder private var badge: some View {
        if let photo = item.photo {
            PhotoThumb(name: photo.name, useThumb: true, size: 52 * scale)
                .onTapGesture { showPhoto() }
                .accessibilityLabel("Foto ansehen")
                .accessibilityAddTraits(.isButton)
        } else if item.done {
            Image(systemName: "checkmark")
                .font(.system(.headline, scale: scale))
                .foregroundStyle(Palette.onButton)
                .frame(width: 44 * scale, height: 44 * scale)
                .background(Palette.button, in: Circle())
        } else {
            // No emoji known: first letter, so the column stays aligned.
            Text(item.emoji.flatMap { $0.isEmpty ? nil : $0 } ?? String(item.text.prefix(1)).uppercased())
                .font(.system(.title3, scale: scale))
                .frame(width: 44 * scale, height: 44 * scale)
                .background(Palette.soft, in: Circle())
        }
    }
}

/// Opened by the add button: text with suggestions, emoji, photo.
struct AddItemSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let openPhoto: () -> Void
    let openLibrary: () -> Void
    @Environment(\.textScale) private var scale
    @State private var text = ""
    @State private var amount = ""
    @State private var showEmoji = false
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            AppForm {
                Section {
                    HStack(spacing: 10) {
                        TextField("z. B. Milch, Brot, Äpfel", text: $text, axis: .vertical)
                            .lineLimit(1...3)
                            .submitLabel(.done)
                            .focused($focused)
                            .onSubmit { add() }
                        Button { showEmoji = true } label: { Image(systemName: "face.smiling").font(.system(.title3, scale: scale)) }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Emoji einfügen")
                        Button { openPhoto() } label: { Image(systemName: "camera").font(.system(.title3, scale: scale)) }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Foto hinzufügen")
                    }
                    suggestionRow
                } footer: {
                    if amount.trimmed.isEmpty {
                        Text("Mehrere Artikel mit Komma oder Zeilenumbruch trennen. Ein Emoji am Anfang bestimmt das Symbol.")
                    } else {
                        Text("Mit Menge wird der Text ein Eintrag.")
                    }
                }
                AmountSection(amount: $amount)
                if !model.rememberedPhotos.isEmpty {
                    Section {
                        Button { openLibrary() } label: {
                            Label("Gemerkte Fotos (\(model.rememberedPhotos.count))", systemImage: "photo.stack")
                        }
                    }
                }
            }
            .font(.sans(.body, scale: scale))
            .navigationTitle("Artikel hinzufügen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Abbrechen") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Hinzufügen") { add() }
                        .disabled(text.trimmed.isEmpty || model.isBusy)
                }
            }
            .onAppear { focused = true }
            .sheet(isPresented: $showEmoji) {
                EmojiPickerSheet { emoji in text += emoji }
            }
            .dialogHost()
        }
        .presentationDetents([.medium, .large])
    }

    @ViewBuilder private var suggestionRow: some View {
        let suggestions = Suggestions.suggest(text, words: model.words)
        if !suggestions.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(suggestions) { word in
                        Button {
                            text = Suggestions.apply(word.word, to: text)
                        } label: {
                            Text(((word.emoji ?? "") + " " + word.word).trimmed)
                                .font(.sans(.subheadline, scale: scale))
                                .padding(.horizontal, 12 * scale)
                                .padding(.vertical, 6 * scale)
                                .background(.thinMaterial, in: Capsule())
                        }
                        .buttonStyle(.borderless)
                    }
                }
            }
        }
    }

    private func add() {
        let value = text.trimmed
        guard !value.isEmpty else { return }
        let units = amount
        dismiss()
        Task { await model.addItems(value, amount: units) }
    }
}

struct ItemEditSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let item: ShoppingItem
    @Environment(\.textScale) private var scale
    @State private var text = ""
    @State private var amount = ""
    @State private var showEmoji = false
    @State private var targetCode = ""
    @State private var rememberPhoto = false

    /// Another list is chosen: saving moves the item there.
    private var target: Membership? {
        targetCode == model.activeCode ? nil : model.listsOnActiveServer.first { $0.code == targetCode }
    }

    /// Only a photo may go without a text, and only while it is not remembered.
    private var valid: Bool {
        !text.trimmed.isEmpty || (item.photo != nil && !rememberPhoto)
    }

    var body: some View {
        NavigationStack {
            AppForm {
                Section {
                    HStack {
                        TextField("Artikel", text: $text)
                        Button { showEmoji = true } label: { Image(systemName: "face.smiling").font(.system(.title3, scale: scale)) }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Emoji einfügen")
                    }
                } footer: {
                    Text("Ohne eigenes Emoji wird das Symbol passend zum Namen gewählt.")
                }
                AmountSection(amount: $amount)
                if model.listsOnActiveServer.count > 1 { listSection }
                if item.photo != nil { photoSection }
            }
            .font(.sans(.body, scale: scale))
            .navigationTitle("Artikel bearbeiten")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                text = item.text
                amount = item.amount ?? ""
                targetCode = model.activeCode ?? ""
                rememberPhoto = model.isRemembered(item)
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Abbrechen") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(LocalizedStringKey(target == nil ? "Speichern" : "Verschieben")) { save() }
                        .disabled(!valid || model.isBusy)
                }
            }
            .sheet(isPresented: $showEmoji) {
                EmojiPickerSheet { emoji in text = emoji + " " + text }
            }
            .dialogHost()
        }
        .presentationDetents([.medium, .large])
    }

    private var listSection: some View {
        Section {
            Picker("Liste", selection: $targetCode) {
                ForEach(model.listsOnActiveServer) { entry in
                    Text(verbatim: entry.name).tag(entry.code)
                }
            }
        }
    }

    private var photoSection: some View {
        Section {
            Toggle(LocalizedStringKey(target == nil ? "Foto für später merken" : "Foto auf der Zielliste merken"), isOn: $rememberPhoto)
        } footer: {
            if target != nil {
                Text("Die Fotobibliothek der bisherigen Liste bleibt erhalten.")
            } else {
                Text("Ein gemerktes Foto braucht eine Beschriftung.")
            }
        }
    }

    private func save() {
        let value = text
        let units = amount
        let remember = item.photo == nil ? nil : rememberPhoto
        Task {
            if let target {
                if await model.move(item, to: target, text: value, amount: units, rememberPhoto: remember) { dismiss() }
            } else {
                await model.edit(item, text: value, amount: units, rememberPhoto: remember)
                if model.errorMessage == nil { dismiss() }
            }
        }
    }
}

/// Optional amount with quick-select units: a tap appends the unit, another unit replaces it.
struct AmountSection: View {
    @Binding var amount: String
    @Environment(\.textScale) private var scale

    var body: some View {
        Section("Menge (optional)") {
            TextField("z. B. 2 kg", text: $amount)
                .autocorrectionDisabled()
                .onChange(of: amount) { _, new in
                    if new.count > Amount.maxLength { amount = String(new.prefix(Amount.maxLength)) }
                }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Amount.units, id: \.self) { unit in
                        Button { amount = Amount.withUnit(amount, unit) } label: {
                            Text(unit)
                                .font(.sans(.subheadline, scale: scale))
                                .padding(.horizontal, 12 * scale)
                                .padding(.vertical, 6 * scale)
                                .background(.thinMaterial, in: Capsule())
                        }
                        .buttonStyle(.borderless)
                    }
                }
            }
        }
    }
}

/// List name, then two separate buttons: connection and settings. iOS 26
/// wraps toolbar items in glass capsules; the header draws its own buttons.
private struct HeaderItems<Leading: View, Cloud: View, Settings: View>: ViewModifier {
    let leading: Leading
    let cloud: Cloud
    let settings: Settings

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.toolbar {
                ToolbarItem(placement: .topBarLeading) { leading }
                    .sharedBackgroundVisibility(.hidden)
                ToolbarItem(placement: .topBarTrailing) { cloud }
                    .sharedBackgroundVisibility(.hidden)
                ToolbarSpacer(.fixed, placement: .topBarTrailing)
                ToolbarItem(placement: .topBarTrailing) { settings }
                    .sharedBackgroundVisibility(.hidden)
            }
        } else {
            content.toolbar {
                ToolbarItem(placement: .topBarLeading) { leading }
                ToolbarItem(placement: .topBarTrailing) { cloud }
                ToolbarItem(placement: .topBarTrailing) { settings }
            }
        }
    }
}
