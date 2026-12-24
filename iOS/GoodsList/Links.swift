import Foundation

/// What a pasted code or link points to.
struct JoinTarget {
    enum Kind {
        case list(String)
        case bundle(String)
    }

    let kind: Kind
    /// Server named by the link (nil for a bare code).
    let server: URL?
    /// true: `server` is the API address (goodslist:// link);
    /// false: it is the address of a web link and may need resolving via /info.
    let isAPI: Bool
}

/// Code, bundle and link handling, same rules as the web client.
enum Links {
    private static let alphabet = Set("0123456789abcdefghjkmnpqrstvwxyz")

    static func normalizeCode(_ raw: String) -> String? {
        var s = raw.lowercased().filter { !$0.isWhitespace && $0 != "-" }
        s = s.replacingOccurrences(of: "o", with: "0")
        s = s.replacingOccurrences(of: "i", with: "1")
        s = s.replacingOccurrences(of: "l", with: "1")
        guard s.count == 26, s.allSatisfy({ alphabet.contains($0) }) else { return nil }
        return s
    }

    static func normalizeBundle(_ raw: String) -> String? {
        let s = raw.lowercased().filter { !$0.isWhitespace && $0 != "-" }
        guard s.hasPrefix("b") else { return nil }
        return normalizeCode(String(s.dropFirst()))
    }

    static func formatCode(_ code: String) -> String {
        var groups: [String] = []
        var current = ""
        for character in code {
            current.append(character)
            if current.count == 4 {
                groups.append(current)
                current = ""
            }
        }
        if !current.isEmpty { groups.append(current) }
        return groups.joined(separator: "-")
    }

    /// API addresses to try for a typed server: an http(s) URL as it is; without a
    /// scheme `https://` first, then `http://` (kept only for the local network,
    /// see `cleanBase`). Empty when nothing usable is left.
    static func serverCandidates(_ raw: String) -> [URL] {
        let text = raw.trimmed
        guard !text.isEmpty else { return [] }
        let typed = text.contains("://") ? [text] : ["https://" + text, "http://" + text]
        return typed.compactMap { URL(string: $0).flatMap(cleanBase) }
    }

    /// Whether a redirect stays on the server: same address, or the step from http to https.
    static func isSameServer(_ from: URL, _ to: URL) -> Bool {
        func port(_ url: URL) -> Int { url.port ?? (url.scheme?.lowercased() == "http" ? 80 : 443) }
        guard let old = from.scheme?.lowercased(), let new = to.scheme?.lowercased(),
              let host = from.host?.lowercased(), host == to.host?.lowercased() else { return false }
        return old == new ? port(from) == port(to) : old == "http" && new == "https"
    }

    /// `normalized`, but plain http only for the local network; every other server needs https.
    static func cleanBase(_ url: URL) -> URL? {
        guard let base = normalized(url), base.scheme == "https" || isLocalHost(base.host ?? "") else { return nil }
        return base
    }

    /// A saved address stays, even one `cleanBase` accepts no longer: without it the list would
    /// be cut off from its copy. `APIClient` sends nothing there and says why.
    static func savedServer(_ address: String) -> URL? {
        serverCandidates(address).first ?? URL(string: address.trimmed).flatMap(normalized)
    }

    /// http(s) address without query/fragment and with exactly one trailing slash.
    private static func normalized(_ url: URL) -> URL? {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = components.host, !host.isEmpty,
              components.user == nil, components.password == nil else {
            return nil
        }
        components.scheme = scheme
        components.host = host.lowercased()
        components.query = nil
        components.fragment = nil
        var path = components.path
        while path.hasSuffix("/") { path.removeLast() }
        components.path = path + "/"
        return components.url
    }

    /// Hosts for which plain http is acceptable: loopback, private and
    /// link-local ranges, CGNAT (Tailscale), `.local`/`.lan`/`.home.arpa`/
    /// `.internal` names and single-label names. Literal addresses are
    /// parsed, never resolved. The rule and its cases are shared by all apps
    /// (`testdata/server-addresses.json`).
    static func isLocalHost(_ rawHost: String) -> Bool {
        var host = rawHost.trimmed.trimmingCharacters(in: CharacterSet(charactersIn: "[]")).lowercased()
        while host.hasSuffix(".") { host.removeLast() }
        if host.isEmpty { return false }
        if host.contains(":") {
            if host == "::1" { return true }
            let first = host.split(separator: ":", omittingEmptySubsequences: false).first.map(String.init) ?? ""
            guard let value = Int(first.isEmpty ? "0" : first, radix: 16) else { return false }
            return (value & 0xfe00) == 0xfc00 || (value & 0xffc0) == 0xfe80
        }
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        if let first = parts.last?.first, first.isASCII, first.isNumber {
            // An IPv4 address is four decimal parts without leading zeros. Anything else that
            // ends in a number (134744072, 0x08080808, 192.168.1) is an address in disguise.
            let n = parts.compactMap { part -> Int? in
                let decimal = !part.isEmpty && part.allSatisfy { $0.isASCII && $0.isNumber }
                return decimal && (part == "0" || !part.hasPrefix("0")) ? Int(part) : nil
            }
            guard parts.count == 4, n.count == 4, n.allSatisfy({ (0...255).contains($0) }) else { return false }
            return n[0] == 10 || n[0] == 127
                || (n[0] == 172 && (16...31).contains(n[1]))
                || (n[0] == 192 && n[1] == 168)
                || (n[0] == 169 && n[1] == 254)
                || (n[0] == 100 && (64...127).contains(n[1]))
        }
        if parts.count == 1 { return host.first.map { $0.isASCII && $0.isLetter } ?? false }
        return [".local", ".lan", ".home.arpa", ".internal"].contains { host.hasSuffix($0) }
    }

    /// Where iOS lets an app accept a certificate of its own: addresses and names of the local
    /// network. Every other server needs a certificate the system trusts.
    static func allowsOwnCertificate(_ host: String) -> Bool {
        isLocalHost(host) && ![".lan", ".home.arpa", ".internal"].contains { host.lowercased().hasSuffix($0) }
    }

    /// Server address for display: without `https://` and the last slash; `http://` stays visible.
    static func label(_ server: String) -> String {
        var text = server.hasPrefix("https://") ? String(server.dropFirst(8)) : server
        while text.hasSuffix("/") { text.removeLast() }
        return text
    }

    static func shareLink(base: URL, code: String) -> String {
        (cleanBase(base) ?? base).absoluteString + "#" + formatCode(code)
    }

    static func bundleShareLink(base: URL, token: String) -> String {
        (cleanBase(base) ?? base).absoluteString + "#b" + token
    }

    static func appLink(api: URL, code: String) -> String {
        appLink(api: api, fragment: formatCode(code))
    }

    static func appBundleLink(api: URL, token: String) -> String {
        appLink(api: api, fragment: "b" + token)
    }

    private static func appLink(api: URL, fragment: String) -> String {
        var address = (cleanBase(api) ?? api).absoluteString
        if address.hasSuffix("/") { address.removeLast() }
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-_.!~*'()")
        let encoded = address.addingPercentEncoding(withAllowedCharacters: allowed) ?? address
        return "goodslist://join?api=" + encoded + "#" + fragment
    }

    /// Accepts a bare code, a share link, a bundle link or a goodslist:// link,
    /// also inside a longer text (a pasted message).
    static func parse(_ input: String) -> JoinTarget? {
        let trimmedInput = input.trimmed
        if let code = normalizeCode(trimmedInput) {
            return JoinTarget(kind: .list(code), server: nil, isAPI: false)
        }
        if let token = normalizeBundle(trimmedInput) {
            return JoinTarget(kind: .bundle(token), server: nil, isAPI: false)
        }
        guard let regex = try? NSRegularExpression(
            pattern: "(?:https?|goodslist)://[^\\s<>]+",
            options: [.caseInsensitive]
        ) else { return nil }
        let text = input as NSString
        let matches = regex.matches(in: input, range: NSRange(location: 0, length: text.length))
        let junk = CharacterSet(charactersIn: ".,;:!?)\"'”“»«")
        for match in matches {
            let raw = text.substring(with: match.range).trimmingCharacters(in: junk)
            guard let components = URLComponents(string: raw),
                  let fragment = components.fragment else { continue }
            let kind: JoinTarget.Kind
            if let code = normalizeCode(fragment) {
                kind = .list(code)
            } else if let token = normalizeBundle(fragment) {
                kind = .bundle(token)
            } else {
                continue
            }
            if components.scheme?.lowercased() == "goodslist" {
                let api = components.queryItems?.first(where: { $0.name == "api" })?.value
                let server = api.flatMap { URL(string: $0) }.flatMap { cleanBase($0) }
                return JoinTarget(kind: kind, server: server, isAPI: true)
            }
            guard let url = URL(string: raw), let base = cleanBase(url) else { continue }
            return JoinTarget(kind: kind, server: base, isAPI: false)
        }
        return nil
    }
}
