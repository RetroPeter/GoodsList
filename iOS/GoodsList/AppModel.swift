import Foundation
import Network
import SwiftUI
import UIKit

@MainActor
final class AppModel: ObservableObject {
    /// Server of new lists; on the welcome screen the address being typed.
    @Published var serverAddress: String = UserDefaults.standard.string(forKey: "serverAddress") ?? ""
    @Published private(set) var memberships: [Membership] = []
    @Published private(set) var activeCode: String?
    @Published var listName = ""
    /// What the user sees: the last server state with the pending changes on top.
    @Published var items: [ShoppingItem] = []
    @Published private(set) var isOffline = false
    /// Offline for a reason worth telling: another service answers, or the certificate is not trusted.
    @Published private(set) var offlineReason: String?
    @Published private(set) var pendingCount = 0
    @Published var rememberedPhotos: [RememberedPhoto] = []
    @Published var revision = 0
    @Published var isLoaded = false
    @Published var isBusy = false
    @Published var errorMessage: String?
    /// A question to the user, shown by the topmost screen; see `DialogHost`.
    @Published var prompt: Prompt?
    /// Counts joins: the join sheet closes after one.
    @Published private(set) var joinCount = 0
    /// The prompt on screen, by id.
    @Published var shownPrompt: String?
    /// Screens that can show messages and prompts, bottom to top; see `DialogHost`.
    @Published var screens: [UUID] = []
    @Published var authorName: String = UserDefaults.standard.string(forKey: "authorName") ?? ""
    /// The server's word list; before one was reached, the list shipped with the app.
    @Published var words: [Word] = Suggestions.bundled?.words ?? [] {
        didSet { queue?.words = words }
    }
    @Published var emojiCatalog: [EmojiEntry] = []
    @Published var emojiCatalogFailed = false
    /// Lists kept only on this device, offered for a move to the server; nil = no question open.
    @Published var uploadOffer: [Membership]?
    @Published private(set) var isUploading = false
    /// The last removal or move in the open list, offered for undo.
    @Published private(set) var notice: UndoNotice?

    /// What /info of the open list's server says about its public addresses.
    private var metadata: (server: URL, api: URL?, share: URL?)?
    /// What to repeat once the certificate in question is trusted.
    private var certRetry: (() async -> Void)?
    /// Certificates declined since the app started: only an action of the user asks again.
    private var declinedCerts: Set<String> = []
    private var wordsHash: String? = Suggestions.bundled?.hash
    private var pollingTask: Task<Void, Never>?
    private let imageCache = NSCache<NSString, UIImage>()

    /// Saved copy and pending changes of the active list (a local list itself).
    private var queue: ListQueue?
    private let pathMonitor = NWPathMonitor()

    var hasLists: Bool { !memberships.isEmpty }
    var openItems: [ShoppingItem] { items.filter { !$0.done } }
    var doneItems: [ShoppingItem] { items.filter { $0.done } }
    var activeMembership: Membership? { memberships.first { $0.code == activeCode } }
    /// The open list lives only on this device.
    var isLocal: Bool { activeMembership?.isLocal == true }
    /// A server was chosen (typed addresses count once a list was created or joined there).
    var hasServer: Bool { !(UserDefaults.standard.string(forKey: "serverAddress") ?? "").isEmpty }
    private var trimmedAuthor: String { authorName.trimmed }
    /// The keychain could not be read yet: nothing is saved over the lists in it.
    private var membershipsUnread = false

    init() {
        loadMemberships()
        pathMonitor.pathUpdateHandler = { [weak self] path in
            // Bind self strongly only for this call: no retain cycle, and no
            // captured var inside the Task.
            guard path.status == .satisfied, let self else { return }
            APIClient.networkMayHaveChanged()
            Task { @MainActor in self.connectionAvailable() }
        }
        pathMonitor.start(queue: DispatchQueue(label: "GoodsList.network"))
    }

    /// The saved lists, plus any added while they could not be read.
    private func loadMemberships() {
        let json: String?
        do {
            json = try KeychainStore.read(account: "memberships")
        } catch {
            membershipsUnread = true
            return
        }
        let added = memberships
        if let data = json?.data(using: .utf8),
           let saved = try? JSONDecoder().decode([Membership].self, from: data) {
            // The memberships live in the keychain and outlive a reinstall; the
            // lists kept only on this device do not: drop those whose data is gone.
            memberships = saved.filter { !$0.isLocal || OfflineStore.exists(server: LocalLists.server, code: $0.code) }
            memberships += added.filter { new in !memberships.contains { $0.code == new.code } }
        }
        // Up to 1.5.6 all lists shared the one saved server.
        if let server = savedServer?.absoluteString {
            for index in memberships.indices where !memberships[index].isLocal && memberships[index].server == nil {
                memberships[index].server = server
            }
        }
        if membershipsUnread {
            membershipsUnread = false
            if !added.isEmpty { return persist() }
        }
        let stored = UserDefaults.standard.string(forKey: "activeCode")
        activeCode = memberships.first(where: { $0.code == stored })?.code ?? memberships.first?.code
        showMembershipName()
        if activeCode != nil {
            loadCache()
            Task { await connect() }
        }
    }

    // MARK: - Offline buffer

    /// Cache key of a list: its server, or the stand-in for lists without one.
    private func cacheServer(for code: String) -> String? {
        guard let list = memberships.first(where: { $0.code == code }) else { return nil }
        return list.isLocal ? LocalLists.server : list.server
    }

    private var cacheServer: String? { activeCode.flatMap(cacheServer(for:)) }

    private func applyOverlay() {
        guard let queue else { return }
        let view = queue.view(name: activeMembership?.name ?? "")
        items = view.items
        rememberedPhotos = view.photos
        listName = view.name
        revision = view.revision
        pendingCount = queue.ops.count
    }

    /// Before the list is loaded, its title comes from the saved membership.
    private func showMembershipName() {
        listName = activeMembership?.name ?? ""
    }

    /// Opens the saved copy of the active list and shows it right away.
    private func loadCache() {
        guard let code = activeCode, let server = cacheServer else { return }
        let queue = ListQueue(server: server, code: code)
        queue.words = words
        self.queue = queue
        if queue.unreadable {
            errorMessage = OfflineStore.Unreadable().localizedDescription
            return
        }
        if queue.snapshot != nil { isLoaded = true }
        queue.cleanPhotos()
        applyOverlay()
    }

    private func resetListState() {
        pollingTask?.cancel()
        pollingTask = nil
        queue = nil
        items = []
        rememberedPhotos = []
        revision = 0
        isLoaded = false
        isOffline = false
        offlineReason = nil
        pendingCount = 0
        notice = nil
    }

    /// Only called inside `enqueue`, where the queue exists.
    private func allocTempId() -> Int {
        queue?.newTempId() ?? -1
    }

    /// A change made here: kept on the device at once, sent as soon as the
    /// server answers (a local list has no server: the change is just kept).
    private func enqueue(_ change: ([PendingOp]) -> [PendingOp]) {
        guard let queue, !isUploading else { return }
        if !queue.change(change) {
            errorMessage = queue.unreadable
                ? OfflineStore.Unreadable().localizedDescription
                : loc("Die Änderung konnte auf diesem Gerät nicht gespeichert werden (Speicher voll?).")
        }
        if queue.isLocal { isLoaded = true }
        applyOverlay()
    }

    /// After a local change: send it right away when connected, otherwise it stays queued.
    private func syncAfterChange() async {
        do {
            try await refresh()
        } catch {
            report(error)
        }
    }

    private func report(_ error: Error) {
        switch SyncFailure.of(error) {
        case .cancelled: return
        case .offline, .wrongServer, .untrusted: return // the offline banner tells
        case .listGone, .rateLimited, .other: errorMessage = friendlyMessage(error)
        }
    }

    private func connectionAvailable() {
        guard activeCode != nil, isOffline || queue?.ops.isEmpty == false else { return }
        Task {
            try? await refresh()
            if metadata?.server != activeServer { await loadMetadata() }
        }
    }

    /// The app came back to the foreground.
    func appBecameActive() {
        APIClient.networkMayHaveChanged()
        if membershipsUnread { loadMemberships() }
        guard activeCode != nil else { return }
        Task { try? await refresh() }
    }

    /// Sends the queued changes of the active list, oldest first.
    private func flush(_ client: APIClient) async throws {
        guard let queue else { return }
        let report = try await queue.flush(client, isCurrent: { [weak self] in self?.queue === queue }) { [weak self] in
            if self?.queue === queue { self?.applyOverlay() }
        }
        show(report)
    }

    private func show(_ report: ListQueue.Report) {
        if report.dropped > 0 {
            errorMessage = report.dropped == 1
                ? loc("1 Änderung konnte nicht übernommen werden.")
                : loc("%lld Änderungen konnten nicht übernommen werden.", report.dropped)
        } else if report.photoLimit {
            errorMessage = AppError.friendly("photo_limit")
        } else if report.pausedSeconds > 0 {
            errorMessage = loc("Der Server bremst gerade: Der Rest wird in %lld Minuten abgeglichen.", (report.pausedSeconds + 59) / 60)
        }
    }

    // MARK: - Server address

    private static func url(_ address: String) -> URL? { Links.serverCandidates(address).first }

    /// The server of new lists, once one is in use.
    private var savedServer: URL? { UserDefaults.standard.string(forKey: "serverAddress").flatMap(Self.url) }

    /// The open list's server; without such a list the one of new lists.
    private var activeServer: URL? {
        guard let active = activeMembership, !active.isLocal else { return savedServer }
        return active.server.flatMap(Self.url)
    }

    /// Every server in use, the one of new lists first.
    var knownServers: [URL] {
        var servers = savedServer.map { [$0] } ?? []
        for list in memberships where !list.isLocal {
            if let url = list.server.flatMap(Self.url), !servers.contains(url) { servers.append(url) }
        }
        return servers
    }

    /// Where lists kept only on this device can move.
    var uploadServer: URL? { knownServers.first }

    /// Name of a list, with its server when the lists are on several.
    func label(of list: Membership) -> String {
        guard knownServers.count > 1, let server = list.server else { return list.name }
        return "\(list.name) · \(Links.label(server))"
    }

    /// Preselected server for a new list or a plain code: the open list's.
    var suggestedServer: String { (hasLists ? activeServer?.absoluteString : nil) ?? serverAddress }

    /// The server a typed address means: one already in use (then it works offline too), else the one found there.
    private func server(typed address: String) async throws -> URL {
        let candidates = Links.serverCandidates(address)
        if let known = candidates.first(where: knownServers.contains) { return known }
        return try await ServerFinder.probe(candidates)
    }

    /// The API behind the address of a web link.
    private func server(behind link: URL) async throws -> URL {
        if knownServers.contains(link) { return link }
        if let metadata, metadata.share == link { return metadata.server }
        return try await ServerFinder.api(behind: link)
    }

    /// Privacy notice of the open list's server, nil without a server or notice.
    func privacyText() async -> String? {
        guard let base = activeServer else { return nil }
        return try? await APIClient(baseURL: base).privacyText(language: AppLanguage.current.rawValue)
    }

    private func current() throws -> APIClient {
        guard let code = activeCode else { throw AppError.message(loc("Keine Liste ausgewählt.")) }
        guard let server = activeServer else { throw AppError.invalidURL }
        return APIClient(baseURL: server, listCode: code)
    }

    /// `server` is used for new lists from now on.
    private func adopt(server: URL) {
        let hadServer = hasServer
        serverAddress = server.absoluteString
        UserDefaults.standard.set(serverAddress, forKey: "serverAddress")
        // A server for the first time: the lists kept on this device may move there (asks first).
        let local = memberships.filter(\.isLocal)
        if !hadServer && !local.isEmpty { uploadOffer = local }
    }

    // MARK: - Memberships

    private func persist() {
        guard !membershipsUnread else { return }
        if memberships.isEmpty {
            KeychainStore.delete(account: "memberships")
            UserDefaults.standard.removeObject(forKey: "activeCode")
            return
        }
        if let data = try? JSONEncoder().encode(memberships),
           let json = String(data: data, encoding: .utf8) {
            try? KeychainStore.save(json, account: "memberships")
        }
        UserDefaults.standard.set(activeCode, forKey: "activeCode")
    }

    private func addMemberships(_ new: [Membership], activate: String?) {
        for entry in new {
            let code = Links.normalizeCode(entry.code) ?? entry.code
            if let index = memberships.firstIndex(where: { $0.code == code }) {
                memberships[index].name = entry.name
                if let server = entry.server { relocate(index, to: server) }
            } else {
                memberships.append(Membership(code: code, name: entry.name, local: entry.local, server: entry.server))
            }
        }
        if let activate {
            let code = Links.normalizeCode(activate) ?? activate
            if code != activeCode {
                resetListState()
                activeCode = code
                loadCache()
            }
            showMembershipName()
        }
        persist()
    }

    /// A list joined again through another address of its server is reached there from now on.
    private func relocate(_ index: Int, to server: String) {
        let list = memberships[index]
        guard !list.isLocal, list.server != server else { return }
        if let old = list.server, !OfflineStore.move(code: list.code, from: old, to: server) { return }
        memberships[index].server = server
        if list.code == activeCode {
            resetListState()
            loadCache()
        }
    }

    func select(_ code: String) {
        // A list moving to the server is sent from its own queue: no second one meanwhile.
        guard code != activeCode, !isUploading, memberships.contains(where: { $0.code == code }) else { return }
        resetListState()
        activeCode = code
        persist()
        showMembershipName()
        loadCache()
        Task { await connect() }
    }

    func leave(_ code: String) {
        if let server = cacheServer(for: code) { OfflineStore.delete(server: server, code: code) }
        memberships.removeAll { $0.code == code }
        if memberships.isEmpty {
            disconnect()
            return
        }
        if code == activeCode {
            activeCode = nil
            select(memberships[0].code)
        } else {
            persist()
        }
    }

    func disconnect() {
        OfflineStore.deleteAll()
        resetListState()
        memberships = []
        activeCode = nil
        persist()
        listName = ""
    }

    // MARK: - Connecting

    private func connect() async {
        do {
            try await refresh()
            await loadMetadata()
        } catch {
            if isOffline {
                isLoaded = true // show the cached list (or an empty one) with the offline banner
            } else {
                report(error)
            }
        }
    }

    func loadMetadata() async {
        guard let base = activeServer else { return }
        let client = APIClient(baseURL: base)
        guard let info = try? await client.info(), base == activeServer else { return }
        metadata = (
            base,
            info.apiUrl.flatMap { URL(string: $0) }.flatMap { Links.cleanBase($0) },
            info.shareUrl.flatMap { URL(string: $0) }.flatMap { Links.cleanBase($0) }
        )
        if info.wordsHash != wordsHash, let response = try? await client.words() {
            words = response.words
            wordsHash = response.hash
        }
        if let hash = info.privacy?.hash { await offerPrivacyNotice(of: base, hash: hash) }
    }

    /// Shows the server's privacy notice on first use and after every change.
    private func offerPrivacyNotice(of server: URL, hash: String) async {
        let key = "privacyHash:" + server.absoluteString
        guard prompt == nil, UserDefaults.standard.string(forKey: key) != hash,
              let text = await privacyText(), prompt == nil, server == activeServer else { return }
        prompt = .privacy(PrivacyNotice(key: key, hash: hash, text: text))
    }

    /// "Understood": information, not consent - only remembers that it was shown.
    func acknowledge(_ notice: PrivacyNotice) {
        UserDefaults.standard.set(notice.hash, forKey: notice.key)
        prompt = nil
    }

    func loadEmojiCatalog() async {
        guard emojiCatalog.isEmpty else { return }
        // Without a server there is no catalog: the picker says so instead of loading forever.
        guard let base = activeServer ?? uploadServer else {
            emojiCatalogFailed = true
            return
        }
        do {
            emojiCatalog = try await APIClient(baseURL: base).emojiCatalog()
            emojiCatalogFailed = false
        } catch {
            emojiCatalogFailed = true
        }
    }

    // MARK: - Certificates

    /// Asks whether to trust the certificate behind `error`. An action of the `user` always asks.
    private func askForTrust(_ error: Error, user: Bool, retry: @escaping () async -> Void) {
        guard case AppError.untrustedCertificate(let cert?) = error,
              user || (prompt == nil && !declinedCerts.contains(cert.fingerprint)) else { return }
        certRetry = retry
        prompt = .certificate(cert)
    }

    /// "Trust this certificate": remembers it for its server and repeats what failed.
    func trust(_ cert: ServerCert) {
        CertTrust.shared.trust(cert)
        declinedCerts.remove(cert.fingerprint)
        let retry = certRetry
        certRetry = nil
        prompt = nil
        Task { await retry?() }
    }

    func decline(_ cert: ServerCert) {
        declinedCerts.insert(cert.fingerprint)
        certRetry = nil
        prompt = nil
    }

    // MARK: - Creating and joining

    private var hasServerLists: Bool { memberships.contains { !$0.isLocal } }

    /// `server`: nil = the address on the welcome screen.
    func createList(name: String, server address: String? = nil) async {
        await perform {
            let url = try await self.server(typed: address ?? self.serverAddress)
            let created = try await APIClient(baseURL: url).createList(name: name.trimmed)
            try await self.open([Membership(code: created.code, name: created.name, server: url.absoluteString)])
        }
    }

    /// Code, share link, bundle link or goodslist:// link. `server`: for a plain code.
    /// Asks before joining when a link was opened (`ask`), and which lists of a bundle to take.
    func join(input: String, server address: String? = nil, ask: Bool = false) async {
        guard !isUploading else { return }
        await perform {
            guard let target = Links.parse(input) else {
                throw AppError.message(loc("Das sieht weder nach einem Listen-Code noch nach einem Einladungslink aus."))
            }
            let url: URL
            if let link = target.server {
                url = target.isAPI ? link : try await self.server(behind: link)
            } else {
                url = try await self.server(typed: address ?? self.suggestedServer)
            }
            let server = url.absoluteString
            switch target.kind {
            case .list(let code):
                if self.memberships.contains(where: { $0.code == code && $0.server == server }) {
                    self.select(code)
                    self.joinCount += 1
                    return
                }
                let data = try await APIClient(baseURL: url, listCode: code).fetchList()
                let list = Membership(code: code, name: data.name, server: server)
                if ask {
                    self.prompt = .join(PendingJoin(server: server, lists: [list], isBundle: false))
                } else {
                    try await self.open([list])
                }
            case .bundle(let token):
                let lists = try await APIClient(baseURL: url).fetchBundle(token: token).map {
                    Membership(code: Links.normalizeCode($0.code) ?? $0.code, name: $0.name, server: server)
                }
                // Lists already here are not offered again.
                let fresh = lists.filter { list in !self.memberships.contains { $0.code == list.code && $0.server == server } }
                self.prompt = .join(PendingJoin(server: server, lists: fresh, isBundle: true))
            }
        }
    }

    /// The lists chosen in the join question.
    func confirmJoin(_ lists: [Membership]) async {
        prompt = nil
        guard !lists.isEmpty else { return }
        await perform { try await self.open(lists) }
    }

    /// Adds lists of one server and opens the first of them.
    private func open(_ lists: [Membership]) async throws {
        // While no list is on a server, the first one decides where new lists go.
        if !hasServerLists || !hasServer, let server = lists[0].server.flatMap(Self.url) { adopt(server: server) }
        addMemberships(lists, activate: lists[0].code)
        joinCount += 1
        try await refresh()
        await loadMetadata()
    }

    // MARK: - Synchronizing

    /// The user asks to load again (pull down, cloud): connection problems show in the banner.
    func reload() async {
        declinedCerts = []
        do { try await refresh() } catch { report(error) }
    }

    /// Settings: like `reload`, but tells every problem.
    func reconnect() async {
        await perform {
            try await self.refresh()
            await self.loadMetadata()
        }
    }

    func refresh() async throws {
        guard let code = activeCode else { return }
        // A local list has nobody to ask: the saved copy is the list.
        guard !isLocal else {
            isLoaded = true
            return
        }
        if queue?.unreadable == true {
            loadCache()
            if queue?.unreadable == true { throw OfflineStore.Unreadable() }
        }
        let client = try current()
        let data: ListData
        do {
            try await flush(client)
            data = try await client.fetchList()
        } catch {
            let failure = SyncFailure.of(error)
            if code == activeCode, [.offline, .wrongServer, .untrusted].contains(failure) {
                isOffline = true
                offlineReason = failure == .offline ? nil : error.localizedDescription
                if pollingTask == nil { startPolling() }
                askForTrust(error, user: false) { [weak self] in try? await self?.refresh() }
            }
            throw error
        }
        guard code == activeCode, let queue, queue.code == code else { return }
        queue.received(data)
        isLoaded = true
        isOffline = false
        offlineReason = nil
        applyOverlay()
        renameMembership(code, to: data.name)
        if pollingTask == nil { startPolling() }
    }

    private func startPolling() {
        pollingTask?.cancel()
        guard let code = activeCode else { return }
        pollingTask = Task { [weak self] in
            var backoff = 3
            while !Task.isCancelled {
                guard let self else { return }
                do {
                    let result = try await self.current().waitForChange(since: self.revision)
                    if Task.isCancelled || code != self.activeCode { return }
                    if result.revision > self.revision || self.queue?.ops.isEmpty == false {
                        try await self.refresh()
                    }
                    backoff = 3
                } catch {
                    if Task.isCancelled { return }
                    if SyncFailure.of(error) == .listGone {
                        self.errorMessage = AppError.friendly("list_not_found")
                        if let server = self.cacheServer(for: code) { OfflineStore.delete(server: server, code: code) }
                        return
                    }
                    try? await Task.sleep(for: .seconds(backoff))
                    backoff = min(backoff * 2, 30)
                    if Task.isCancelled || code != self.activeCode { return }
                    try? await self.refresh()
                }
            }
        }
    }

    // MARK: - Item actions

    func addItems(_ text: String, amount: String = "") async {
        UserDefaults.standard.set(authorName, forKey: "authorName")
        enqueue { PendingLogic.enqueueAdd($0, text: text, amount: amount, author: trimmedAuthor, newId: allocTempId) }
        await syncAfterChange()
    }

    func toggle(_ item: ShoppingItem) async {
        enqueue { PendingLogic.enqueueSetDone($0, id: item.id, done: !item.done) }
        await syncAfterChange()
    }

    /// `rememberPhoto`: only for photo items. An empty text is for photos that are not remembered.
    func edit(_ item: ShoppingItem, text: String, amount: String, rememberPhoto: Bool?) async {
        let persist = rememberPhoto == isRemembered(item) ? nil : rememberPhoto
        enqueue {
            PendingLogic.enqueueEdit(
                $0, id: item.id, text: item.changedText(text), amount: Amount.change(amount, old: item.amount), persist: persist
            )
        }
        await syncAfterChange()
    }

    func isRemembered(_ item: ShoppingItem) -> Bool {
        guard let photo = item.photo else { return false }
        return rememberedPhotos.contains { $0.id == photo.id }
    }

    /// Lists on the open list's server: its items can move there, and one link can share them.
    var listsOnActiveServer: [Membership] {
        guard let active = activeMembership, !active.isLocal else { return [] }
        return memberships.filter { !$0.isLocal && $0.server == active.server }
    }

    /// Edit and move in one step; needs the server. False = nothing moved, `errorMessage` tells why.
    func move(_ item: ShoppingItem, to target: Membership, text: String, amount: String, rememberPhoto: Bool?) async -> Bool {
        var moved = false
        await perform {
            let client = try self.current()
            // The server compares the item with what the user saw: changes made here go first.
            if self.queue?.ops.isEmpty == false { try await self.refresh() }
            guard self.queue?.ops.isEmpty == true, !PendingLogic.isTemp(item.id) else { throw AppError.offline }
            let operation = UUID()
            try await client.transfer(
                item, to: target.code, text: item.changedText(text),
                amount: Amount.change(amount, old: item.amount), persist: rememberPhoto, operation: operation
            )
            moved = true
            guard client.listCode == self.activeCode else { return }
            self.notice = UndoNotice(action: .moved(itemId: item.id, target: target, operation: operation))
            try? await self.refresh()
        }
        return moved
    }

    /// "Undo" of the notice.
    func undo() async {
        guard let action = notice?.action else { return }
        notice = nil
        switch action {
        case .removed(let item):
            enqueue { PendingLogic.enqueueRestore($0, item: item, newId: allocTempId) }
            await syncAfterChange()
        case .moved(let itemId, let target, let operation):
            await perform {
                try await self.current().undoTransfer(itemID: itemId, targetCode: target.code, operation: operation)
                try? await self.refresh()
            }
        }
    }

    func dismissNotice() { notice = nil }

    func delete(_ item: ShoppingItem) async {
        enqueue { PendingLogic.enqueueDelete($0, id: item.id) }
        if queue?.unreadable == false { notice = UndoNotice(action: .removed(item)) }
        await syncAfterChange()
    }

    /// Drop of an open item onto another one: it takes that place in the shared
    /// order. Items not yet on the server cannot be placed there.
    func applyOrder(moved id: Int, order: [Int]) async {
        guard !PendingLogic.isTemp(id), let index = order.firstIndex(of: id) else { return }
        let after: Int? = index == 0 ? nil : order[index - 1]
        if let after, PendingLogic.isTemp(after) { return }
        enqueue { PendingLogic.enqueueMove($0, id: id, after: after) }
        await syncAfterChange()
    }

    func clearDone() async {
        enqueue { PendingLogic.enqueueClearDone($0) }
        await syncAfterChange()
    }

    func rename(_ name: String) async {
        let value = name.trimmed
        guard !value.isEmpty, let code = activeCode else { return }
        enqueue { PendingLogic.enqueueRename($0, name: value) }
        renameMembership(code, to: value)
        await syncAfterChange()
    }

    private func renameMembership(_ code: String, to name: String) {
        guard let index = memberships.firstIndex(where: { $0.code == code }), memberships[index].name != name else { return }
        memberships[index].name = name
        persist()
    }

    /// "Liste verlassen und löschen": deletes the list on the server, then
    /// leaves it here. After the last list the start screen appears again.
    func deleteActiveList() async {
        guard let code = activeCode else { return }
        // Only this copy exists: leaving deletes it.
        if isLocal { return leave(code) }
        var deleted = false
        await perform {
            do {
                try await self.current().deleteList()
            } catch {
                // Already gone on the server: nothing left to delete.
                if SyncFailure.of(error) != .listGone {
                    if case AppError.server(let detail) = error, detail == "HTTP 405" {
                        throw AppError.message(loc("Dein Server unterstützt das Löschen noch nicht. Bitte aktualisiere den Server."))
                    }
                    throw error
                }
            }
            deleted = true
        }
        if deleted { leave(code) }
    }

    // MARK: - Photos

    /// The photo is kept on this device first, then queued like any change.
    func addPhoto(_ image: UIImage, caption: String, amount: String = "", remember: Bool) async -> Bool {
        guard let queue else { return false }
        // Scaling, encoding and encrypting take a moment: off the main thread.
        guard let prepared = await Task.detached(priority: .userInitiated, operation: { PhotoProcessor.prepare(image) }).value else {
            errorMessage = loc("Das Foto konnte nicht verarbeitet werden.")
            return false
        }
        let text = caption.trimmed
        let name = "local-\(UUID().uuidString)"
        let server = queue.server, code = queue.code
        await Task.detached(priority: .userInitiated) {
            OfflineStore.savePhoto(prepared.full, server: server, code: code, name: name, thumb: false)
            OfflineStore.savePhoto(prepared.thumb, server: server, code: code, name: name, thumb: true)
        }.value
        guard self.queue === queue else { return false }
        enqueue {
            $0 + [.addPhoto(clientId: allocTempId(), photo: ItemPhoto(id: allocTempId(), name: name, thumb: true), text: text,
                            author: trimmedAuthor, remember: remember && !text.isEmpty, done: false, amount: Amount.normalize(amount))]
        }
        await syncAfterChange()
        return true
    }

    func addFromLibrary(_ photo: RememberedPhoto) async -> Bool {
        let ref = ItemPhoto(id: photo.id, name: photo.name, thumb: photo.thumb)
        enqueue { $0 + [.addWithPhoto(clientId: allocTempId(), photo: ref, author: trimmedAuthor, done: false, text: nil, amount: nil)] }
        await syncAfterChange()
        return true
    }

    func forget(_ photo: RememberedPhoto) async {
        enqueue { PendingLogic.enqueueForget($0, photoId: photo.id) }
        await syncAfterChange()
    }

    /// Every item with the photo takes the new name.
    func rename(_ photo: RememberedPhoto, to label: String) async {
        let value = label.trimmed
        guard !value.isEmpty, value != photo.label else { return }
        enqueue { PendingLogic.enqueueRelabel($0, photoId: photo.id, label: value) }
        await syncAfterChange()
    }

    /// From memory, else see `PhotoLoader`.
    func loadImage(name: String, thumb: Bool) async -> UIImage? {
        guard let code = activeCode, let server = cacheServer else { return nil }
        let key = "\(code)/\(name)/\(thumb ? "t" : "f")" as NSString
        if let cached = imageCache.object(forKey: key) { return cached }
        let client = isLocal ? nil : try? current()
        guard let loaded = await PhotoLoader.load(client, server: server, code: code, name: name, thumb: thumb) else { return nil }
        // The thumbnail standing in for the full image is not kept under its key: online it loads properly later.
        if !loaded.fallback { imageCache.setObject(loaded.image, forKey: key) }
        return loaded.image
    }

    // MARK: - Lists without server

    /// A list only on this device: no server needed, it opens at once.
    func createLocalList(name: String) {
        let title = name.trimmed
        guard !title.isEmpty else { return }
        // An address typed on the welcome screen but not used is not kept.
        serverAddress = UserDefaults.standard.string(forKey: "serverAddress") ?? ""
        let code = LocalLists.newCode()
        let empty = OfflineSnapshot(name: title, items: [], photos: [], revision: 0)
        guard OfflineStore.save(OfflineState(snapshot: empty, ops: []), server: LocalLists.server, code: code) else {
            errorMessage = loc("Die Änderung konnte auf diesem Gerät nicht gespeichert werden (Speicher voll?).")
            return
        }
        addMemberships([Membership(code: code, name: title, local: true)], activate: code)
    }

    /// Settings: checks the address and uses it for new lists from now on (the
    /// first server is then offered to the local lists). Saved lists stay on theirs.
    func useServer(_ address: String) async {
        await perform {
            let typed = try await self.server(typed: address)
            let api = try await self.server(behind: typed)
            _ = try await APIClient(baseURL: api).info()
            self.adopt(server: api)
            await self.loadMetadata()
        }
    }

    /// List menu: offers to move the open local list to the server.
    func offerUpload() {
        if let active = activeMembership, active.isLocal, uploadServer != nil { uploadOffer = [active] }
    }

    /// Moves `lists` to the server, one by one; stops at the first failure
    /// (lists moved so far stay moved, the rest stays on this device).
    func upload(_ lists: [Membership]) async {
        uploadOffer = nil
        guard let server = uploadServer, !isUploading else { return }
        isUploading = true
        defer { isUploading = false }
        var report = ListQueue.Report()
        do {
            for list in lists where list.isLocal {
                let sent = try await upload(list, to: server)
                report.dropped += sent.dropped
                report.photoLimit = report.photoLimit || sent.photoLimit
                report.pausedSeconds = max(report.pausedSeconds, sent.pausedSeconds)
            }
            show(report)
        } catch {
            fail(error) { [weak self] in await self?.upload(lists) }
        }
    }

    /// Creates `list` on `server`, queues its items and photos like changes
    /// made offline and sends them. What cannot be sent now stays queued and
    /// follows when the list is opened.
    private func upload(_ list: Membership, to server: URL) async throws -> ListQueue.Report {
        let snapshot = try OfflineStore.load(server: LocalLists.server, code: list.code)?.snapshot
            ?? OfflineSnapshot(name: list.name, items: [], photos: [], revision: 0)
        let created = try await APIClient(baseURL: server).createList(name: list.name)
        let code = Links.normalizeCode(created.code) ?? created.code
        let key = server.absoluteString
        var next = -1
        let ops = LocalLists.recreate(snapshot) {
            defer { next -= 1 }
            return next
        }
        let empty = OfflineSnapshot(name: created.name, items: [], photos: [], revision: 0)
        guard OfflineStore.save(OfflineState(snapshot: empty, ops: ops), server: key, code: code) else {
            throw AppError.message(loc("Die Änderung konnte auf diesem Gerät nicht gespeichert werden (Speicher voll?)."))
        }
        OfflineStore.movePhotos(fromServer: LocalLists.server, fromCode: list.code, toServer: key, toCode: code)
        OfflineStore.delete(server: LocalLists.server, code: list.code)
        if let index = memberships.firstIndex(where: { $0.code == list.code }) {
            memberships[index] = Membership(code: code, name: created.name, server: key)
        }
        if list.code == activeCode {
            resetListState()
            activeCode = code
            loadCache()
        }
        persist()
        let queue = self.queue?.code == code ? self.queue! : ListQueue(server: key, code: code)
        let client = APIClient(baseURL: server, listCode: code)
        // Stops when another queue of the same list opened meanwhile: it sends the rest.
        let report = try await queue.flush(client, isCurrent: { [weak self] in
            self.map { $0.queue === queue || $0.queue?.code != code } ?? true
        }) { [weak self] in
            if self?.queue === queue { self?.applyOverlay() }
        }
        if self.queue === queue { Task { try? await refresh() } }
        return report
    }

    // MARK: - Sharing

    private var apiBase: URL? { metadata.flatMap { $0.server == activeServer ? $0.api : nil } ?? activeServer }
    private var shareBase: URL? { metadata.flatMap { $0.server == activeServer ? $0.share : nil } ?? apiBase }

    func shareLink(for membership: Membership) -> String? {
        shareBase.map { Links.shareLink(base: $0, code: membership.code) }
    }

    func shareText(for membership: Membership) -> String {
        guard let shareBase, let apiBase else { return membership.name }
        return loc(
            "Komm in meine Einkaufsliste „%@“:\n%@\n\nIn der GoodsList-App öffnen:\n%@",
            membership.name,
            Links.shareLink(base: shareBase, code: membership.code),
            Links.appLink(api: apiBase, code: membership.code)
        )
    }

    func bundleShareText(_ links: BundleLinks) -> String {
        loc("Komm in meine Einkaufslisten:\n%@\n\nIn der GoodsList-App öffnen:\n%@", links.web, links.app)
    }

    /// Throws instead of setting `errorMessage`: the share sheet shows the
    /// error itself, so no second alert races the sheet's presentation.
    func createBundle(codes: [String]) async throws -> BundleLinks {
        guard let server = activeServer else { throw AppError.invalidURL }
        let token = try await APIClient(baseURL: server).createBundle(codes: codes)
        guard let shareBase, let apiBase else { throw AppError.invalidURL }
        return BundleLinks(
            web: Links.bundleShareLink(base: shareBase, token: token),
            app: Links.appBundleLink(api: apiBase, token: token)
        )
    }

    // MARK: - Helpers

    /// Tells what went wrong, or asks about the certificate and repeats the action with `retry`.
    private func fail(_ error: Error, retry: @escaping () async -> Void) {
        if case AppError.untrustedCertificate(.some) = error {
            askForTrust(error, user: true, retry: retry)
        } else {
            errorMessage = friendlyMessage(error)
        }
    }

    private func perform(_ action: @escaping () async throws -> Void) async {
        guard !isBusy else { return }
        isBusy = true
        errorMessage = nil
        do {
            try await action()
        } catch {
            fail(error) { [weak self] in await self?.perform(action) }
        }
        isBusy = false
    }
}
