import CryptoKit
import Foundation

/// Encrypted offline cache, one file per list and a folder with its photos
/// (AES-GCM 256). The key is random, lives only in the keychain of this
/// device and is not part of any backup. File names are hashes: they reveal
/// neither server, list code nor photo name.
/// The copy of a list kept only on this device is the list itself: it is
/// never deleted because it cannot be read (it may be readable again later).
enum OfflineStore {
    /// The saved copy of a list cannot be read right now; it is left untouched.
    struct Unreadable: LocalizedError {
        var errorDescription: String? {
            loc("Diese Liste kann gerade nicht gelesen werden. Sie bleibt unverändert gespeichert – starte die App neu und versuche es erneut.")
        }
    }

    private static let keyAccount = "offline-cache-key"

    private static func directory() -> URL? {
        guard let base = try? FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
        ) else { return nil }
        let dir = base.appendingPathComponent("offline", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            excludeFromBackup(dir)
        }
        return dir
    }

    private static func excludeFromBackup(_ url: URL) {
        var target = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? target.setResourceValues(values)
    }

    private static func hash(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    private static func name(server: String, code: String) -> String {
        hash("\(server)|\(code)")
    }

    private static func photoDirectory(server: String, code: String) -> URL? {
        directory()?.appendingPathComponent(name(server: server, code: code), isDirectory: true)
    }

    private static func photoURL(server: String, code: String, name photo: String, thumb: Bool) -> URL? {
        photoDirectory(server: server, code: code)?.appendingPathComponent(hash(photo) + (thumb ? ".thumb" : ".full"))
    }

    private static func fileURL(server: String, code: String) -> URL? {
        directory()?.appendingPathComponent(name(server: server, code: code) + ".bin")
    }

    /// Nil = no key yet. Throws when the keychain cannot be read: then no new key may replace the old one.
    private static func key(create: Bool) throws -> SymmetricKey? {
        if let stored = try KeychainStore.read(account: keyAccount),
           let data = Data(base64Encoded: stored), data.count == 32 {
            return SymmetricKey(data: data)
        }
        guard create else { return nil }
        let key = SymmetricKey(size: .bits256)
        let data = key.withUnsafeBytes { Data($0) }
        try KeychainStore.save(data.base64EncodedString(), account: keyAccount)
        return key
    }

    // MARK: - API

    private static func isLocal(_ server: String) -> Bool { server == LocalLists.server }

    /// Nil = nothing saved. A server list that cannot be read is dropped (the server has it);
    /// a list kept only on this device throws `Unreadable` instead, and so does every list
    /// while the keychain cannot be read.
    static func load(server: String, code: String) throws -> OfflineState? {
        guard let url = fileURL(server: server, code: code),
              FileManager.default.fileExists(atPath: url.path) else { return nil }
        let saved: SymmetricKey?
        do { saved = try key(create: false) } catch { throw Unreadable() }
        guard let encrypted = try? Data(contentsOf: url),
              let key = saved,
              let box = try? AES.GCM.SealedBox(combined: encrypted),
              let plain = try? AES.GCM.open(box, using: key, authenticating: Data(name(server: server, code: code).utf8)),
              let state = try? JSONDecoder().decode(OfflineState.self, from: plain),
              (state.version ?? 0) <= OfflineState.currentVersion else {
            if isLocal(server) { throw Unreadable() }
            try? FileManager.default.removeItem(at: url)
            return nil
        }
        return state
    }

    /// False = not written (e.g. storage full).
    @discardableResult
    static func save(_ state: OfflineState, server: String, code: String) -> Bool {
        guard let url = fileURL(server: server, code: code) else { return false }
        if state.snapshot == nil && state.ops.isEmpty {
            try? FileManager.default.removeItem(at: url)
            return true
        }
        guard let key = try? key(create: true),
              let plain = try? JSONEncoder().encode(state),
              let sealed = try? AES.GCM.seal(plain, using: key, authenticating: Data(name(server: server, code: code).utf8)),
              let combined = sealed.combined else { return false }
        do {
            try combined.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            excludeFromBackup(url)
            return true
        } catch {
            return false
        }
    }

    /// Something is saved for the list (readable or not).
    static func exists(server: String, code: String) -> Bool {
        fileURL(server: server, code: code).map { FileManager.default.fileExists(atPath: $0.path) } ?? false
    }

    /// The list and its photos.
    static func delete(server: String, code: String) {
        if let url = fileURL(server: server, code: code) { try? FileManager.default.removeItem(at: url) }
        if let dir = photoDirectory(server: server, code: code) { try? FileManager.default.removeItem(at: dir) }
    }

    // MARK: - Photos

    /// JPEG of a photo of the list (`thumb` = the thumbnail); nil = not on this device.
    static func photo(server: String, code: String, name photo: String, thumb: Bool) -> Data? {
        guard let url = photoURL(server: server, code: code, name: photo, thumb: thumb),
              let encrypted = try? Data(contentsOf: url) else { return nil }
        let saved: SymmetricKey?
        do { saved = try key(create: false) } catch { return nil }
        guard let key = saved,
              let box = try? AES.GCM.SealedBox(combined: encrypted),
              let plain = try? AES.GCM.open(box, using: key) else {
            if !isLocal(server) { try? FileManager.default.removeItem(at: url) }
            return nil
        }
        return plain
    }

    static func savePhoto(_ jpeg: Data, server: String, code: String, name photo: String, thumb: Bool) {
        guard let url = photoURL(server: server, code: code, name: photo, thumb: thumb),
              let key = try? key(create: true),
              let combined = try? AES.GCM.seal(jpeg, using: key).combined else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? combined.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    /// Deletes every photo of the list except `names`.
    static func keepPhotos(_ names: Set<String>, server: String, code: String) {
        guard let dir = photoDirectory(server: server, code: code),
              let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { return }
        let kept = Set(names.flatMap { [hash($0) + ".thumb", hash($0) + ".full"] })
        for file in files where !kept.contains(file.lastPathComponent) {
            try? FileManager.default.removeItem(at: file)
        }
    }

    /// The photo got its server name after the upload.
    static func renamePhoto(from old: String, to new: String, server: String, code: String) {
        for thumb in [true, false] {
            guard let from = photoURL(server: server, code: code, name: old, thumb: thumb),
                  let to = photoURL(server: server, code: code, name: new, thumb: thumb) else { continue }
            try? FileManager.default.moveItem(at: from, to: to)
        }
    }

    /// The photos of a list moving to a server (local list uploaded).
    static func movePhotos(fromServer: String, fromCode: String, toServer: String, toCode: String) {
        guard let from = photoDirectory(server: fromServer, code: fromCode),
              let to = photoDirectory(server: toServer, code: toCode),
              FileManager.default.fileExists(atPath: from.path) else { return }
        try? FileManager.default.removeItem(at: to)
        try? FileManager.default.moveItem(at: from, to: to)
    }

    /// The list is reached under another address now: its copy, photos and changes go along.
    /// False = they could not be moved and stay where they are.
    static func move(code: String, from old: String, to new: String) -> Bool {
        do {
            if let state = try load(server: old, code: code), !save(state, server: new, code: code) { return false }
        } catch {
            return false
        }
        movePhotos(fromServer: old, fromCode: code, toServer: new, toCode: code)
        delete(server: old, code: code)
        return true
    }

    /// All cached lists and the key (leaving every list).
    static func deleteAll() {
        if let dir = directory() {
            try? FileManager.default.removeItem(at: dir)
        }
        KeychainStore.delete(account: keyAccount)
    }
}
