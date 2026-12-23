import Foundation
import Network
import SwiftUI
import UIKit

@MainActor
final class AppModel: ObservableObject {
    @Published var serverAddress: String = UserDefaults.standard.string(forKey: "serverAddress") ?? ""
    @Published private(set) var memberships: [Membership] = []
    @Published private(set) var activeCode: String?
    @Published var listName = ""
    /// What the user sees: the last server state with the pending changes on top.
    @Published var items: [ShoppingItem] = []
    @Published private(set) var isOffline = false
    /// Offline because another service answers at the saved address.
    @Published private(set) var isWrongServer = false
    @Published private(set) var pendingCount = 0
    @Published var rememberedPhotos: [RememberedPhoto] = []
    @Published var revision = 0
    @Published var isLoaded = false
    @Published var isBusy = false
    @Published var errorMessage: String?
    /// Screens that can show `errorMessage`, bottom to top; see `ErrorAlert`.
    /// Not published: only read when `errorMessage` changes.
    var alertOwners: [UUID] = []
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

    private var publicAPI: URL?
    private var publicShare: URL?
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

    init() {
        if let json = KeychainStore.read(account: "memberships"),
           let data = json.data(using: .utf8),
           let saved = try? JSONDecoder().decode([Membership].self, from: data) {
            // The memberships live in the keychain and outlive a reinstall; the
            // lists kept only on this device do not: drop those whose data is gone.
            memberships = saved.filter { !$0.isLocal || OfflineStore.exists(server: LocalLists.server, code: $0.code) }
        }
        let stored = UserDefaults.standard.string(forKey: "activeCode")
        activeCode = memberships.first(where: { $0.code == stored })?.code ?? memberships.first?.code
        showMembershipName()
        if activeCode != nil {
            loadCache()
            Task { await connect() }
        }
        pathMonitor.pathUpdateHandler = { [weak self] path in
            // Bind self strongly only for this call: no retain cycle, and no
            // captured var inside the Task.
            guard path.status == .satisfied, let self else { return }
            Task { @MainActor in self.connectionAvailable() }
        }
        pathMonitor.start(queue: DispatchQueue(label: "GoodsList.network"))
    }

    // MARK: - Offline buffer

    /// Cache key of a list: its server, or the stand-in for lists without one.
    private func cacheServer(for code: String) -> String? {
        if memberships.first(where: { $0.code == code })?.isLocal == true { return LocalLists.server }
        return try? normalizedServerURL().absoluteString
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
        isWrongServer = false
        pendingCount = 0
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
        case .offline, .wrongServer: return // the offline banner tells
        case .listGone, .rateLimited, .other: errorMessage = friendlyMessage(error)
        }
    }

    private func connectionAvailable() {
        guard activeCode != nil, isOffline || queue?.ops.isEmpty == false else { return }
        Task {
            try? await refresh()
            if publicAPI == nil { await loadMetadata() }
        }
    }

    /// The app came back to the foreground.
    func appBecameActive() {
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

    static func normalize(_ raw: String) throws -> URL {
        guard let base = Links.serverCandidates(raw).first else { throw AppError.invalidURL }
        return base
    }

    /// A candidate that stays silent this long counts as failed, so a dropped https port does not hold up http for long.
    private static let probeTimeout: TimeInterval = 4

    /// An untrusted certificate is never a reason to fall back to http.
    private static let certificateFailures: Set<URLError.Code> = [
        .serverCertificateUntrusted, .serverCertificateHasBadDate,
        .serverCertificateHasUnknownRoot, .serverCertificateNotYetValid,
    ]

    /// The server behind a typed address: the first candidate that is a GoodsList server,
    /// `https://` before `http://`. Throws the first failure, but rather "not a GoodsList
    /// server" than "no answer"; a certificate failure at once.
    private func probe(_ address: String) async throws -> URL {
        var failure: Error = AppError.invalidURL
        for (index, candidate) in Links.serverCandidates(address).enumerated() {
            do {
                _ = try await APIClient(baseURL: candidate).info(timeout: Self.probeTimeout)
                return candidate
            } catch {
                if let code = (error as? URLError)?.code, Self.certificateFailures.contains(code) { throw error }
                if index == 0 || SyncFailure.of(error) == .wrongServer { failure = error }
            }
        }
        throw failure
    }

    /// Privacy notice of the configured server, nil without a server or notice.
    func privacyText() async -> String? {
        guard hasServer, let base = try? normalizedServerURL() else { return nil }
        return try? await APIClient(baseURL: base).privacyText(language: AppLanguage.current.rawValue)
    }

    func normalizedServerURL() throws -> URL {
        try Self.normalize(serverAddress)
    }

    private func current() throws -> APIClient {
        guard let code = activeCode else { throw AppError.message(loc("Keine Liste ausgewählt.")) }
        return APIClient(baseURL: try normalizedServerURL(), listCode: code)
    }

    private func adopt(server: URL) {
        let hadServer = hasServer
        if server.absoluteString != (try? normalizedServerURL().absoluteString) {
            publicAPI = nil
            publicShare = nil
            wordsHash = Suggestions.bundled?.hash
            words = Suggestions.bundled?.words ?? []
        }
        serverAddress = server.absoluteString
        UserDefaults.standard.set(serverAddress, forKey: "serverAddress")
        // A server for the first time: the lists kept on this device may move there (asks first).
        let local = memberships.filter(\.isLocal)
        if !hadServer && !local.isEmpty { uploadOffer = local }
    }

    /// Server for a new list: a link's server only counts while no list is joined yet.
    private func server(for requested: URL?) async throws -> URL {
        let currentServer = try? normalizedServerURL()
        if let requested {
            if !memberships.contains(where: { !$0.isLocal }) { return requested }
            if let currentServer, currentServer.absoluteString == requested.absoluteString {
                return currentServer
            }
            let host = requested.host ?? requested.absoluteString
            throw AppError.message(
                loc("Dieser Link gehört zu einem anderen Server (%@). Verlasse zuerst alle Listen auf dem aktuellen Server.", host)
            )
        }
        // Before a server is saved the address is the one just typed: find out its scheme.
        if hasServer { return try normalizedServerURL() }
        return try await probe(serverAddress)
    }

    /// A web link may use a different address than the API: /info tells which.
    private func resolveServer(_ linkBase: URL) async throws -> URL {
        if let currentServer = try? normalizedServerURL() {
            if currentServer.absoluteString == linkBase.absoluteString { return currentServer }
            if let publicShare, publicShare.absoluteString == linkBase.absoluteString { return currentServer }
        }
        let info = try await APIClient(baseURL: linkBase).info()
        return info.apiUrl.flatMap { URL(string: $0) }.flatMap { Links.cleanBase($0) } ?? linkBase
    }

    // MARK: - Memberships

    private func persist() {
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
            } else {
                memberships.append(Membership(code: code, name: entry.name, local: entry.local))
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

    func select(_ code: String) {
        // A list moving to the server is sent from its own queue: no second one meanwhile.
        guard code != activeCode, !isUploading, memberships.contains(where: { $0.code == code }) else { return }
        resetListState()
        activeCode = code
        persist()
        showMembershipName()
        loadCache()
        Task {
            do { try await refresh() } catch { report(error); if isOffline { isLoaded = true } }
        }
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
        guard let base = try? normalizedServerURL() else { return }
        let client = APIClient(baseURL: base)
        guard let info = try? await client.info() else { return }
        publicAPI = info.apiUrl.flatMap { URL(string: $0) }.flatMap { Links.cleanBase($0) }
        publicShare = info.shareUrl.flatMap { URL(string: $0) }.flatMap { Links.cleanBase($0) }
        if info.wordsHash != wordsHash, let response = try? await client.words() {
            words = response.words
            wordsHash = response.hash
        }
    }

    func loadEmojiCatalog() async {
        guard emojiCatalog.isEmpty else { return }
        // Without a server there is no catalog: the picker says so instead of loading forever.
        guard let base = try? normalizedServerURL() else {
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

    func createList(name: String) async {
        await perform {
            let url = try await self.server(for: nil)
            let created = try await APIClient(baseURL: url).createList(name: name.trimmed)
            self.adopt(server: url)
            self.addMemberships([Membership(code: created.code, name: created.name)], activate: created.code)
            try await self.refresh()
            await self.loadMetadata()
        }
    }

    /// Code, share link, bundle link or goodslist:// link.
    func join(input: String) async {
        await perform {
            guard let target = Links.parse(input) else {
                throw AppError.message(loc("Das sieht weder nach einem Listen-Code noch nach einem Einladungslink aus."))
            }
            var requested = target.server
            if let linkBase = requested, !target.isAPI {
                requested = try await self.resolveServer(linkBase)
            }
            let url = try await self.server(for: requested)
            var added: [Membership] = []
            switch target.kind {
            case .list(let code):
                let data = try await APIClient(baseURL: url, listCode: code).fetchList()
                added = [Membership(code: code, name: data.name)]
            case .bundle(let token):
                added = try await APIClient(baseURL: url).fetchBundle(token: token)
            }
            self.adopt(server: url)
            self.addMemberships(added, activate: added.first?.code)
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
        let client = APIClient(baseURL: try normalizedServerURL(), listCode: code)
        let data: ListData
        do {
            try await flush(client)
            data = try await client.fetchList()
        } catch {
            let failure = SyncFailure.of(error)
            if code == activeCode && (failure == .offline || failure == .wrongServer) {
                isOffline = true
                isWrongServer = failure == .wrongServer
                if pollingTask == nil { startPolling() }
            }
            throw error
        }
        guard code == activeCode, let queue, queue.code == code else { return }
        queue.received(data)
        isLoaded = true
        isOffline = false
        isWrongServer = false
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
                    let client = APIClient(baseURL: try self.normalizedServerURL(), listCode: code)
                    let result = try await client.waitForChange(since: self.revision)
                    if Task.isCancelled || code != self.activeCode { return }
                    if result.revision > self.revision || self.queue?.ops.isEmpty == false {
                        try await self.refresh()
                    }
                    backoff = 3
                } catch {
                    if Task.isCancelled { return }
                    if SyncFailure.of(error) == .listGone {
                        self.errorMessage = AppError.friendly("list_not_found")
                        if let server = self.cacheServer { OfflineStore.delete(server: server, code: code) }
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

    func edit(_ item: ShoppingItem, text: String, amount: String) async {
        enqueue { PendingLogic.enqueueEdit($0, id: item.id, text: text, amount: Amount.change(amount, old: item.amount)) }
        await syncAfterChange()
    }

    func delete(_ item: ShoppingItem) async {
        enqueue { PendingLogic.enqueueDelete($0, id: item.id) }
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
        enqueue { $0 + [.addWithPhoto(clientId: allocTempId(), photo: ref, author: trimmedAuthor, done: false)] }
        await syncAfterChange()
        return true
    }

    func forget(_ photo: RememberedPhoto) async {
        enqueue { $0 + [.forget(photoId: photo.id)] }
        await syncAfterChange()
    }

    /// From memory, from this device, else from the server - a downloaded
    /// photo is kept on the device, so it shows offline too. Offline the
    /// viewer gets the thumbnail when the full image was never loaded.
    /// Reading, decrypting and decoding run off the main thread.
    func loadImage(name: String, thumb: Bool) async -> UIImage? {
        guard let code = activeCode, let server = cacheServer else { return nil }
        let key = "\(code)/\(name)/\(thumb ? "t" : "f")" as NSString
        if let cached = imageCache.object(forKey: key) { return cached }
        let base = isLocal ? nil : try? normalizedServerURL()
        let loaded = await Task.detached(priority: .userInitiated) { () -> (image: UIImage, fallback: Bool)? in
            var data = OfflineStore.photo(server: server, code: code, name: name, thumb: thumb)
            if data == nil, let base,
               let downloaded = try? await APIClient(baseURL: base, listCode: code).imageData(name: name, thumb: thumb) {
                OfflineStore.savePhoto(downloaded, server: server, code: code, name: name, thumb: thumb)
                data = downloaded
            }
            var fallback = false
            if data == nil, !thumb {
                data = OfflineStore.photo(server: server, code: code, name: name, thumb: true)
                fallback = true
            }
            guard let data, let image = UIImage(data: data) else { return nil }
            return (image, fallback)
        }.value
        guard let loaded else { return nil }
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

    /// Settings without server: checks the address and uses it from now on
    /// (then offers to move the local lists there).
    func useServer(_ address: String) async {
        await perform {
            let url = try await self.probe(address)
            let api = try await self.resolveServer(url)
            _ = try await APIClient(baseURL: api).info()
            self.adopt(server: api)
            await self.loadMetadata()
        }
    }

    /// List menu: offers to move the open local list to the server.
    func offerUpload() {
        if let active = activeMembership, active.isLocal, hasServer { uploadOffer = [active] }
    }

    /// Moves `lists` to the server, one by one; stops at the first failure
    /// (lists moved so far stay moved, the rest stays on this device).
    func upload(_ lists: [Membership]) async {
        uploadOffer = nil
        guard let server = try? normalizedServerURL(), !isUploading else { return }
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
            errorMessage = friendlyMessage(error)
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
            memberships[index] = Membership(code: code, name: created.name)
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

    private var shareBase: URL? { publicShare ?? publicAPI ?? (try? normalizedServerURL()) }
    private var apiBase: URL? { publicAPI ?? (try? normalizedServerURL()) }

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
        if shareBase == nil || apiBase == nil { await loadMetadata() }
        let token = try await APIClient(baseURL: try normalizedServerURL()).createBundle(codes: codes)
        guard let shareBase, let apiBase else { throw AppError.invalidURL }
        return BundleLinks(
            web: Links.bundleShareLink(base: shareBase, token: token),
            app: Links.appBundleLink(api: apiBase, token: token)
        )
    }

    // MARK: - Helpers

    private func perform(_ action: () async throws -> Void) async {
        guard !isBusy else { return }
        isBusy = true
        errorMessage = nil
        do {
            try await action()
        } catch {
            errorMessage = friendlyMessage(error)
        }
        isBusy = false
    }
}
