import Foundation

/// One list's saved copy and the changes made on this device that its
/// server does not have yet. Every change is saved at once, so it survives
/// the app being closed. A list kept only on this device has no server: its
/// changes become part of the saved copy right away.
///
/// Sending: one flush at a time, oldest change first. While a change is on
/// its way it stays untouched at the head of the queue; once the server has
/// it, it is replaced by what follows from the answer (the server's ids, a
/// "done" still to set) and the queue is saved - one step, nothing sent twice.
/// The queue belongs to its list: switching lists meanwhile changes nothing.
@MainActor
final class ListQueue {
    /// Offline cache key of the list (server address, or `LocalLists.server`) and its code.
    let server: String
    let code: String
    var isLocal: Bool { server == LocalLists.server }

    private(set) var snapshot: OfflineSnapshot?
    private(set) var ops: [PendingOp] = []
    /// The saved copy of this list cannot be read: it is left untouched, changes are refused.
    private(set) var unreadable = false

    private var nextTempId = -1
    private var flushing = false
    /// The head of `ops` is on its way to the server.
    private var sending = false
    /// Server ids of items added here, by temporary id (nil = skipped as a duplicate): the list may still show the temporary one.
    private var confirmed: [(temp: Int, real: Int?)] = []
    /// The server asked to wait ("too many requests"): nothing is sent before this time.
    private var pausedUntil = Date.distantPast

    /// What a flush tells the user: changes the server refused, a photo not
    /// remembered, and how long sending waits after "too many requests" (0 = it did not).
    struct Report {
        var dropped = 0
        var photoLimit = false
        var pausedSeconds = 0
    }

    init(server: String, code: String) {
        self.server = server
        self.code = code
        do {
            let saved = try OfflineStore.load(server: server, code: code)
            snapshot = saved?.snapshot
            ops = saved?.ops ?? []
            nextTempId = min(-1, PendingLogic.lowestTempId(ops) - 1)
        } catch {
            unreadable = true
        }
    }

    /// A new temporary (negative) id for an item or photo added here.
    func newTempId() -> Int {
        defer { nextTempId -= 1 }
        return nextTempId
    }

    /// Known words: their emoji shows on items the server has not seen yet.
    var words: [Word] = []

    private func emojiOf(_ text: String) -> String? { Suggestions.emoji(of: text, in: words) }

    /// The list as the user sees it: the saved copy plus the changes not sent yet.
    func view(name: String) -> OfflineSnapshot {
        PendingLogic.apply(snapshot ?? OfflineSnapshot(name: name, items: [], photos: [], revision: 0), ops, emojiOf: emojiOf)
    }

    /// Applies `change` and saves. False = not kept on this device: refused
    /// (unreadable local list) or not written; a local list then stays as it was.
    @discardableResult
    func change(_ change: ([PendingOp]) -> [PendingOp]) -> Bool {
        guard !unreadable else { return false }
        let previous = (snapshot, ops)
        let head = sending ? Array(ops.prefix(1)) : []
        ops = head + confirmed.reduce(change(Array(ops.dropFirst(head.count)))) { PendingLogic.remap($0, from: $1.temp, to: $1.real) }
        if isLocal {
            snapshot = LocalLists.commit(snapshot ?? OfflineSnapshot(name: "", items: [], photos: [], revision: 0), ops, emojiOf: emojiOf)
            ops = []
        }
        if save() { return true }
        if isLocal { (snapshot, ops) = previous }
        return false
    }

    func received(_ data: ListData) {
        snapshot = OfflineSnapshot(name: data.name, items: data.items, photos: data.photos ?? [], revision: data.revision)
        save()
    }

    /// Deletes the photos the list no longer needs. Once per opening: while
    /// the list is open, a removed photo may still be shown.
    func cleanPhotos() {
        guard !unreadable else { return }
        OfflineStore.keepPhotos(PendingLogic.photoNames(snapshot, ops), server: server, code: code)
    }

    /// Sends the pending changes in order while `isCurrent`. Throws at the
    /// first connection problem (the rest stays queued) and pauses after
    /// "too many requests"; changes the server refuses are dropped.
    /// `onSent` runs after each change.
    func flush(_ client: APIClient, isCurrent: () -> Bool, onSent: () -> Void) async throws -> Report {
        guard !flushing else { return Report() }
        flushing = true
        defer { flushing = false }
        var report = Report()
        while isCurrent(), Date() >= pausedUntil, let op = ops.first {
            let sent: Sent
            do {
                sent = try await sendHead(client, op)
            } catch {
                switch SyncFailure.of(error) {
                case .rateLimited(let seconds):
                    pausedUntil = Date().addingTimeInterval(TimeInterval(seconds))
                    report.pausedSeconds = seconds
                    return report
                case .offline, .wrongServer, .untrusted, .cancelled, .listGone:
                    throw error
                case .other:
                    // The server refuses this change: retrying will not help.
                    // An item someone else already removed is not worth a message.
                    if case .delete = op {} else { report.dropped += 1 }
                    sent = Sent()
                }
            }
            report.dropped += sent.dropped
            report.photoLimit = report.photoLimit || sent.photoLimit
            ops = sent.then(Array(ops.dropFirst()))
            save()
            onSent()
        }
        return report
    }

    // MARK: - Sending

    /// What sending one change came to, and what replaces it in the queue.
    private struct Sent {
        var then: ([PendingOp]) -> [PendingOp] = { $0 }
        var photoLimit = false
        var dropped = 0
    }

    private func sendHead(_ client: APIClient, _ op: PendingOp) async throws -> Sent {
        sending = true
        defer { sending = false }
        return try await send(client, op)
    }

    private func send(_ client: APIClient, _ op: PendingOp) async throws -> Sent {
        switch op {
        case .add(let clientId, let text, let author, let done, let whole, let amount):
            let response = try await client.addItems(text, author: author, single: whole == true, amount: amount)
            return added(clientId, response.created.first, done: done)
        case .addWithPhoto(let clientId, let photo, let author, let done, let text, let amount):
            let response = try await client.addPhotoItem(photoID: photo.id, author: author, text: text, amount: amount)
            return added(clientId, response.created.first, done: done)
        case .addPhoto(let clientId, let photo, let text, let author, let remember, let done, let amount):
            return try await sendPhoto(client, photo, text: text, author: author, remember: remember, amount: amount) { item in
                self.confirmed.append((clientId, item.id))
                let follow: [PendingOp] = done && !item.done ? [.setDone(id: item.id, done: true)] : []
                return (follow, clientId)
            }
        case .rememberPhoto(let photo, let label):
            // Only for the remembered photos: the item the upload creates goes again.
            return try await sendPhoto(client, photo, text: label, author: "", remember: true) { item in
                ([.delete(id: item.id)], nil)
            }
        case .setDone(let id, let done):
            try await client.setDone(itemID: id, done: done)
        case .edit(let id, let text, let amount, let persist):
            do {
                try await client.editItem(itemID: id, text: text, amount: amount, persist: persist)
            } catch AppError.server("photo_limit") where persist == true {
                // One request holds all changes: save the text and amount without remembering.
                if text != nil || amount != nil { try await client.editItem(itemID: id, text: text, amount: amount, persist: nil) }
                return Sent(photoLimit: true)
            }
        case .delete(let id):
            try await client.deleteItem(itemID: id)
        case .clearDone:
            try await client.clearDoneItems()
        case .move(let id, let after):
            try await client.moveItem(itemID: id, after: after)
        case .rename(let name):
            try await client.renameList(name)
        case .relabel(let photoId, let label):
            try await client.renamePhoto(photoID: photoId, label: label)
        case .forget(let photoId):
            try await client.forgetPhoto(photoID: photoId)
        }
        return Sent()
    }

    /// The add of `temp` is on the server as `created` (nil = skipped as a duplicate): later changes follow it.
    private func added(_ temp: Int, _ created: ShoppingItem?, done: Bool) -> Sent {
        confirmed.append((temp, created?.id))
        return Sent(then: { rest in
            var follow: [PendingOp] = []
            if let created, done && !created.done { follow.append(.setDone(id: created.id, done: true)) }
            return follow + PendingLogic.remap(rest, from: temp, to: created?.id)
        })
    }

    /// Uploads a photo kept on this device, then its thumbnail (not fatal:
    /// without one the server serves the full image). The file takes the
    /// server's name; `follow` says what still has to happen to the new item
    /// and which temporary item id it replaces.
    private func sendPhoto(
        _ client: APIClient, _ photo: ItemPhoto, text: String, author: String, remember: Bool, amount: String? = nil,
        follow: (ShoppingItem) -> ([PendingOp], Int?)
    ) async throws -> Sent {
        let server = server, code = code
        let name = photo.name
        guard let jpeg = await Task.detached(operation: { OfflineStore.photo(server: server, code: code, name: name, thumb: false) }).value else {
            // The photo is gone from this device: nothing to send.
            return Sent(dropped: 1)
        }
        let result = try await client.uploadPhoto(jpeg, text: text, author: author, persist: remember, amount: amount)
        let photoLimit = result.photoLimitReached == true
        guard let created = result.created.first, let uploaded = created.photo else {
            return Sent(photoLimit: photoLimit)
        }
        var thumb = uploaded.thumb
        if !thumb, let small = await Task.detached(operation: { OfflineStore.photo(server: server, code: code, name: name, thumb: true) }).value {
            thumb = (try? await client.putThumb(photoID: uploaded.id, jpeg: small)) != nil
        }
        OfflineStore.renamePhoto(from: name, to: uploaded.name, server: server, code: code)
        let real = ItemPhoto(id: uploaded.id, name: uploaded.name, thumb: thumb)
        let (next, tempItem) = follow(created)
        return Sent(then: { rest in
            let remapped = tempItem.map { PendingLogic.remap(rest, from: $0, to: created.id) } ?? rest
            return next + PendingLogic.remapPhoto(remapped, from: photo.id, to: real)
        }, photoLimit: photoLimit)
    }

    @discardableResult
    private func save() -> Bool {
        OfflineStore.save(OfflineState(snapshot: snapshot, ops: ops), server: server, code: code)
    }
}
