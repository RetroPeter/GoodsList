import Foundation

/// Last known state of a list.
struct OfflineSnapshot: Codable {
    var name: String
    var items: [ShoppingItem]
    var photos: [RememberedPhoto]
    var revision: Int
    /// Lists kept only on this device: highest id ever handed out, so a
    /// deleted item's id is never reused (like on the server). Nil = none yet.
    var lastId: Int? = nil
}

/// What is stored per list: the last known state (if any) and the changes not yet sent.
struct OfflineState: Codable {
    /// Format of this file; a newer one (written by a newer app) is not read.
    static let currentVersion = 1

    var version: Int? = OfflineState.currentVersion
    var snapshot: OfflineSnapshot?
    var ops: [PendingOp]
}
