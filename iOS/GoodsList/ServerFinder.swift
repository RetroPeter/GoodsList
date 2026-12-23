import Foundation

/// Finds the API address behind what the user typed or a link names.
enum ServerFinder {
    /// A candidate that stays silent this long counts as failed, so a dropped https port does not hold up http for long.
    private static let probeTimeout: TimeInterval = 4

    /// The first of `candidates` (see `Links.serverCandidates`) that is a GoodsList server,
    /// `https://` before `http://`. Throws the first failure, but rather "not a GoodsList
    /// server" than "no answer"; a certificate failure at once: it is never a reason to fall
    /// back to http.
    static func probe(_ candidates: [URL]) async throws -> URL {
        var failure: Error = AppError.invalidURL
        for (index, candidate) in candidates.enumerated() {
            do {
                _ = try await APIClient(baseURL: candidate).info(timeout: probeTimeout)
                return candidate
            } catch {
                let kind = SyncFailure.of(error)
                if kind == .untrusted { throw error }
                if index == 0 || kind == .wrongServer { failure = error }
            }
        }
        throw failure
    }

    /// A web link may use a different address than the API: /info tells which.
    static func api(behind base: URL) async throws -> URL {
        let info = try await APIClient(baseURL: base).info()
        return info.apiUrl.flatMap { URL(string: $0) }.flatMap { Links.cleanBase($0) } ?? base
    }
}
