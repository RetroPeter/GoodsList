import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
@testable import GoodsListLogic

/// Answers every request from `answer` and records what was sent.
private final class StubServer: URLProtocol {
    enum Answer {
        case http(Int, String)
        case redirect(String)
        case down
    }

    nonisolated(unsafe) static var answer: (URLRequest) -> Answer = { _ in .down }
    nonisolated(unsafe) static var requests: [URLRequest] = []

    static func session() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubServer.self]
        return APIClient.makeSession(configuration)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        Self.requests.append(request)
        switch Self.answer(request) {
        case .down:
            client?.urlProtocol(self, didFailWithError: URLError(.cannotConnectToHost))
        case .redirect(let target):
            let response = HTTPURLResponse(url: request.url!, statusCode: 302, httpVersion: "HTTP/1.1", headerFields: ["Location": target])!
            var next = request
            next.url = URL(string: target)!
            client?.urlProtocol(self, wasRedirectedTo: next, redirectResponse: response)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocolDidFinishLoading(self)
        case .http(let status, let body):
            let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: nil)!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(body.utf8))
            client?.urlProtocolDidFinishLoading(self)
        }
    }
}

/// Nothing but GET /info may reach a server that is not GoodsList.
final class ServerIdentityTests: XCTestCase {
    private let code = "0123456789abcdefgh01234567"
    private let oldServer = #"{"version":"1.5.5","api_url":null,"share_url":null,"privacy":null,"words_hash":"abc"}"#
    private let list = #"{"name":"Food","items":[],"photos":[],"revision":1}"#

    /// Each answers every path the same way, even with our own "list_not_found".
    private let strangers: [(name: String, status: Int, body: String)] = [
        ("own server, other project", 200, #"{"name":"Cartarium","version":"1.0.10"}"#),
        ("other name despite our fields", 200, #"{"name":"Cartarium","version":"1","words_hash":"x"}"#),
        ("other JSON", 200, #"{"version":"1.0.10"}"#),
        ("empty object", 200, "{}"),
        ("JSON list", 200, "[]"),
        ("wrong types", 200, #"{"version":{"major":1},"words_hash":[]}"#),
        ("HTML page", 200, "<html>Router</html>"),
        ("404 page", 404, "<html>Not Found</html>"),
        ("404 list_not_found", 404, #"{"detail":"list_not_found"}"#),
        ("login wall", 401, ""),
    ]

    override func setUp() { StubServer.requests = [] }

    /// A new address each time: identified servers are remembered.
    private func client() -> APIClient {
        APIClient(baseURL: URL(string: "https://\(UUID().uuidString.lowercased()).example/")!, listCode: code, session: StubServer.session())
    }

    private func failure(_ action: () async throws -> Void) async -> SyncFailure? {
        do { try await action(); return nil } catch { return SyncFailure.of(error) }
    }

    private func assertNothingSecret(_ name: String) {
        XCTAssertFalse(StubServer.requests.isEmpty, name)
        for request in StubServer.requests {
            XCTAssertEqual(request.url?.path, "/info", name)
            XCTAssertNil(request.value(forHTTPHeaderField: "X-GoodsList-List"), name)
        }
    }

    func testServersWithAndWithoutANameAreAccepted() async throws {
        for info in [oldServer, #"{"name":"GoodsList","version":"9"}"#] {
            StubServer.requests = []
            StubServer.answer = { [list] in .http(200, $0.url?.path == "/info" ? info : list) }
            let client = client()
            _ = try await client.fetchList()
            _ = try await client.fetchList()
            XCTAssertEqual(StubServer.requests.map { $0.url?.path }, ["/info", "/list", "/list"])
            XCTAssertEqual(StubServer.requests[1].value(forHTTPHeaderField: "X-GoodsList-List"), code)
        }
    }

    func testASavedAddressThatNeedsHttpsStaysAndGetsNothing() async throws {
        for address in ["http://0815nas:8000/", "http://example.org/", "http://192.168.1/"] {
            XCTAssertTrue(Links.serverCandidates(address).isEmpty, address)
            let url = try XCTUnwrap(Links.savedServer(address))
            XCTAssertEqual(url.absoluteString, address)
            let client = APIClient(baseURL: url, listCode: code, session: StubServer.session())
            let reason = await failure { _ = try await client.fetchList() }
            XCTAssertEqual(reason, .wrongServer, address)
        }
        XCTAssertTrue(StubServer.requests.isEmpty)
        XCTAssertEqual(Links.savedServer("nas:8000")?.absoluteString, "https://nas:8000/")
    }

    func testAStrangerGetsNothingAndIsNoLostList() async {
        for stranger in strangers {
            StubServer.requests = []
            StubServer.answer = { _ in .http(stranger.status, stranger.body) }
            let client = client()
            let calls: [() async throws -> Void] = [
                { _ = try await client.info() },
                { _ = try await client.fetchList() },
                { _ = try await client.createList(name: "Food") },
                { _ = try await client.fetchBundle(token: "token") },
                { _ = try await client.addItems("Milk", author: "Pat") },
                { _ = try await client.uploadPhoto(Data([1]), text: "Milk", author: "Pat", persist: false) },
                { try await client.deleteList() },
            ]
            for call in calls {
                let result = await failure(call)
                XCTAssertEqual(result, .wrongServer, stranger.name)
            }
            assertNothingSecret(stranger.name)
        }
        XCTAssertEqual(AppError.notGoodsList.errorDescription, loc("Dies ist kein GoodsList Server."))
    }

    func testAnEmptyPortAndABusyServerStayOffline() async {
        let client = client()
        for answer in [StubServer.Answer.down, .http(502, "<html>later</html>"), .http(503, "")] {
            StubServer.answer = { _ in answer }
            let result = await failure { _ = try await client.fetchList() }
            XCTAssertEqual(result, .offline)
        }
        assertNothingSecret("no answer")
    }

    func testAfterAnInterruptionTheServerIdentifiesItselfAgain() async throws {
        let client = client()
        StubServer.answer = { [oldServer, list] in .http(200, $0.url?.path == "/info" ? oldServer : list) }
        _ = try await client.fetchList()
        StubServer.answer = { _ in .down }
        let lost = await failure { _ = try await client.fetchList() }
        XCTAssertEqual(lost, .offline)
        StubServer.requests = []
        StubServer.answer = { _ in .http(404, #"{"detail":"list_not_found"}"#) }
        let replaced = await failure { _ = try await client.fetchList() }
        XCTAssertEqual(replaced, .wrongServer)
        assertNothingSecret("replaced server")
    }

    func testAnotherNetworkMakesTheServerIdentifyItselfAgain() async throws {
        let client = client()
        StubServer.answer = { [oldServer, list] in .http(200, $0.url?.path == "/info" ? oldServer : list) }
        _ = try await client.fetchList()
        APIClient.networkMayHaveChanged()
        StubServer.requests = []
        StubServer.answer = { _ in .http(200, "{}") }
        let replaced = await failure { _ = try await client.fetchList() }
        XCTAssertEqual(replaced, .wrongServer)
        assertNothingSecret("other network")
    }

    func testRedirectsStayOnTheServer() async {
        func same(_ from: String, _ to: String) -> Bool { Links.isSameServer(URL(string: from)!, URL(string: to)!) }
        XCTAssertTrue(same("https://a.example/list", "https://A.example:443/other"))
        XCTAssertTrue(same("http://nas.local:8080/list", "https://nas.local/list"))
        XCTAssertFalse(same("https://a.example/list", "https://b.example/list"))
        XCTAssertFalse(same("http://nas.local:4040/list", "http://nas.local:6060/list"))
        XCTAssertFalse(same("https://nas.local/list", "http://nas.local/list"))
        // A redirect that is not followed is no answer of ours, and the list is not gone.
        #if canImport(FoundationNetworking)
        // The Foundation for Linux cannot redirect in a URLProtocol.
        let redirect = StubServer.Answer.http(302, "")
        #else
        let redirect = StubServer.Answer.redirect("https://other.example/list")
        #endif
        StubServer.answer = { [oldServer] in $0.url?.path == "/info" ? .http(200, oldServer) : redirect }
        let result = await failure { _ = try await client().fetchList() }
        XCTAssertEqual(result, .wrongServer)
        XCTAssertFalse(StubServer.requests.contains { $0.url?.host == "other.example" })
    }
}

final class TransferTests: XCTestCase {
    private let source = "0123456789abcdefgh01234567"
    private let target = "123456789abcdefgh012345678"
    private let item = ShoppingItem(id: 7, text: "Milk", emoji: "🥛", createdAt: 5, author: "Pat", done: true, photo: nil, amount: "1 l")

    private func client(_ answer: @escaping (URLRequest) -> StubServer.Answer) -> APIClient {
        StubServer.requests = []
        StubServer.answer = { $0.url?.path == "/info" ? .http(200, #"{"name":"GoodsList"}"#) : answer($0) }
        return APIClient(
            baseURL: URL(string: "https://\(UUID().uuidString.lowercased()).example/")!, listCode: source, session: StubServer.session()
        )
    }

    func testBothCodesTravelInHeadersAndALostAnswerRepeatsTheSameRequest() async throws {
        var lost = false
        let client = client { _ in
            defer { lost = true }
            return lost ? .http(200, "{}") : .down
        }
        try await client.transfer(item, to: target, text: "Milk", amount: "", persist: nil, operation: UUID())
        let sent = StubServer.requests.filter { $0.url?.path == "/items/7/transfer" }
        XCTAssertEqual(sent.count, 2)
        for request in sent {
            XCTAssertEqual(request.value(forHTTPHeaderField: "X-GoodsList-List"), source)
            XCTAssertEqual(request.value(forHTTPHeaderField: "X-GoodsList-Target-List"), target)
        }
    }

    func testFailuresSayWhatHappened() async {
        for (status, detail, expected) in [
            (409, "transfer_duplicate", "transfer_duplicate"), (404, "transfer_target_not_found", "transfer_target_not_found"),
            (404, "item not found", "transfer_changed"), (404, "Not Found", "transfer_unavailable"),
        ] {
            let client = client { _ in .http(status, #"{"detail":"\#(detail)"}"#) }
            do {
                try await client.transfer(item, to: target, text: "Milk", amount: nil, persist: nil, operation: UUID())
                XCTFail(detail)
            } catch {
                XCTAssertEqual((error as? AppError)?.errorDescription, AppError.friendly(expected))
                XCTAssertNotEqual(AppError.friendly(expected), expected)
            }
        }
    }
}
