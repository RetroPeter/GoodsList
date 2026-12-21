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
        XCTAssertEqual(ops, [.add(clientId: -1, text: "Apples, red", author: "Pat", done: true, whole: true, amount: nil)])
    }

    func testDeletingAnUnsentRememberedPhotoKeepsOnlyThePhoto() {
        let ops: [PendingOp] = [.addPhoto(clientId: -6, photo: cheese, text: "Cheese", author: "Pat", remember: true, done: false, amount: nil)]
        XCTAssertEqual(PendingLogic.enqueueDelete(ops, id: -6), [.rememberPhoto(photo: cheese, label: "Cheese")])
        let view = PendingLogic.apply(snapshot(), PendingLogic.enqueueDelete(ops, id: -6))
        XCTAssertTrue(view.items.isEmpty)
        XCTAssertEqual(view.photos.map(\.label), ["Cheese"])
    }

    func testChangesFollowTheServerIdOfTheirItem() {
        let ops: [PendingOp] = [.setDone(id: -1, done: true), .edit(id: -1, text: "Pears", amount: nil), .move(id: 3, after: -1), .delete(id: 2)]
        XCTAssertEqual(
            PendingLogic.remap(ops, from: -1, to: 9),
            [.setDone(id: 9, done: true), .edit(id: 9, text: "Pears", amount: nil), .move(id: 3, after: 9), .delete(id: 2)]
        )
        // Skipped by the server (duplicate): its changes go too.
        XCTAssertEqual(PendingLogic.remap(ops, from: -1, to: nil), [.delete(id: 2)])
    }

    func testOlderSavedChangesStillRead() throws {
        // Saved before `whole` existed.
        let json = #"[{"add":{"clientId":-1,"text":"Milk","author":"","done":false}}]"#
        let ops = try JSONDecoder().decode([PendingOp].self, from: Data(json.utf8))
        XCTAssertEqual(ops, [.add(clientId: -1, text: "Milk", author: "", done: false, whole: nil, amount: nil)])
    }

    func testIdsOfDeletedLocalItemsAreNeverHandedOutAgain() {
        let first = LocalLists.commit(snapshot(), [.add(clientId: -1, text: "Milk", author: "", done: false, whole: nil, amount: nil)])
        let milk = first.items[0].id
        let empty = LocalLists.commit(first, [.delete(id: milk)])
        let again = LocalLists.commit(empty, [.add(clientId: -1, text: "Eggs", author: "", done: false, whole: nil, amount: nil)])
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
        XCTAssertEqual(ops.first, PendingOp.add(clientId: -1, text: "Salt, coarse", author: "", done: false, whole: true, amount: nil))
        guard case .rememberPhoto(let photo, let label) = ops.last else { return XCTFail("\(ops)") }
        XCTAssertEqual(photo.name, "local-2")
        XCTAssertEqual(label, "Bread")
        XCTAssertEqual(ops.count, 2)
    }
}

final class ServerAddressTests: XCTestCase {
    private func candidates(_ raw: String) -> [String] { Links.serverCandidates(raw).map(\.absoluteString) }

    func testWithoutASchemeHttpsComesFirstAndHttpOnlyOnTheLocalNetwork() {
        XCTAssertEqual(candidates(" 192.168.1.10:8080 "), ["https://192.168.1.10:8080/", "http://192.168.1.10:8080/"])
        XCTAssertEqual(candidates("nas.local/wek"), ["https://nas.local/wek/", "http://nas.local/wek/"])
        XCTAssertEqual(candidates("list.example.org"), ["https://list.example.org/"])
    }

    func testATypedSchemeIsTakenAsItIs() {
        XCTAssertEqual(candidates("http://192.168.1.10:8080"), ["http://192.168.1.10:8080/"])
        XCTAssertEqual(candidates("http://list.example.org"), [])
        XCTAssertEqual(candidates("  "), [])
    }
}

final class AmountTests: XCTestCase {
    func testDecimalCommaDoesNotSplit() {
        XCTAssertEqual(PendingLogic.splitText("1,5 l Milk, Bread,0,5 kg; Eggs"), ["1,5 l Milk", "Bread", "0,5 kg", "Eggs"])
    }

    func testAnAmountMakesItsOwnItemAndTheSameAmountIsADuplicate() {
        var next = 0
        let newId = { () -> Int in next -= 1; return next }
        var ops = PendingLogic.enqueueAdd([], text: "Milk, Bread", amount: " 2  l ", author: "", newId: newId)
        ops = PendingLogic.enqueueAdd(ops, text: "milk, bread", amount: "2 L", author: "", newId: newId)
        ops = PendingLogic.enqueueAdd(ops, text: "Milk", author: "", newId: newId)
        let items = PendingLogic.apply(OfflineSnapshot(name: "Food", items: [], photos: [], revision: 0), ops).items
        XCTAssertEqual(items.map(\.text), ["Milk, Bread", "Milk"])
        XCTAssertEqual(items.map(\.amount), ["2 l", nil])
    }

    func testEditingChangesOrRemovesTheAmount() {
        var ops = PendingLogic.enqueueAdd([], text: "Flour", amount: "1 kg", author: "", newId: { -1 })
        ops = PendingLogic.enqueueEdit(ops, id: -1, text: "Flour", amount: "")
        XCTAssertEqual(ops, [.add(clientId: -1, text: "Flour", author: "", done: false, whole: true, amount: nil)])
        ops = PendingLogic.enqueueEdit([], id: 4, text: "Sugar", amount: "2 kg")
        ops = PendingLogic.enqueueEdit(ops, id: 4, text: "Brown sugar")
        XCTAssertEqual(ops, [.edit(id: 4, text: "Brown sugar", amount: "2 kg")])
    }

    func testAPhotoKeepsItsAmountAndAnEditChangesIt() {
        let cheese = ItemPhoto(id: -2, name: "local-1", thumb: true)
        var ops: [PendingOp] = [.addPhoto(clientId: -1, photo: cheese, text: "Cheese", author: "", remember: false, done: false, amount: "200 g")]
        let shown = PendingLogic.apply(OfflineSnapshot(name: "Food", items: [], photos: [], revision: 0), ops).items
        XCTAssertEqual(shown.first?.amount, "200 g")
        ops = PendingLogic.enqueueEdit(ops, id: -1, text: "Brie", amount: "300 g")
        XCTAssertEqual(ops, [.addPhoto(clientId: -1, photo: cheese, text: "Brie", author: "", remember: false, done: false, amount: "300 g")])
    }

    func testAKnownWordShowsItsEmojiAtOnceAndATypedOneWins() {
        let emojiOf = { (text: String) -> String? in text.lowercased() == "joghurt" ? "🥛" : nil }
        let ops: [PendingOp] = [
            .add(clientId: -1, text: "joghurt", author: "", done: false, whole: nil, amount: nil),
            .add(clientId: -2, text: "🍓 Joghurt", author: "", done: false, whole: true, amount: "2 Stück"),
            .add(clientId: -3, text: "Bio-Joghurt", author: "", done: false, whole: nil, amount: nil),
        ]
        let empty = OfflineSnapshot(name: "Food", items: [], photos: [], revision: 0)
        let items = PendingLogic.apply(empty, ops, emojiOf: emojiOf).items
        XCTAssertEqual(items.map(\.emoji), ["🥛", "🍓", nil])
        // A list on this device keeps the emoji.
        XCTAssertEqual(LocalLists.commit(empty, Array(ops.prefix(1)), emojiOf: emojiOf).items.first?.emoji, "🥛")
    }

    func testUnitChips() {
        XCTAssertEqual(Amount.withUnit("2", "kg"), "2 kg")
        XCTAssertEqual(Amount.withUnit("2 kg", "g"), "2 g")
        XCTAssertEqual(Amount.withUnit("1,5kg", "l"), "1,5 l")
        XCTAssertEqual(Amount.withUnit("1 Bündel", "kg"), "1 Bündel kg")
        XCTAssertEqual(Amount.change(" 2  kg ", old: "2 kg"), nil)
        XCTAssertEqual(Amount.change("", old: "2 kg"), "")
    }
}

/// Same cases as the server's split_emoji: both sides must agree.
final class EmojiTextTests: XCTestCase {
    private func check(_ text: String, _ emoji: String?, _ rest: String) {
        let split = EmojiText.split(text)
        XCTAssertEqual(split.emoji, emoji, text)
        XCTAssertEqual(split.text, rest, text)
    }

    func testTheFirstEmojiAnywhereBecomesThePicture() {
        check("Milch 🥛", "🥛", "Milch")
        check("Brot🍞", "🍞", "Brot")
        check("🧀 Käse", "🧀", "Käse")
        check("Party 🎉 Deko 🎈", "🎉", "Party Deko 🎈")
        check("Gut 👍🏽", "👍🏽", "Gut")
        check("Familie 👨‍👩‍👧", "👨‍👩‍👧", "Familie")
        check("🇩🇪 Bier", "🇩🇪", "Bier")
        check("Kaffee ☕️", "☕️", "Kaffee")
        check("Hafermilch", nil, "Hafermilch")
    }

    func testAnUnsentItemShowsItsEmojiAsPicture() {
        let view = PendingLogic.apply(OfflineSnapshot(name: "Food", items: [], photos: [], revision: 0),
                                      [.add(clientId: -1, text: "Milch 🥛", author: "Pat", done: false, whole: nil, amount: nil)])
        XCTAssertEqual(view.items.first?.text, "Milch")
        XCTAssertEqual(view.items.first?.emoji, "🥛")
    }
}
