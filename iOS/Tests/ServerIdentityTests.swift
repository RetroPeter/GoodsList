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
        case down
    }

    nonisolated(unsafe) static var answer: (URLRequest) -> Answer = { _ in .down }
    nonisolated(unsafe) static var requests: [URLRequest] = []

    static func session() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubServer.self]
        return URLSession(configuration: configuration)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        Self.requests.append(request)
        switch Self.answer(request) {
        case .down:
            client?.urlProtocol(self, didFailWithError: URLError(.cannotConnectToHost))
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
}
