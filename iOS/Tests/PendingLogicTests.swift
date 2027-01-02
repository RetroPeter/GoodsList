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

    func testALocalListKeepsAmounts() {
        let ops = PendingLogic.enqueueAdd([], text: "Flour", amount: "2 kg", author: "Pat", newId: { -1 })
        let first = LocalLists.commit(snapshot(), ops)
        XCTAssertEqual(first.items.map(\.amount), ["2 kg"])
        let second = LocalLists.commit(first, [.add(clientId: -1, text: "Milk", author: "Pat", done: false, whole: nil, amount: nil)])
        XCTAssertEqual(second.items.map(\.amount), ["2 kg", nil])
        XCTAssertEqual(second.items.map(\.id), [1, 2])
    }

    func testChangingOnlyTheAmountKeepsTheEmoji() {
        var pizza = item(5, "Pizza")
        pizza.emoji = "🎉"
        let ops = PendingLogic.enqueueEdit([], id: 5, text: pizza.changedText(" Pizza "), amount: "2")
        let view = PendingLogic.apply(snapshot([pizza]), ops, emojiOf: { _ in "🍕" })
        XCTAssertEqual(view.items.map(\.displayText), ["🎉 Pizza"])
        XCTAssertEqual(view.items.map(\.amount), ["2"])
        XCTAssertEqual(pizza.changedText("Pasta"), "Pasta")
    }

    func testDeletingAnUnsentRememberedPhotoKeepsOnlyThePhoto() {
        let ops: [PendingOp] = [.addPhoto(clientId: -6, photo: cheese, text: "Cheese", author: "Pat", remember: true, done: false, amount: nil)]
        XCTAssertEqual(PendingLogic.enqueueDelete(ops, id: -6), [.rememberPhoto(photo: cheese, label: "Cheese")])
        let view = PendingLogic.apply(snapshot(), PendingLogic.enqueueDelete(ops, id: -6))
        XCTAssertTrue(view.items.isEmpty)
        XCTAssertEqual(view.photos.map(\.label), ["Cheese"])
    }

    func testChangesFollowTheServerIdOfTheirItem() {
        let ops: [PendingOp] = [.setDone(id: -1, done: true), .edit(id: -1, text: "Pears", amount: nil, persist: nil), .move(id: 3, after: -1), .delete(id: 2)]
        XCTAssertEqual(
            PendingLogic.remap(ops, from: -1, to: 9),
            [.setDone(id: 9, done: true), .edit(id: 9, text: "Pears", amount: nil, persist: nil), .move(id: 3, after: 9), .delete(id: 2)]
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

    // MARK: - Remembered photos and undo

    private let bread = ItemPhoto(id: 7, name: "bread.jpg", thumb: true)

    private func photoItem(_ id: Int, _ text: String, _ photo: ItemPhoto, done: Bool = false) -> ShoppingItem {
        ShoppingItem(id: id, text: text, emoji: nil, createdAt: nil, author: "Pat", done: done, photo: photo, amount: "2 kg")
    }

    func testAPhotoItemWithoutATextCanBeEdited() {
        let item = photoItem(3, "", bread)
        let ops = PendingLogic.enqueueEdit([], id: 3, text: item.changedText(""), amount: "3 kg")
        XCTAssertEqual(ops, [.edit(id: 3, text: nil, amount: "3 kg", persist: nil)])
        XCTAssertEqual(PendingLogic.apply(snapshot([item]), ops).items.map(\.amount), ["3 kg"])
        XCTAssertEqual(PendingLogic.enqueueEdit([], id: 3, text: nil), [])
    }

    func testRememberingAndForgettingAPhotoWhileEditing() {
        let item = photoItem(3, "Bread", bread)
        var ops = PendingLogic.enqueueEdit([], id: 3, text: nil, persist: true)
        var view = PendingLogic.apply(snapshot([item]), ops)
        XCTAssertEqual(view.photos.map(\.label), ["Bread"])
        // Later edits of the item keep what was set before.
        ops = PendingLogic.enqueueEdit(ops, id: 3, text: "Rye bread")
        XCTAssertEqual(ops, [.edit(id: 3, text: "Rye bread", amount: nil, persist: true)])
        view = PendingLogic.apply(view, PendingLogic.enqueueEdit([], id: 3, text: nil, persist: false))
        XCTAssertTrue(view.photos.isEmpty)
        XCTAssertEqual(view.items.map(\.photo?.id), [7])
    }

    func testAPhotoRememberedWhileEditingStaysWhenTheItemGoes() {
        let edited = PendingLogic.enqueueEdit([], id: 3, text: nil, persist: true)
        let ops = PendingLogic.enqueueDelete(edited, id: 3)
        XCTAssertEqual(ops, edited + [.delete(id: 3)])
        let view = PendingLogic.apply(snapshot([photoItem(3, "Bread", bread)]), ops)
        XCTAssertTrue(view.items.isEmpty)
        XCTAssertEqual(view.photos.map(\.label), ["Bread"])
        XCTAssertEqual(PendingLogic.enqueueDelete(PendingLogic.enqueueEdit([], id: 3, text: "Rye"), id: 3), [.delete(id: 3)])
    }

    func testRenamingARememberedPhotoRenamesItsItems() {
        var list = snapshot([photoItem(3, "Bread", bread), item(4, "Milk")])
        list.photos = [RememberedPhoto(id: 7, name: "bread.jpg", label: "Bread", thumb: true, createdAt: nil)]
        var ops = PendingLogic.enqueueRelabel([], photoId: 7, label: "Rye")
        ops = PendingLogic.enqueueRelabel(ops, photoId: 7, label: "Rye bread")
        XCTAssertEqual(ops, [.relabel(photoId: 7, label: "Rye bread")])
        let view = PendingLogic.apply(list, ops)
        XCTAssertEqual(view.photos.map(\.label), ["Rye bread"])
        XCTAssertEqual(view.items.map(\.text), ["Rye bread", "Milk"])
        XCTAssertEqual(PendingLogic.enqueueForget(ops, photoId: 7), [.forget(photoId: 7)])
        // Renamed before its upload: the name follows the photo to the server.
        XCTAssertEqual(
            PendingLogic.remapPhoto([.relabel(photoId: -5, label: "Gouda")], from: -5, to: bread),
            [.relabel(photoId: 7, label: "Gouda")]
        )
    }

    func testUndoBringsBackTheWholeItem() {
        var pizza = item(5, "Pizza")
        pizza.emoji = "🎉"
        pizza.amount = "2"
        pizza.done = true
        let removed = PendingLogic.enqueueDelete([], id: 5)
        let ops = PendingLogic.enqueueRestore(removed, item: pizza, newId: { -1 })
        XCTAssertEqual(ops, [.delete(id: 5), .add(clientId: -1, text: "🎉 Pizza", author: "", done: true, whole: true, amount: "2")])
        let view = PendingLogic.apply(snapshot([pizza]), ops)
        XCTAssertEqual(view.items.map(\.displayText), ["🎉 Pizza"])
        XCTAssertEqual(view.items.map(\.done), [true])
        XCTAssertEqual(view.items.map(\.amount), ["2"])
    }

    func testUndoOfAPhotoItem() {
        XCTAssertEqual(
            PendingLogic.enqueueRestore([], item: photoItem(3, "Bread", bread), newId: { -1 }),
            [.addWithPhoto(clientId: -1, photo: bread, author: "Pat", done: false, text: "Bread", amount: "2 kg")]
        )
        // Never sent: the photo itself has to go to the server.
        XCTAssertEqual(
            PendingLogic.enqueueRestore([], item: photoItem(-6, "Cheese", cheese), newId: { -7 }),
            [.addPhoto(clientId: -7, photo: cheese, text: "Cheese", author: "Pat", remember: false, done: false, amount: "2 kg")]
        )
        // Still waiting as a remembered photo: sent once, the item follows with the real photo.
        let waiting: [PendingOp] = [.rememberPhoto(photo: cheese, label: "Cheese")]
        let ops = PendingLogic.enqueueRestore(waiting, item: photoItem(-6, "Cheese", cheese), newId: { -7 })
        XCTAssertEqual(
            PendingLogic.remapPhoto(Array(ops.dropFirst()), from: cheese.id, to: bread),
            [.addWithPhoto(clientId: -7, photo: bread, author: "Pat", done: false, text: "Cheese", amount: "2 kg")]
        )
    }

    // MARK: - Servers

    func testMembershipsSavedBeforeSeveralServersStillRead() throws {
        let saved = try JSONDecoder().decode([Membership].self, from: Data(#"[{"code":"a","name":"Food"}]"#.utf8))
        XCTAssertEqual(saved, [Membership(code: "a", name: "Food")])
    }

    func testOnlyTheLocalNetworkMayHaveItsOwnCertificate() {
        for host in ["192.168.1.5", "nas", "nas.local"] { XCTAssertTrue(Links.allowsOwnCertificate(host), host) }
        for host in ["example.org", "nas.lan", "8.8.8.8"] { XCTAssertFalse(Links.allowsOwnCertificate(host), host) }
        XCTAssertEqual(Links.label("https://list.example.org/"), "list.example.org")
        XCTAssertEqual(Links.label("http://nas:8000/"), "http://nas:8000")
    }

    func testACertificateIsTrustedPerServerAndOnlyAsShown() throws {
        let name = "GoodsListTests-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let trust = CertTrust(defaults: defaults)
        let url = URL(string: "https://NAS/list")
        XCTAssertFalse(trust.accepts(endpoint: "nas:443", fingerprint: "AA", subject: "nas"))
        let first = try XCTUnwrap(trust.refusedCert(for: url))
        XCTAssertNil(first.previous)
        trust.trust(first)
        XCTAssertTrue(trust.accepts(endpoint: "nas:443", fingerprint: "AA", subject: "nas"))
        XCTAssertNil(trust.refusedCert(for: url))
        XCTAssertFalse(trust.accepts(endpoint: "nas:8443", fingerprint: "AA", subject: "nas"))
        XCTAssertFalse(trust.accepts(endpoint: "nas:443", fingerprint: "BB", subject: "nas"))
        XCTAssertEqual(trust.refusedCert(for: url)?.previous, "AA")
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

/// The same file lies in every project: all apps decide alike where http may go.
final class SharedServerAddressTests: XCTestCase {
    private struct Cases: Decodable {
        struct Host: Decodable { let host: String; let local: Bool }
        struct Address: Decodable { let url: String; let allowed: Bool }
        struct Candidate: Decodable { let input: String; let urls: [String] }
        let hosts: [Host]
        let urls: [Address]
        let candidates: [Candidate]
    }

    func testAllAppsDecideAlike() throws {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../testdata/server-addresses.json")
        let cases = try JSONDecoder().decode(Cases.self, from: Data(contentsOf: file))
        for c in cases.hosts {
            XCTAssertEqual(Links.isLocalHost(c.host), c.local, c.host)
        }
        for c in cases.urls {
            XCTAssertEqual(URL(string: c.url).flatMap(Links.cleanBase) != nil, c.allowed, c.url)
        }
        for c in cases.candidates {
            // the app keeps one slash at the end of an address
            let found = Links.serverCandidates(c.input).map { String($0.absoluteString.dropLast()) }
            XCTAssertEqual(found, c.urls, c.input)
        }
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
        XCTAssertEqual(ops, [.edit(id: 4, text: "Brown sugar", amount: "2 kg", persist: nil)])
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
        XCTAssertEqual(Amount.withUnit("2", "Glas"), "2 Glas")
        XCTAssertEqual(Amount.withUnit("2 Glas", "Flasche"), "2 Flasche")
        XCTAssertEqual(Amount.withUnit("1 jar", "bottle"), "1 bottle")
        XCTAssertEqual(Amount.withUnit("3 Flasche", "Stück"), "3 Stück")
        XCTAssertEqual(Amount.change(" 2  kg ", old: "2 kg"), nil)
        XCTAssertEqual(Amount.change("", old: "2 kg"), "")
    }

    func testLargeTextIsOffAtFirstAndKeepsTheSize() {
        XCTAssertEqual(TextSize.scale(on: false, size: "huge"), 1)
        XCTAssertEqual(TextSize.scale(on: true, size: "large"), 1.25)
        XCTAssertEqual(TextSize.scale(on: true, size: "larger"), 1.5)
        XCTAssertEqual(TextSize.scale(on: true, size: "huge"), 1.75)
        // An unknown saved value falls back to the first size.
        XCTAssertEqual(TextSize.scale(on: true, size: "giant"), 1.25)
    }

    func testTheUnitsFollowTheLanguageOfTheApp() {
        let saved = UserDefaults.standard.string(forKey: AppLanguage.storageKey)
        defer { UserDefaults.standard.set(saved, forKey: AppLanguage.storageKey) }
        UserDefaults.standard.set("en", forKey: AppLanguage.storageKey)
        XCTAssertEqual(Amount.units.suffix(2), ["jar", "bottle"])
        UserDefaults.standard.set("de", forKey: AppLanguage.storageKey)
        XCTAssertEqual(Amount.units.suffix(2), ["Glas", "Flasche"])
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
