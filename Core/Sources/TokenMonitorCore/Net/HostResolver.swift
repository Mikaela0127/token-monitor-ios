import Foundation

/// One address a host name resolved to: 4 or 16 raw bytes, plus the IPv6 scope (interface
/// index) for a link-local address, 0 otherwise.
public struct ResolvedAddress: Sendable, Hashable {
    public var bytes: [UInt8]
    public var scopeID: UInt32

    public init(bytes: [UInt8], scopeID: UInt32 = 0) {
        self.bytes = bytes
        self.scopeID = scopeID
    }

    /// The address as a URL host: a dotted quad, or a bracketed IPv6 literal with the zone
    /// (interface name, RFC 6874 "%25") when it has a scope. nil when it is neither 4 nor
    /// 16 bytes or its scope's interface no longer exists.
    var urlHost: String? {
        switch bytes.count {
        case 4:
            return bytes.map(String.init).joined(separator: ".")
        case 16:
            var address = in6_addr()
            withUnsafeMutableBytes(of: &address) { $0.copyBytes(from: bytes) }
            var text = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
            guard inet_ntop(AF_INET6, &address, &text, socklen_t(text.count)) != nil else { return nil }
            var literal = cString(text)
            if scopeID != 0 {
                var name = [CChar](repeating: 0, count: Int(IF_NAMESIZE))
                guard if_indextoname(scopeID, &name) != nil else { return nil }
                let zone = cString(name)
                // RFC 6874 ZoneID: unreserved characters only (e.g. "en0", "pdp_ip0").
                guard !zone.isEmpty, zone.utf8.allSatisfy({
                    IPLiteral.isAlpha($0) || IPLiteral.isDigit($0) || "-._~".utf8.contains($0)
                }) else {
                    return nil
                }
                literal += "%25" + zone
            }
            return "[\(literal)]"
        default:
            return nil
        }
    }

    /// Text of a NUL-terminated C buffer.
    private func cString(_ buffer: [CChar]) -> String {
        String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }
}

/// Resolves a host name to addresses. Injectable so tests can return fixed answers.
public protocol HostResolver: Sendable {
    /// All addresses for `host` (a name or an IP literal without brackets), in the
    /// resolver's order. Throws (for example `URLError(.cannotFindHost)`) on failure.
    func resolve(_ host: String) async throws -> [ResolvedAddress]
}

/// The system resolver (`getaddrinfo`), run off the caller's thread.
public struct SystemResolver: HostResolver {
    public init() {}

    public func resolve(_ host: String) async throws -> [ResolvedAddress] {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(with: Result {
                    // An IP literal is taken as is: AI_ADDRCONFIG could otherwise refuse a
                    // loopback literal when no non-loopback interface of its family is up.
                    if let literal = Self.lookup(host, flags: AI_NUMERICHOST) { return literal }
                    // No AI_V4MAPPED: an IPv4 answer must stay 4 bytes (mapped addresses
                    // are not local).
                    guard let addresses = Self.lookup(host, flags: AI_ADDRCONFIG) else {
                        throw URLError(.cannotFindHost)
                    }
                    return addresses
                })
            }
        }
    }

    /// `getaddrinfo` with `flags`; nil when it fails or `host` contains a NUL.
    private static func lookup(_ host: String, flags: Int32) -> [ResolvedAddress]? {
        guard !host.utf8.contains(0) else { return nil }
        var hints = addrinfo()
        hints.ai_family = AF_UNSPEC
        hints.ai_socktype = SOCK_STREAM
        hints.ai_flags = flags
        var result: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(host, nil, &hints, &result) == 0, let first = result else {
            return nil
        }
        defer { freeaddrinfo(first) }
        var addresses: [ResolvedAddress] = []
        var cursor: UnsafeMutablePointer<addrinfo>? = first
        while let info = cursor {
            if let sockaddr = info.pointee.ai_addr {
                switch Int32(sockaddr.pointee.sa_family) {
                case AF_INET where Int(info.pointee.ai_addrlen) >= MemoryLayout<sockaddr_in>.size:
                    let v4 = UnsafeRawPointer(sockaddr).loadUnaligned(as: sockaddr_in.self)
                    let bytes = withUnsafeBytes(of: v4.sin_addr) { Array($0) }
                    addresses.append(ResolvedAddress(bytes: bytes))
                case AF_INET6 where Int(info.pointee.ai_addrlen) >= MemoryLayout<sockaddr_in6>.size:
                    let v6 = UnsafeRawPointer(sockaddr).loadUnaligned(as: sockaddr_in6.self)
                    let bytes = withUnsafeBytes(of: v6.sin6_addr) { Array($0) }
                    addresses.append(ResolvedAddress(bytes: bytes, scopeID: v6.sin6_scope_id))
                default:
                    break
                }
            }
            cursor = info.pointee.ai_next
        }
        var seen = Set<ResolvedAddress>()
        return addresses.filter { seen.insert($0).inserted }
    }
}

enum LocalRoute {
    /// Local-network addresses first, otherwise in the resolver's order (stable), as
    /// Android's `LocalFirstDns`.
    static func orderLocalFirst(_ addresses: [ResolvedAddress]) -> [ResolvedAddress] {
        addresses.filter { CredentialPolicy.isLocalAddress($0.bytes) }
            + addresses.filter { !CredentialPolicy.isLocalAddress($0.bytes) }
    }

    /// The URL to send a plain-http request that carries the credential to: the same URL
    /// with the host replaced by the first local-network address (as an IP literal; port,
    /// path and query kept). nil when no address is local.
    static func directURL(_ checked: CheckedURL, addresses: [ResolvedAddress]) -> URL? {
        for address in orderLocalFirst(addresses) where CredentialPolicy.isLocalAddress(address.bytes) {
            guard let literal = address.urlHost else { continue }
            var components = checked.components
            components.percentEncodedHost = literal
            if let url = components.url { return url }
        }
        return nil
    }
}
