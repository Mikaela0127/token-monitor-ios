import Foundation

/// Errors from `HubClient`. Descriptions carry at most a redacted URL
/// (`scheme://host[:port]/...`): never a path, query, user info or credential.
public enum HubClientError: Error, Sendable, Hashable, CustomStringConvertible, LocalizedError {
    /// The URL could not be parsed as an absolute http(s) URL with a host.
    case invalidURL
    /// The credential was not sent: `CredentialPolicy` does not allow it for this request,
    /// the URL carries user info, or a plain-http host did not resolve to a local-network
    /// address. Raised before anything is sent. Port of Android's `CredentialRefusedException`.
    case credentialRefused(redactedURL: String)
    /// The request failed on the network (or the response was not HTTP). Only the
    /// `URLError` code is kept, so no URL, header or request detail can leak.
    case transport(code: URLError.Code, redactedURL: String)
    /// The credential has bytes outside printable ASCII (0x21-0x7E), so it cannot go into
    /// an Authorization header. Raised before anything is sent.
    case invalidCredential

    public var description: String {
        switch self {
        case .invalidURL:
            return "invalid url"
        case .credentialRefused(let url):
            return "credential not sent to \(url)"
        case .transport(let code, let url):
            return "request to \(url) failed (URLError \(code.rawValue))"
        case .invalidCredential:
            return "credential has characters that cannot be sent"
        }
    }

    public var errorDescription: String? { description }
}

/// One parse of a request URL, checked once. The request is built from `components`, so
/// the credential check and the request read the URL the same way (Android's `checkedUrl`).
struct CheckedURL: Sendable {
    /// The parse the request is built from.
    let components: URLComponents
    let url: URL
    /// Lowercased: "http" or "https".
    let scheme: String
    /// Host as written in the URL (percent-encoded form), without IPv6 brackets.
    let host: String
    /// `scheme://host[:port]/...`, safe to show in errors and logs.
    let redacted: String

    var isHTTPS: Bool { scheme == "https" }
}

enum RequestGate {
    /// Parses `url` once and, when a credential is to be attached, checks that same parse
    /// against `CredentialPolicy.mayCarryCredential`. User info is refused outright.
    static func check(method: String, url: String, credential: Bool) throws -> CheckedURL {
        guard let components = URLComponents(string: url),
              let rawScheme = components.scheme,
              let encodedHost = components.percentEncodedHost
        else { throw HubClientError.invalidURL }
        let scheme = String(decoding: IPLiteral.asciiLowercased(rawScheme.utf8), as: UTF8.self)
        guard scheme == "http" || scheme == "https" else { throw HubClientError.invalidURL }
        guard let host = checkedHost(encodedHost), let requestURL = components.url else { throw HubClientError.invalidURL }
        let redacted = redact(scheme: scheme, host: host, port: components.port)
        let checked = CheckedURL(components: components, url: requestURL, scheme: scheme, host: host, redacted: redacted)
        guard credential else { return checked }

        let refused = HubClientError.credentialRefused(redactedURL: redacted)
        if components.percentEncodedUser != nil || components.percentEncodedPassword != nil { throw refused }
        guard let segments = decodedPathSegments(components.percentEncodedPath) else { throw refused }
        guard CredentialPolicy.mayCarryCredential(method: method, scheme: scheme, host: host, pathSegments: segments)
        else { throw refused }
        return checked
    }

    /// The host as checked and shown, from the percent-encoded host of the same parse:
    /// - brackets only around an IPv6 literal (at least one ':' inside); the RFC 3986
    ///   IPvFuture form `[v1.name]` is refused, since URLComponents reads it as the bare
    ///   name and the checked host would then differ from the URL text;
    /// - no brackets anywhere else;
    /// - '%' only as the "%25" that introduces an IPv6 zone id inside brackets; a
    ///   percent-encoded name such as `%D0%B0pple.com` is refused.
    /// Returns the host without brackets, or nil.
    static func checkedHost(_ encodedHost: String) -> String? {
        var host = Substring(encodedHost)
        let bracketed = host.hasPrefix("[")
        if bracketed {
            guard host.hasSuffix("]"), host.count >= 2 else { return nil }
            host = host.dropFirst().dropLast()
            guard host.contains(":") else { return nil }
        }
        guard !host.isEmpty, !host.contains("["), !host.contains("]") else { return nil }
        if let percent = host.firstIndex(of: "%") {
            guard bracketed, host[percent...].hasPrefix("%25"), host[host.index(after: percent)...].firstIndex(of: "%") == nil
            else { return nil }
        }
        return String(host)
    }

    /// Decoded path segments, split on '/' in the percent-encoded path first (so "%2F" stays
    /// inside its segment, as OkHttp's `pathSegments`). nil for a non-ASCII path, a
    /// relative path or a malformed escape.
    static func decodedPathSegments(_ percentEncodedPath: String) -> [String]? {
        let bytes = Array(percentEncodedPath.utf8)
        guard bytes.allSatisfy({ $0 < 0x80 }) else { return nil }
        if bytes.isEmpty { return [] }
        guard bytes.first == UInt8(ascii: "/") else { return nil }
        var segments: [String] = []
        for raw in bytes.split(separator: UInt8(ascii: "/"), omittingEmptySubsequences: false).dropFirst() {
            guard let decoded = String(decoding: raw, as: UTF8.self).removingPercentEncoding else { return nil }
            segments.append(decoded)
        }
        return segments
    }

    /// Like OkHttp's `HttpUrl.redact()`: origin only, path replaced by "/...".
    static func redact(scheme: String, host: String, port: Int?) -> String {
        let shownHost = host.contains(":") ? "[\(host)]" : host
        return "\(scheme)://\(shownHost)\(port.map { ":\($0)" } ?? "")/..."
    }
}
