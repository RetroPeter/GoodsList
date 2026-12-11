import Foundation
import XCTest
@testable import GoodsListLogic

final class PendingLogicTests: XCTestCase {
    private let cheese = ItemPhoto(id: -5, name: "local-1", thumb: true)

    private func snapshot(_ items: [ShoppingItem] = []) -> OfflineSnapshot {
        OfflineSnapshot(name: "Food", items: items, photos: [], revision: 0)
    }

    private func item(_ id: Int, _ text: String) -> ShoppingItem {
        ShoppingItem(id: id, text: text, emoji: nil, createdAt: nil, author: nil, done: false, photo: nil)
    }

    func testEditingAnUnsentItemKeepsItOneItem() {
        var ops = PendingLogic.enqueueAdd([], text: "Apples", author: "Pat", newId: { -1 })
        ops = PendingLogic.enqueueSetDone(ops, id: -1, done: true)
        ops = PendingLogic.enqueueEdit(ops, id: -1, text: "Apples, red")
        XCTAssertEqual(ops, [.add(clientId: -1, text: "Apples, red", author: "Pat", done: true, whole: true)])
    }

    func testDeletingAnUnsentRememberedPhotoKeepsOnlyThePhoto() {
        let ops: [PendingOp] = [.addPhoto(clientId: -6, photo: cheese, text: "Cheese", author: "Pat", remember: true, done: false)]
        XCTAssertEqual(PendingLogic.enqueueDelete(ops, id: -6), [.rememberPhoto(photo: cheese, label: "Cheese")])
        let view = PendingLogic.apply(snapshot(), PendingLogic.enqueueDelete(ops, id: -6))
        XCTAssertTrue(view.items.isEmpty)
        XCTAssertEqual(view.photos.map(\.label), ["Cheese"])
    }

    func testChangesFollowTheServerIdOfTheirItem() {
        let ops: [PendingOp] = [.setDone(id: -1, done: true), .edit(id: -1, text: "Pears"), .move(id: 3, after: -1), .delete(id: 2)]
        XCTAssertEqual(
            PendingLogic.remap(ops, from: -1, to: 9),
            [.setDone(id: 9, done: true), .edit(id: 9, text: "Pears"), .move(id: 3, after: 9), .delete(id: 2)]
        )
        // Skipped by the server (duplicate): its changes go too.
        XCTAssertEqual(PendingLogic.remap(ops, from: -1, to: nil), [.delete(id: 2)])
    }

    func testOlderSavedChangesStillRead() throws {
        // Saved before `whole` existed.
        let json = #"[{"add":{"clientId":-1,"text":"Milk","author":"","done":false}}]"#
        let ops = try JSONDecoder().decode([PendingOp].self, from: Data(json.utf8))
        XCTAssertEqual(ops, [.add(clientId: -1, text: "Milk", author: "", done: false, whole: nil)])
    }

    func testIdsOfDeletedLocalItemsAreNeverHandedOutAgain() {
        let first = LocalLists.commit(snapshot(), [.add(clientId: -1, text: "Milk", author: "", done: false, whole: nil)])
        let milk = first.items[0].id
        let empty = LocalLists.commit(first, [.delete(id: milk)])
        let again = LocalLists.commit(empty, [.add(clientId: -1, text: "Eggs", author: "", done: false, whole: nil)])
        XCTAssertGreaterThan(again.items[0].id, milk)
    }

    func testRebuildingOnAServerKeepsTextsWholeAndSendsUnusedPhotosOnce() {
        var base = snapshot([item(1, "Salt, coarse")])
        base.photos = [RememberedPhoto(id: 6, name: "local-2", label: "Bread", thumb: true, createdAt: nil)]
        var next = -1
        let ops = LocalLists.recreate(base) {
            defer { next -= 1 }
            return next
        }
        XCTAssertEqual(ops.first, PendingOp.add(clientId: -1, text: "Salt, coarse", author: "", done: false, whole: true))
        guard case .rememberPhoto(let photo, let label) = ops.last else { return XCTFail("\(ops)") }
        XCTAssertEqual(photo.name, "local-2")
        XCTAssertEqual(label, "Bread")
        XCTAssertEqual(ops.count, 2)
    }
}
