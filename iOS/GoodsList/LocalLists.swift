import Foundation

/// Lists kept only on this device: changes are applied at once instead of being sent.
enum LocalLists {
    /// Stands in for the server address of a list without server (offline cache key).
    static let server = "local:"

    static func newCode() -> String { UUID().uuidString.lowercased() }

    /// `ops` applied to `snapshot`. New items and photos get their final
    /// (positive) ids, so a local list never shows temporary ones. Ids are
    /// never handed out twice (`OfflineSnapshot.lastId`), like on the server.
    static func commit(_ snapshot: OfflineSnapshot, _ ops: [PendingOp], emojiOf: (String) -> String? = { _ in nil }) -> OfflineSnapshot {
        var state = PendingLogic.apply(snapshot, ops, emojiOf: emojiOf)
        let used = state.items.map(\.id) + state.items.compactMap { $0.photo?.id } + state.photos.map(\.id)
        var next = max(snapshot.lastId ?? 0, used.max() ?? 0)
        // Items and photos draw from one counter, so one map serves both.
        var ids: [Int: Int] = [:]
        func finalId(_ id: Int) -> Int {
            guard PendingLogic.isTemp(id) else { return id }
            if let known = ids[id] { return known }
            next += 1
            ids[id] = next
            return next
        }
        state.items = state.items.map { item in
            ShoppingItem(
                id: finalId(item.id), text: item.text, emoji: item.emoji, createdAt: item.createdAt,
                author: item.author, done: item.done,
                photo: item.photo.map { ItemPhoto(id: finalId($0.id), name: $0.name, thumb: $0.thumb) }
            )
        }
        state.photos = state.photos.map {
            RememberedPhoto(id: finalId($0.id), name: $0.name, label: $0.label, thumb: $0.thumb, createdAt: $0.createdAt)
        }
        state.lastId = next
        return state
    }

    /// Operations that rebuild `snapshot` on a server, like changes made
    /// offline: the items in their order, then remembered photos no item
    /// uses. `newId` hands out temporary ids. A photo used by several items
    /// is uploaded once.
    static func recreate(_ snapshot: OfflineSnapshot, newId: () -> Int) -> [PendingOp] {
        let remembered = Set(snapshot.photos.map(\.id))
        var uploaded: [Int: Int] = [:]
        var ops: [PendingOp] = snapshot.items.flatMap { item -> [PendingOp] in
            let author = item.author ?? ""
            let text = [item.emoji, item.text].compactMap { $0 }.joined(separator: " ")
            guard let photo = item.photo else {
                return [.add(clientId: newId(), text: text, author: author, done: item.done, whole: true, amount: item.amount)]
            }
            let id = newId()
            if let sent = uploaded[photo.id] {
                let add = PendingOp.addWithPhoto(
                    clientId: id, photo: ItemPhoto(id: sent, name: photo.name, thumb: photo.thumb), author: author, done: item.done
                )
                // A reused photo takes its amount in an edit once the item is on the server.
                return [add] + (item.amount.map { [PendingOp.edit(id: id, text: text, amount: $0)] } ?? [])
            }
            let temp = newId()
            uploaded[photo.id] = temp
            return [.addPhoto(
                clientId: id, photo: ItemPhoto(id: temp, name: photo.name, thumb: photo.thumb), text: text,
                author: author, remember: remembered.contains(photo.id), done: item.done, amount: item.amount
            )]
        }
        for photo in snapshot.photos where uploaded[photo.id] == nil {
            ops.append(.rememberPhoto(photo: ItemPhoto(id: newId(), name: photo.name, thumb: photo.thumb), label: photo.label))
        }
        return ops
    }
}
