import Foundation

/// A change made on this device. On a server list it waits until the server
/// has confirmed it; on a list kept only on this device it is applied at once.
/// Ids below zero are temporary: the item or photo was added offline and the
/// server has not given it an id yet.
/// Saved on the device: a new associated value must be optional, so older files still read.
enum PendingOp: Codable, Equatable {
    /// `whole`: one item with exactly this text, even with commas (an edited item, a list moved to a server).
    case add(clientId: Int, text: String, author: String, done: Bool, whole: Bool?)
    case setDone(id: Int, done: Bool)
    case edit(id: Int, text: String)
    case delete(id: Int)
    case clearDone
    /// Item with a photo taken on this device; the JPEG waits in the `OfflineStore` under `photo.name`.
    case addPhoto(clientId: Int, photo: ItemPhoto, text: String, author: String, remember: Bool, done: Bool)
    /// A photo taken on this device that only goes into the remembered photos (its item was deleted before it was sent).
    case rememberPhoto(photo: ItemPhoto, label: String)
    /// Item with a photo the list already has (remembered photo); its text is the photo's label.
    case addWithPhoto(clientId: Int, photo: ItemPhoto, author: String, done: Bool)
    /// Right after the open item `after`; nil = to the top.
    case move(id: Int, after: Int?)
    case rename(name: String)
    /// Removes a photo from the remembered photos; items keep it.
    case forget(photoId: Int)
}

/// Pure queue logic (no I/O): enqueueing with coalescing, and applying the
/// pending changes on top of the last known state. A change to an item whose
/// add is still queued goes into that add; any other change is queued on its
/// own and follows the item's id once the server has it (`remap`).
enum PendingLogic {
    static func isTemp(_ id: Int) -> Bool { id < 0 }

    /// "Milch, Brot" -> ["Milch", "Brot"] (comma, semicolon, new line).
    static func splitText(_ text: String) -> [String] {
        text.split(whereSeparator: { $0 == "," || $0 == ";" || $0.isNewline })
            .map { String($0).trimmed }
            .filter { !$0.isEmpty }
    }

    /// The temporary id of the item an operation adds.
    static func addedId(_ op: PendingOp) -> Int? {
        switch op {
        case .add(let id, _, _, _, _), .addWithPhoto(let id, _, _, _), .addPhoto(let id, _, _, _, _, _): return id
        default: return nil
        }
    }

    /// Lowest temporary id in use (items and photos), so new ones never collide.
    static func lowestTempId(_ ops: [PendingOp]) -> Int {
        ops.flatMap { op -> [Int] in
            switch op {
            case .add(let id, _, _, _, _): return [id]
            case .addPhoto(let id, let photo, _, _, _, _): return [id, photo.id]
            case .addWithPhoto(let id, let photo, _, _): return [id, photo.id]
            case .rememberPhoto(let photo, _): return [photo.id]
            default: return []
            }
        }.filter(isTemp).min() ?? 0
    }

    private static func addIndex(_ ops: [PendingOp], clientId: Int) -> Int? {
        ops.firstIndex { addedId($0) == clientId }
    }

    private static func withDone(_ op: PendingOp, _ done: Bool) -> PendingOp {
        switch op {
        case .add(let id, let text, let author, _, let whole):
            return .add(clientId: id, text: text, author: author, done: done, whole: whole)
        case .addPhoto(let id, let photo, let text, let author, let remember, _):
            return .addPhoto(clientId: id, photo: photo, text: text, author: author, remember: remember, done: done)
        case .addWithPhoto(let id, let photo, let author, _):
            return .addWithPhoto(clientId: id, photo: photo, author: author, done: done)
        default:
            return op
        }
    }

    /// An unsent item goes away: its add is dropped, except a remembered photo that stays.
    private static func withoutItem(_ op: PendingOp) -> PendingOp? {
        if case .addPhoto(_, let photo, let text, _, true, _) = op, !text.isEmpty {
            return .rememberPhoto(photo: photo, label: text)
        }
        return nil
    }

    private static func refersTo(_ op: PendingOp, id: Int) -> Bool {
        switch op {
        case .setDone(let other, _), .edit(let other, _), .delete(let other), .move(let other, _): return other == id
        default: return false
        }
    }

    // MARK: - Enqueue

    static func enqueueAdd(_ ops: [PendingOp], text: String, author: String, newId: () -> Int) -> [PendingOp] {
        ops + splitText(text).map { PendingOp.add(clientId: newId(), text: $0, author: author, done: false, whole: nil) }
    }

    static func enqueueSetDone(_ ops: [PendingOp], id: Int, done: Bool) -> [PendingOp] {
        var result = ops
        if let index = addIndex(result, clientId: id) {
            result[index] = withDone(result[index], done)
            return result
        }
        result.removeAll { op in
            if case .setDone(let other, _) = op { return other == id }
            return false
        }
        result.append(.setDone(id: id, done: done))
        return result
    }

    static func enqueueEdit(_ ops: [PendingOp], id: Int, text: String) -> [PendingOp] {
        let value = text.trimmed
        guard !value.isEmpty else { return ops }
        var result = ops
        if let index = addIndex(result, clientId: id) {
            switch result[index] {
            case .add(let cid, _, let author, let done, _):
                // An edited text is one item, commas or not.
                result[index] = .add(clientId: cid, text: value, author: author, done: done, whole: true)
                return result
            case .addPhoto(let cid, let photo, _, let author, let remember, let done):
                result[index] = .addPhoto(clientId: cid, photo: photo, text: value, author: author, remember: remember, done: done)
                return result
            default:
                break // no text in the add: the edit follows it (remapped once the add is confirmed)
            }
        }
        result.removeAll { op in
            if case .edit(let other, _) = op { return other == id }
            return false
        }
        result.append(.edit(id: id, text: value))
        return result
    }

    static func enqueueDelete(_ ops: [PendingOp], id: Int) -> [PendingOp] {
        if addIndex(ops, clientId: id) != nil {
            return ops.filter { !refersTo($0, id: id) }.compactMap { addedId($0) == id ? withoutItem($0) : $0 }
        }
        var result = ops.filter { op in
            switch op {
            case .setDone(let other, _), .edit(let other, _), .move(let other, _): return other != id
            default: return true
            }
        }
        if !result.contains(.delete(id: id)) { result.append(.delete(id: id)) }
        return result
    }

    static func enqueueClearDone(_ ops: [PendingOp]) -> [PendingOp] {
        // Items added offline and already checked off never have to be sent.
        var result = ops.compactMap { op -> PendingOp? in
            switch op {
            case .add(_, _, _, true, _), .addWithPhoto(_, _, _, true): return nil
            case .addPhoto(_, _, _, _, _, true): return withoutItem(op)
            default: return op
            }
        }
        if result.last != .clearDone { result.append(.clearDone) }
        return result
    }

    /// Only the last move of an item counts.
    static func enqueueMove(_ ops: [PendingOp], id: Int, after: Int?) -> [PendingOp] {
        ops.filter { op in
            if case .move(let other, _) = op { return other != id }
            return true
        } + [.move(id: id, after: after)]
    }

    static func enqueueRename(_ ops: [PendingOp], name: String) -> [PendingOp] {
        ops.filter { op in
            if case .rename = op { return false }
            return true
        } + [.rename(name: name)]
    }

    // MARK: - Applying

    private static func key(_ text: String) -> String { text.trimmed.lowercased() }

    /// The list as the user should see it: last known state plus pending changes, in order.
    static func apply(_ base: OfflineSnapshot, _ ops: [PendingOp]) -> OfflineSnapshot {
        var state = base
        for op in ops {
            switch op {
            case .setDone(let id, let done):
                if let index = state.items.firstIndex(where: { $0.id == id }) { state.items[index].done = done }
            case .edit(let id, let text):
                if let index = state.items.firstIndex(where: { $0.id == id }) {
                    state.items[index].text = text
                    state.items[index].emoji = nil
                }
            case .delete(let id):
                state.items.removeAll { $0.id == id }
            case .clearDone:
                state.items.removeAll { $0.done }
            case .add(let clientId, let text, let author, let done, _):
                let wanted = key(text)
                // Same as the server: an open duplicate is skipped, a checked-off one comes back.
                if state.items.contains(where: { $0.photo == nil && !$0.done && key($0.text) == wanted }) { continue }
                if let index = state.items.firstIndex(where: { $0.photo == nil && $0.done && key($0.text) == wanted }) {
                    state.items[index].done = done
                    continue
                }
                insert(item(clientId, text, author, done, photo: nil), into: &state.items)
            case .addPhoto(let clientId, let photo, let text, let author, let remember, let done):
                insert(item(clientId, text, author, done, photo: photo), into: &state.items)
                if remember && !text.isEmpty { state.photos.insert(remembered(photo, text), at: 0) }
            case .rememberPhoto(let photo, let label):
                state.photos.insert(remembered(photo, label), at: 0)
            case .addWithPhoto(let clientId, let photo, let author, let done):
                let label = state.photos.first { $0.id == photo.id }?.label ?? ""
                insert(item(clientId, label, author, done, photo: photo), into: &state.items)
            case .move(let id, let after):
                guard let from = state.items.firstIndex(where: { $0.id == id }) else { continue }
                var rest = state.items
                let moved = rest.remove(at: from)
                if let after {
                    // Like the server: a missing target leaves the order as it is.
                    guard let target = rest.firstIndex(where: { $0.id == after }) else { continue }
                    rest.insert(moved, at: target + 1)
                } else {
                    rest.insert(moved, at: 0)
                }
                state.items = rest
            case .rename(let name):
                state.name = name
            case .forget(let photoId):
                state.photos.removeAll { $0.id == photoId }
            }
        }
        return state
    }

    private static func item(_ id: Int, _ text: String, _ author: String, _ done: Bool, photo: ItemPhoto?) -> ShoppingItem {
        ShoppingItem(id: id, text: text, emoji: nil, createdAt: nil, author: author.isEmpty ? nil : author, done: done, photo: photo)
    }

    private static func remembered(_ photo: ItemPhoto, _ label: String) -> RememberedPhoto {
        RememberedPhoto(id: photo.id, name: photo.name, label: label, thumb: photo.thumb, createdAt: nil)
    }

    /// New open items go before the checked-off ones, like on the server.
    private static func insert(_ item: ShoppingItem, into items: inout [ShoppingItem]) {
        if !item.done, let firstDone = items.firstIndex(where: { $0.done }) {
            items.insert(item, at: firstDone)
        } else {
            items.append(item)
        }
    }

    /// Names of the photos `snapshot` and `ops` show or still need (everything else may go).
    static func photoNames(_ snapshot: OfflineSnapshot?, _ ops: [PendingOp]) -> Set<String> {
        var names = Set(snapshot?.items.compactMap { $0.photo?.name } ?? [])
        names.formUnion(snapshot?.photos.map(\.name) ?? [])
        for op in ops {
            switch op {
            case .addPhoto(_, let photo, _, _, _, _), .addWithPhoto(_, let photo, _, _), .rememberPhoto(let photo, _):
                names.insert(photo.name)
            default: break
            }
        }
        return names
    }
}

extension PendingLogic {
    /// The add of `temp` is on the server as `real`: operations that referred to the
    /// temporary id now use the real one. Nil = the server skipped it (duplicate): its changes go too.
    static func remap(_ ops: [PendingOp], from temp: Int, to real: Int?) -> [PendingOp] {
        guard let real else {
            return ops.filter { op in
                if case .move(_, let after) = op, after == temp { return false }
                return !refersTo(op, id: temp)
            }
        }
        return ops.map { op in
            switch op {
            case .setDone(let id, let done) where id == temp: return .setDone(id: real, done: done)
            case .edit(let id, let text) where id == temp: return .edit(id: real, text: text)
            case .delete(let id) where id == temp: return .delete(id: real)
            case .move(let id, let after) where id == temp || after == temp:
                return .move(id: id == temp ? real : id, after: after == temp ? real : after)
            default: return op
            }
        }
    }

    /// The photo with temporary id `temp` was uploaded: later operations use the server's photo.
    static func remapPhoto(_ ops: [PendingOp], from temp: Int, to photo: ItemPhoto) -> [PendingOp] {
        ops.map { op in
            switch op {
            case .addWithPhoto(let id, let old, let author, let done) where old.id == temp:
                return .addWithPhoto(clientId: id, photo: photo, author: author, done: done)
            case .forget(let photoId) where photoId == temp:
                return .forget(photoId: photo.id)
            default:
                return op
            }
        }
    }
}
