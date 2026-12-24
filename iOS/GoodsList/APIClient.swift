import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if canImport(Security)
import Security
#endif

/// Servers that identified themselves as GoodsList since the last interruption.
private final class IdentifiedServers: @unchecked Sendable {
    static let shared = IdentifiedServers()
    private let lock = NSLock()
    private var urls: Set<URL> = []

    func contains(_ url: URL) -> Bool { lock.withLock { urls.contains(url) } }
    func insert(_ url: URL) { lock.withLock { _ = urls.insert(url) } }
    func remove(_ url: URL) { lock.withLock { _ = urls.remove(url) } }
    func removeAll() { lock.withLock { urls.removeAll() } }
}

private final class SessionDelegate: NSObject, URLSessionTaskDelegate {
    /// Follows redirects only on the server itself, so a list code never moves on to another one.
    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
    ) {
        let allowed = response.url.flatMap { from in request.url.map { Links.isSameServer(from, $0) } } ?? false
        completionHandler(allowed ? request : nil)
    }

    #if canImport(Security)
    /// A certificate the system does not trust is accepted only when the user trusted exactly it, see `CertTrust`.
    func urlSession(
        _ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        let space = challenge.protectionSpace
        guard space.authenticationMethod == NSURLAuthenticationMethodServerTrust, let trust = space.serverTrust,
              Links.allowsOwnCertificate(space.host), !SecTrustEvaluateWithError(trust, nil),
              let leaf = (SecTrustCopyCertificateChain(trust) as? [SecCertificate])?.first else {
            return completionHandler(.performDefaultHandling, nil)
        }
        let trusted = CertTrust.shared.accepts(
            endpoint: CertTrust.endpoint(host: space.host, port: space.port),
            fingerprint: CertTrust.fingerprint(SecCertificateCopyData(leaf) as Data),
            subject: SecCertificateCopySubjectSummary(leaf) as String? ?? ""
        )
        // Refused: the system rejects the connection, the error then carries the certificate.
        completionHandler(trusted ? .useCredential : .performDefaultHandling, trusted ? URLCredential(trust: trust) : nil)
    }
    #endif
}

/// Nothing but GET /info leaves this client before the server has identified
/// itself as GoodsList: no list code, no text, no photo. After every
/// interrupted request and `networkMayHaveChanged` it asks again, as someone
/// else may answer at the address by then.

struct APIClient {
    let baseURL: URL
    let listCode: String?
    private let session: URLSession

    private static let defaultSession: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 50
        configuration.timeoutIntervalForResource = 120
        return makeSession(configuration)
    }()

    static func makeSession(_ configuration: URLSessionConfiguration) -> URLSession {
        URLSession(configuration: configuration, delegate: SessionDelegate(), delegateQueue: nil)
    }

    init(baseURL: URL, listCode: String? = nil, session: URLSession? = nil) {
        self.baseURL = baseURL
        self.listCode = listCode
        self.session = session ?? Self.defaultSession
    }

    /// Another network, or back from the background: every server has to identify itself again.
    static func networkMayHaveChanged() { IdentifiedServers.shared.removeAll() }

    // MARK: - Request plumbing

    private func makeURL(_ path: String, query: [URLQueryItem] = []) throws -> URL {
        guard var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else {
            throw URLError(.badURL)
        }
        var basePath = components.path
        if !basePath.hasSuffix("/") { basePath += "/" }
        components.path = basePath + path
        components.queryItems = query.isEmpty ? nil : query
        if let encoded = components.percentEncodedQuery {
            components.percentEncodedQuery = encoded.replacingOccurrences(of: "+", with: "%2B")
        }
        guard let url = components.url else { throw URLError(.badURL) }
        return url
    }

    private func request(
        path: String,
        method: String = "GET",
        body: Data? = nil,
        query: [URLQueryItem] = [],
        timeout: TimeInterval? = nil,
        headers: [String: String] = [:]
    ) throws -> URLRequest {
        var request = URLRequest(url: try makeURL(path, query: query))
        request.httpMethod = method
        request.httpBody = body
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if body != nil {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        for (name, value) in headers {
            request.setValue(value, forHTTPHeaderField: name)
        }
        if let timeout {
            request.timeoutInterval = timeout
        }
        return request
    }

    private func json(_ object: [String: Any]) throws -> Data {
        try JSONSerialization.data(withJSONObject: object)
    }

    private func validated(_ data: Data, _ response: URLResponse) throws -> Data {
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        if http.statusCode == 429 {
            let wait = (http.value(forHTTPHeaderField: "Retry-After").flatMap { Int($0) } ?? 60)
            throw AppError.rateLimited(seconds: min(max(wait, 1), 3600))
        }
        // A redirect to another server, not followed.
        if (300..<400).contains(http.statusCode) { throw AppError.notGoodsList }
        guard (200..<300).contains(http.statusCode) else {
            let detail = (try? JSONDecoder().decode(APIErrorBody.self, from: data).detail)
                ?? "HTTP \(http.statusCode)"
            throw AppError.server(detail)
        }
        return data
    }

    private func perform(_ request: URLRequest, upload: Data? = nil) async throws -> Data {
        if !IdentifiedServers.shared.contains(baseURL) { _ = try await info() }
        var request = request
        if let listCode {
            request.setValue(listCode, forHTTPHeaderField: "X-GoodsList-List")
        }
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await exchange(request, upload: upload)
        } catch {
            IdentifiedServers.shared.remove(baseURL)
            throw error
        }
        return try validated(data, response)
    }

    /// One request; a refused certificate becomes an error of its own.
    private func exchange(_ request: URLRequest, upload: Data? = nil) async throws -> (Data, URLResponse) {
        guard Links.cleanBase(baseURL) != nil else { throw AppError.httpsRequired }
        do {
            if let upload { return try await session.upload(for: request, from: upload) }
            return try await session.data(for: request)
        } catch let error as URLError where CertTrust.failures.contains(error.code) {
            throw AppError.untrustedCertificate(CertTrust.shared.refusedCert(for: error.failingURL ?? request.url))
        }
    }

    private func decode<T: Decodable>(_ data: Data, as type: T.Type) throws -> T {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(type, from: data)
    }

    private func send<T: Decodable>(_ request: URLRequest, as type: T.Type) async throws -> T {
        try decode(try await perform(request), as: type)
    }

    // MARK: - Server

    /// Throws `AppError.notGoodsList` for every answer that is not a GoodsList server's.
    func info(timeout: TimeInterval = 10) async throws -> APIInfo {
        let (data, response) = try await exchange(try request(path: "info", timeout: timeout))
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        // A busy server or a proxy without its server says nothing about who it is.
        if status == 429 { _ = try validated(data, response) }
        if status == 408 || status >= 500 { throw AppError.server("HTTP \(status)") }
        guard (200..<300).contains(status), let info = try? decode(data, as: APIInfo.self), info.isGoodsList else {
            IdentifiedServers.shared.remove(baseURL)
            throw AppError.notGoodsList
        }
        IdentifiedServers.shared.insert(baseURL)
        return info
    }

    /// The server's privacy notice as Markdown; fails when the server has none.
    func privacyText(language: String) async throws -> String {
        let data = try await perform(request(path: "privacy", query: [URLQueryItem(name: "lang", value: language)]))
        return String(decoding: data, as: UTF8.self)
    }

    func words() async throws -> WordsResponse {
        try await send(request(path: "words"), as: WordsResponse.self)
    }

    func emojiCatalog() async throws -> [EmojiEntry] {
        let data = try await perform(request(path: "emoji/emoji.json"))
        return try JSONDecoder().decode(EmojiCatalog.self, from: data).emojis
    }

    // MARK: - Lists and bundles

    func createList(name: String) async throws -> CreatedList {
        let body = try json(["name": name])
        return try await send(request(path: "lists", method: "POST", body: body), as: CreatedList.self)
    }

    func createBundle(codes: [String]) async throws -> String {
        let body = try json(["codes": codes])
        return try await send(request(path: "bundles", method: "POST", body: body), as: BundleToken.self).token
    }

    func fetchBundle(token: String) async throws -> [Membership] {
        let req = try request(path: "bundle", headers: ["X-GoodsList-Bundle": token])
        return try await send(req, as: BundleResponse.self).lists
    }

    func fetchList() async throws -> ListData {
        try await send(request(path: "list"), as: ListData.self)
    }

    func renameList(_ name: String) async throws {
        let body = try json(["name": name])
        _ = try await perform(request(path: "list", method: "PATCH", body: body))
    }

    /// Deletes the whole list on the server, for everyone who has its code.
    func deleteList() async throws {
        _ = try await perform(request(path: "list", method: "DELETE"))
    }

    func waitForChange(since revision: Int) async throws -> EventsResponse {
        try await send(
            request(path: "events", query: [URLQueryItem(name: "since", value: String(revision))], timeout: 45),
            as: EventsResponse.self
        )
    }

    // MARK: - Items

    /// `single`: one item with exactly this text, even with commas; else split like typed text. So does an `amount`.
    @discardableResult
    func addItems(_ text: String, author: String, single: Bool = false, amount: String? = nil) async throws -> AddResponse {
        var object: [String: Any] = ["text": text]
        if single { object["single"] = true }
        if let amount { object["amount"] = amount }
        if !author.isEmpty { object["author"] = author }
        return try await send(request(path: "items", method: "POST", body: try json(object)), as: AddResponse.self)
    }

    /// `text`: nil = the photo's label.
    func addPhotoItem(photoID: Int, author: String, text: String? = nil, amount: String? = nil) async throws -> AddResponse {
        var object: [String: Any] = ["photo_id": photoID]
        if let text { object["text"] = text }
        if let amount { object["amount"] = amount }
        if !author.isEmpty { object["author"] = author }
        return try await send(request(path: "items", method: "POST", body: try json(object)), as: AddResponse.self)
    }

    func setDone(itemID: Int, done: Bool) async throws {
        let body = try json(["done": done])
        _ = try await perform(request(path: "items/\(itemID)", method: "PATCH", body: body))
    }

    /// Nil = unchanged; `amount` "" = removed; `persist`: remember or forget the item's photo.
    func editItem(itemID: Int, text: String?, amount: String?, persist: Bool?) async throws {
        var object: [String: Any] = [:]
        if let text { object["text"] = text }
        if let amount { object["amount"] = amount }
        if let persist { object["persist"] = persist }
        let body = try json(object)
        _ = try await perform(request(path: "items/\(itemID)", method: "PATCH", body: body))
    }

    func deleteItem(itemID: Int) async throws {
        _ = try await perform(request(path: "items/\(itemID)", method: "DELETE"))
    }

    /// Shared order: the item goes right after `after` (nil = first).
    func moveItem(itemID: Int, after: Int?) async throws {
        let object: [String: Any] = ["after": after.map { $0 as Any } ?? NSNull()]
        _ = try await perform(request(path: "items/\(itemID)/move", method: "POST", body: try json(object)))
    }

    func clearDoneItems() async throws {
        _ = try await perform(
            request(path: "items", method: "DELETE", query: [URLQueryItem(name: "done", value: "true")])
        )
    }

    /// Moves an item, with its edit, to another list on this server. `item`: as the user saw it
    /// (the server refuses when it changed since). Nil = unchanged; `amount` "" = removed.
    /// `persist`: remember its photo on the target list.
    func transfer(_ item: ShoppingItem, to targetCode: String, text: String?, amount: String?, persist: Bool?, operation: UUID) async throws {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        let body = try encoder.encode(
            TransferRequest(operationId: operation, expected: item, text: text, persist: persist, amount: amount)
        )
        try await transferRequest("items/\(item.id)/transfer", targetCode: targetCode, body: body)
    }

    func undoTransfer(itemID: Int, targetCode: String, operation: UUID) async throws {
        let body = try json(["operation_id": operation.uuidString])
        try await transferRequest("items/\(itemID)/transfer/undo", targetCode: targetCode, body: body)
    }

    private func transferRequest(_ path: String, targetCode: String, body: Data) async throws {
        let request = try request(path: path, method: "POST", body: body, headers: ["X-GoodsList-Target-List": targetCode])
        do {
            do {
                _ = try await perform(request)
            } catch let error as URLError where error.code != .cancelled {
                // The answer was lost: the same operation never moves twice.
                _ = try await perform(request)
            }
        } catch AppError.server("item not found") {
            throw AppError.server("transfer_changed")
        } catch AppError.server("Not Found") {
            // An older server without this function.
            throw AppError.server("transfer_unavailable")
        }
    }

    // MARK: - Photos

    /// Caption and author go in headers (percent-encoded), not the address: proxies log addresses.
    func uploadPhoto(_ jpeg: Data, text: String, author: String, persist: Bool, amount: String? = nil) async throws -> PhotoCreated {
        let query = [URLQueryItem(name: "persist", value: persist ? "true" : "false")]
        var headers: [String: String] = [:]
        if !text.isEmpty { headers["X-GoodsList-Text"] = Self.headerValue(text) }
        if !author.isEmpty { headers["X-GoodsList-Author"] = Self.headerValue(author) }
        if let amount { headers["X-GoodsList-Amount"] = Self.headerValue(amount) }
        var req = try request(path: "photos", method: "POST", query: query, timeout: 90, headers: headers)
        req.setValue("image/jpeg", forHTTPHeaderField: "Content-Type")
        return try decode(try await perform(req, upload: jpeg), as: PhotoCreated.self)
    }

    func putThumb(photoID: Int, jpeg: Data) async throws {
        var req = try request(path: "photos/\(photoID)/thumb", method: "PUT", timeout: 60)
        req.setValue("image/jpeg", forHTTPHeaderField: "Content-Type")
        _ = try await perform(req, upload: jpeg)
    }

    /// ASCII letters, digits and `-._~` stay; everything else is percent-encoded (the server decodes it).
    private static let headerSafe = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")

    private static func headerValue(_ text: String) -> String {
        text.addingPercentEncoding(withAllowedCharacters: headerSafe) ?? ""
    }

    /// Every item with the photo takes the new name.
    func renamePhoto(photoID: Int, label: String) async throws {
        _ = try await perform(request(path: "photos/\(photoID)", method: "PATCH", body: try json(["label": label])))
    }

    func forgetPhoto(photoID: Int) async throws {
        _ = try await perform(request(path: "photos/\(photoID)", method: "DELETE"))
    }

    func imageData(name: String, thumb: Bool) async throws -> Data {
        let query = [URLQueryItem(name: "size", value: thumb ? "thumb" : "full")]
        return try await perform(request(path: "images/\(name)", query: query))
    }
}

enum AppError: LocalizedError {
    case server(String)
    case invalidURL
    case message(String)
    case offline
    /// Another service answers at this address: nothing was sent there.
    case notGoodsList
    /// A saved address outside the local network without https: nothing was sent there.
    case httpsRequired
    /// The certificate, when the user may decide to trust it.
    case untrustedCertificate(ServerCert?)
    /// 429: too many requests; try again in `seconds`.
    case rateLimited(seconds: Int)

    static var offlineMessage: String { loc("Keine Verbindung zum Server. Diese Aktion geht nur online.") }

    var errorDescription: String? {
        switch self {
        case .offline:
            return Self.offlineMessage
        case .notGoodsList:
            return loc("Dies ist kein GoodsList Server.")
        case .httpsRequired:
            return loc("Unverschlüsseltes http geht nur im eigenen Netz, diese Serveradresse braucht https. Tritt der Liste mit ihrem Code über https oder die IP-Adresse des Servers neu bei.")
        case .untrustedCertificate:
            return loc("Das Zertifikat des Servers ist nicht vertrauenswürdig.")
        case .invalidURL:
            return loc("Bitte eine gültige Serveradresse eingeben.")
        case .message(let text):
            return text
        case .server(let detail):
            return Self.friendly(detail)
        case .rateLimited:
            return Self.friendly("rate_limited")
        }
    }

    static func friendly(_ detail: String) -> String {
        switch detail {
        case "list_not_found":
            return loc("Liste nicht gefunden. Bitte den Code prüfen. Listen werden nach langer Inaktivität gelöscht.")
        case "bundle_not_found":
            return loc("Dieser Einladungslink ist abgelaufen oder ungültig.")
        case "rate_limited":
            return loc("Zu viele Anfragen. Bitte kurz warten und noch einmal versuchen.")
        case "bundle_size":
            return loc("Ein Bündel braucht mindestens 2 und höchstens 20 Listen.")
        case "transfer_duplicate":
            return loc("Der Eintrag ist auf der Zielliste bereits vorhanden. Es wurde nichts verschoben.")
        case "transfer_changed":
            return loc("Der Eintrag wurde inzwischen geändert. Aktualisiere die Liste und versuche es erneut.")
        case "transfer_expired":
            return loc("Rückgängig ist nicht mehr verfügbar.")
        case "transfer_not_found":
            return loc("Dieser Verschiebevorgang ist nicht mehr verfügbar.")
        case "transfer_target_not_found":
            return loc("Die Zielliste existiert nicht mehr. Es wurde nichts verschoben.")
        case "transfer_unavailable":
            return loc("Aktualisiere den Server, um Einträge zu verschieben.")
        case "photo_limit":
            return loc("Das Limit für gemerkte Fotos ist erreicht.")
        default:
            return detail
        }
    }
}

/// How a failed request is handled by the offline buffer.
enum SyncFailure: Equatable {
    /// No connection (or the server is unreachable): keep the changes, retry later.
    case offline
    /// Another service answers at the saved address, or it needs https now: keep the changes and the list, retry later.
    case wrongServer
    /// The server's certificate is not trusted: keep the changes and the list, retry later.
    case untrusted
    /// "Too many requests": keep the changes, send again in `seconds`.
    case rateLimited(seconds: Int)
    case cancelled
    /// 404 list_not_found.
    case listGone
    /// The server rejected the request: retrying will not help.
    case other

    static func of(_ error: Error) -> SyncFailure {
        if error is CancellationError { return .cancelled }
        if let urlError = error as? URLError {
            return urlError.code == .cancelled ? .cancelled : .offline
        }
        if case AppError.notGoodsList = error { return .wrongServer }
        if case AppError.httpsRequired = error { return .wrongServer }
        if case AppError.untrustedCertificate = error { return .untrusted }
        if case AppError.rateLimited(let seconds) = error { return .rateLimited(seconds: seconds) }
        if case AppError.server(let detail) = error, detail == "list_not_found" { return .listGone }
        // Proxy or server trouble (5xx, timeout): keep the changes and retry later.
        if case AppError.server(let detail) = error, detail.hasPrefix("HTTP 5") || detail == "HTTP 408" { return .offline }
        // An answer that is not ours (e.g. a proxy's HTML page): not a refusal of the change.
        if error is DecodingError { return .offline }
        return .other
    }
}

/// Text for an alert: connection problems get one friendly sentence.
func friendlyMessage(_ error: Error) -> String {
    if SyncFailure.of(error) == .offline { return AppError.offlineMessage }
    return error.localizedDescription
}
