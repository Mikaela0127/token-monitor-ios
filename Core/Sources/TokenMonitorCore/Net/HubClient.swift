import Foundation

/// HTTP client for the hub. Port of the Android `HubClient` (OkHttp) on URLSession.
///
/// Every request goes through `RequestGate`: the URL is parsed once and, when a credential
/// is attached, that same parse is checked against `CredentialPolicy` before the
/// `Authorization` header is set. Redirects are never followed.
///
/// ## Plain http with a credential: why this differs from Android
///
/// Android checks the address the connection actually reached in a network interceptor
/// (`LocalAddressGuard`), after the socket is open and before the request is written,
/// and refuses anything that is not a direct connection to a local-network address.
/// URLSession has no such hook: the peer address is only visible in task metrics, after
/// the request (and the credential) has been sent. So this client decides the address
/// itself, before sending: it resolves the host with `HostResolver`, orders local
/// addresses first (Android's `LocalFirstDns`), takes the first address
/// `CredentialPolicy.isLocalAddress` accepts (refusing if there is none), and sends the
/// request to that IP literal on a session with proxies disabled. Nothing is resolved
/// twice, so DNS rebinding between check and connect is impossible, and no proxy (system,
/// PAC or otherwise) can carry the request. Unlike OkHttp, which would try the next
/// address after a connect failure, only the first local address is tried. Because the
/// URL names the IP literal, the `Host` header carries the literal, not the name (URLSession
/// does not let a caller set `Host`); the hub does not check it. https requests use normal
/// resolution and the system proxy settings, as on Android.
///
/// ## Timeouts
///
/// URLSession has no separate connect timeout: the request timeout is an idle timeout
/// that also covers connecting. Requests use Android's read timeout for it (20 s, quick
/// 8 s). Our own host resolution (plain http with a credential) is limited to Android's
/// connect timeout (15 s, quick 4 s) and ends at once when the caller is cancelled, even
/// while `getaddrinfo` is still blocked. The stream has no idle timeout (Android: read
/// timeout 0) and instead fails if the response headers do not arrive within Android's
/// connect timeout (15 s). The session's resource timeout (7 days by default) still ends
/// a stream after a week; the caller reconnects as after any other stream end.
public final class HubClient: Sendable {
    /// A response's status and body. The body can hold a credential (the device token in
    /// a `POST /api/pair` response), so `description`, `debugDescription` and the mirror
    /// show only the status and the body length: `print`, `dump`, interpolation and a
    /// failed test expectation never show the body.
    public struct Raw: Sendable, Hashable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
        public let status: Int
        public let body: String

        public init(status: Int, body: String) {
            self.status = status
            self.body = body
        }

        public var description: String { "Raw(status: \(status), body: <\(body.utf8.count) bytes>)" }
        public var debugDescription: String { description }
        public var customMirror: Mirror {
            Mirror(self, children: ["status": status, "body": "<\(body.utf8.count) bytes>"], displayStyle: .struct)
        }
    }

    /// A credential goes into `Authorization: Bearer <credential>` only when every byte is
    /// printable ASCII without space (0x21-0x7E). Anything else (CR/LF, control or
    /// non-ASCII characters such as smart quotes from the iOS keyboard) is refused before
    /// the request is built, instead of letting CFNetwork drop or mangle the header.
    /// An empty credential is refused too (Android's stream would send `Bearer `).
    static func isSendableCredential(_ credential: String) -> Bool {
        !credential.isEmpty && credential.utf8.allSatisfy { (0x21...0x7e).contains($0) }
    }

    struct Timeouts: Sendable {
        var connect: TimeInterval
        var read: TimeInterval
    }

    /// All time limits; injectable so tests can shorten them.
    struct Limits: Sendable {
        var standard: Timeouts
        /// Shorter timeouts for probing LAN candidates before the last known address answers.
        var quick: Timeouts
        /// Deadline for the stream's response headers (and its host resolution).
        var streamConnect: TimeInterval

        /// Android's values.
        static let android = Limits(
            standard: Timeouts(connect: 15, read: 20),
            quick: Timeouts(connect: 4, read: 8),
            streamConnect: 15
        )
    }
    /// Effectively no idle timeout for the event stream.
    static let streamIdleTimeout: TimeInterval = 7 * 24 * 60 * 60
    /// Cap on a non-2xx stream response body read for classification.
    static let maxErrorBodyBytes = 1 << 20

    static let userAgent = "TokenMonitorRemote/0.1"

    /// System proxy settings, normal resolution: https, and http without a credential.
    let session: URLSession
    /// No proxy: plain http that carries the credential, sent to a local IP literal.
    let directSession: URLSession
    private let resolver: any HostResolver
    let limits: Limits
    private let streams = StreamRegistry()

    /// `configuration` is copied for two sessions; tests pass one with a stub
    /// `URLProtocol` in `protocolClasses`.
    public convenience init(configuration: URLSessionConfiguration = .ephemeral, resolver: any HostResolver = SystemResolver()) {
        self.init(configuration: configuration, resolver: resolver, limits: .android)
    }

    init(configuration: URLSessionConfiguration, resolver: any HostResolver, limits: Limits) {
        self.limits = limits
        let delegate = NoRedirectDelegate()
        let base = Self.hardened(configuration)
        session = URLSession(configuration: base, delegate: delegate, delegateQueue: nil)
        let direct = Self.hardened(base)
        direct.connectionProxyDictionary = [:]
        directSession = URLSession(configuration: direct, delegate: delegate, delegateQueue: nil)
        self.resolver = resolver
    }

    deinit {
        session.invalidateAndCancel()
        directSession.invalidateAndCancel()
    }

    private static func hardened(_ configuration: URLSessionConfiguration) -> URLSessionConfiguration {
        let copy = configuration.copy() as! URLSessionConfiguration
        copy.urlCache = nil
        copy.requestCachePolicy = .reloadIgnoringLocalCacheData
        copy.httpCookieStorage = nil
        copy.httpShouldSetCookies = false
        copy.urlCredentialStorage = nil
        copy.waitsForConnectivity = false
        return copy
    }

    public func get(_ url: String, secret: String?) async throws -> Raw {
        try await execute(url: url, method: "GET", body: nil, secret: secret, timeouts: limits.standard)
    }

    /// Same as `get`, but fails fast; used when walking LAN candidates.
    public func getQuick(_ url: String, secret: String?) async throws -> Raw {
        try await execute(url: url, method: "GET", body: nil, secret: secret, timeouts: limits.quick)
    }

    /// POST with a JSON body. A credential is always refused here (`CredentialPolicy`
    /// allows it on GET only), as on Android.
    public func postJson(_ url: String, body: String, secret: String? = nil) async throws -> Raw {
        try await execute(url: url, method: "POST", body: body, secret: secret, timeouts: limits.quick)
    }

    /// POST with a JSON body, no credential, to the local network only: plain http (https
    /// would resolve and proxy normally), no user info, a host that passes
    /// `CredentialPolicy.isLocalHost`, sent to a resolved local address literal without a
    /// proxy, exactly like a request that carries the credential. For
    /// pairing, whose body holds the pairing code and the device id: a pair link or an
    /// mDNS record can name any host, and this keeps those values on the LAN. Refused
    /// targets throw `credentialRefused` before anything is sent.
    public func postJsonLocal(_ url: String, body: String) async throws -> Raw {
        try await execute(url: url, method: "POST", body: body, secret: nil, timeouts: limits.quick, localOnly: true)
    }

    private func execute(
        url: String, method: String, body: String?, secret: String?, timeouts: Timeouts, localOnly: Bool = false
    ) async throws -> Raw {
        let credential = secret.flatMap { $0.isEmpty ? nil : $0 }
        if let credential, !Self.isSendableCredential(credential) { throw HubClientError.invalidCredential }
        let checked = try RequestGate.check(method: method, url: url, credential: credential != nil)
        if localOnly {
            let components = checked.components
            guard !checked.isHTTPS, components.percentEncodedUser == nil, components.percentEncodedPassword == nil,
                  CredentialPolicy.isLocalHost(checked.host)
            else { throw HubClientError.credentialRefused(redactedURL: checked.redacted) }
        }
        let (session, target) = try await route(checked, credential: credential != nil || localOnly, resolveTimeout: timeouts.connect)
        var request = URLRequest(url: target)
        request.httpMethod = method
        request.timeoutInterval = timeouts.read
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        if let credential { request.setValue("Bearer \(credential)", forHTTPHeaderField: "Authorization") }
        if method == "POST" {
            request.httpBody = Data((body ?? "").utf8)
            request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        }
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw HubClientError.transport(code: .badServerResponse, redactedURL: checked.redacted)
            }
            return Raw(status: http.statusCode, body: String(decoding: data, as: UTF8.self))
        } catch {
            throw Self.mapped(error, checked)
        }
    }

    /// The session and URL a checked request goes out on (see the type documentation).
    /// Resolution is abandoned after `resolveTimeout`, or as soon as the caller is
    /// cancelled, even if the resolver itself (a blocking `getaddrinfo`) does not notice.
    private func route(_ checked: CheckedURL, credential: Bool, resolveTimeout: TimeInterval) async throws -> (URLSession, URL) {
        guard credential && !checked.isHTTPS else { return (session, checked.url) }
        let addresses: [ResolvedAddress]
        do {
            // The checked host is percent-encoded; only an IPv6 zone ("%25en0") can carry
            // an escape here, since CredentialPolicy refuses '%' in plain-http host names.
            guard let name = checked.host.removingPercentEncoding, !name.utf8.contains(0) else {
                throw HubClientError.credentialRefused(redactedURL: checked.redacted)
            }
            let resolver = self.resolver
            addresses = try await withDeadline(resolveTimeout) { try await resolver.resolve(name) }
        } catch {
            throw Self.mapped(error, checked)
        }
        guard let direct = LocalRoute.directURL(checked, addresses: addresses) else {
            throw HubClientError.credentialRefused(redactedURL: checked.redacted)
        }
        return (directSession, direct)
    }

    /// Replaces any error with one that carries only a redacted URL.
    private static func mapped(_ error: any Error, _ checked: CheckedURL) -> any Error {
        if let error = error as? HubClientError { return error }
        if error is CancellationError { return error }
        if let error = error as? URLError {
            if error.code == .cancelled && Task.isCancelled { return CancellationError() }
            return HubClientError.transport(code: error.code, redactedURL: checked.redacted)
        }
        return HubClientError.transport(code: .unknown, redactedURL: checked.redacted)
    }

    // MARK: - Event stream

    /// Cancels the stream started last, if it is still running. The stream then finishes
    /// without an error.
    public func cancelStream() {
        streams.current()?.cancel()
    }

    /// Opens the hub's server-sent event stream with the credential. A non-2xx response
    /// yields one `classifyStatsResponse` outcome and finishes; otherwise each event that
    /// `classifySse` recognises is yielded until the hub closes the stream. Finishes with a
    /// `HubClientError` on refusal or network failure, and without an error when cancelled
    /// (`cancelStream`, task cancellation, or the consumer stopping).
    public func stream(_ url: String, secret: String) -> AsyncThrowingStream<HubOutcome, any Error> {
        AsyncThrowingStream { continuation in
            let handle = StreamHandle()
            streams.set(handle)
            let producer = Task {
                do {
                    try await self.runStream(url: url, secret: secret, handle: handle) { continuation.yield($0) }
                    continuation.finish()
                } catch {
                    // An explicit cancel wins over a header timeout that raced with it.
                    if handle.isCancelled {
                        continuation.finish()
                    } else if handle.timedOut, let redacted = handle.redactedURL {
                        continuation.finish(throwing: HubClientError.transport(code: .timedOut, redactedURL: redacted))
                    } else if error is CancellationError {
                        continuation.finish()
                    } else {
                        continuation.finish(throwing: error)
                    }
                }
                self.streams.clear(handle)
            }
            handle.attach(producer)
            continuation.onTermination = { _ in handle.cancel() }
        }
    }

    private func runStream(
        url: String,
        secret: String,
        handle: StreamHandle,
        yield: (HubOutcome) -> Void
    ) async throws {
        // Android always checks the stream as carrying the credential.
        let checked = try RequestGate.check(method: "GET", url: url, credential: true)
        handle.redactedURL = checked.redacted
        try Task.checkCancellation()
        let connectTimeout = limits.streamConnect
        let watchdog = Task {
            try await Task.sleep(nanoseconds: nanoseconds(connectTimeout))
            handle.headerDeadlinePassed()
        }
        defer { watchdog.cancel() }

        guard Self.isSendableCredential(secret) else { throw HubClientError.invalidCredential }
        let (session, target) = try await route(checked, credential: true, resolveTimeout: connectTimeout)
        try Task.checkCancellation()
        var request = URLRequest(url: target)
        request.httpMethod = "GET"
        request.timeoutInterval = Self.streamIdleTimeout
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        request.setValue("Bearer \(secret)", forHTTPHeaderField: "Authorization")
        request.setValue("2", forHTTPHeaderField: "x-token-monitor-stream")
        request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")

        let bytes: URLSession.AsyncBytes
        let response: URLResponse
        do {
            (bytes, response) = try await session.bytes(for: request)
        } catch {
            throw Self.mapped(error, checked)
        }
        guard handle.headersReceived() else { throw CancellationError() }
        watchdog.cancel()
        guard let http = response as? HTTPURLResponse else {
            throw HubClientError.transport(code: .badServerResponse, redactedURL: checked.redacted)
        }

        do {
            if !(200...299).contains(http.statusCode) {
                var body: [UInt8] = []
                for try await byte in bytes {
                    if body.count >= Self.maxErrorBodyBytes { break }
                    body.append(byte)
                }
                if handle.isCancelled { return }
                yield(HubResponses.classifyStatsResponse(status: http.statusCode, body: String(decoding: body, as: UTF8.self)))
                return
            }
            var lines = SseLineSplitter()
            var buffer = SseBuffer()
            func feed(_ text: String) {
                for event in buffer.append(text) {
                    if let outcome = HubResponses.classifySse(event: event.event, data: event.data) { yield(outcome) }
                }
            }
            for try await byte in bytes {
                guard let line = lines.push(byte) else {
                    // A line longer than the cap is not an event the hub sends; stop before
                    // it can grow memory without bound.
                    if lines.overflowed {
                        throw HubClientError.transport(code: .dataLengthExceedsMaximum, redactedURL: checked.redacted)
                    }
                    continue
                }
                if handle.isCancelled { return }
                feed(line)
            }
            if !handle.isCancelled, let rest = lines.finish() { feed(rest) }
        } catch {
            throw Self.mapped(error, checked)
        }
    }
}

/// Runs `operation` and returns its result, but throws `URLError(.timedOut)` after
/// `seconds` and `CancellationError` as soon as the calling task is cancelled, without
/// waiting for `operation` to return (it is cancelled and its late result dropped).
func withDeadline<T: Sendable>(
    _ seconds: TimeInterval,
    _ operation: @escaping @Sendable () async throws -> T
) async throws -> T {
    try Task.checkCancellation()
    let once = ResumeOnce<T>()
    return try await withTaskCancellationHandler {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<T, any Error>) in
            let work = Task {
                do { once.resume(.success(try await operation())) } catch { once.resume(.failure(error)) }
            }
            let timer = Task {
                do {
                    try await Task.sleep(nanoseconds: nanoseconds(seconds))
                    once.resume(.failure(URLError(.timedOut)))
                } catch {}
            }
            once.install(continuation) {
                work.cancel()
                timer.cancel()
            }
        }
    } onCancel: {
        once.resume(.failure(CancellationError()))
    }
}

/// `seconds` as nanoseconds for `Task.sleep`, clamped to 0...1 year (NaN gives 0), so an
/// odd limit can never trap the conversion.
func nanoseconds(_ seconds: TimeInterval) -> UInt64 {
    guard seconds > 0 else { return 0 }
    return UInt64(min(seconds, 365 * 24 * 60 * 60) * 1_000_000_000)
}

/// Resumes a continuation once, with the first result to arrive (which may come before
/// the continuation is installed), then runs the cleanup.
final class ResumeOnce<T: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<T, any Error>?
    private var cleanup: (@Sendable () -> Void)?
    private var early: Result<T, any Error>?
    private var done = false

    func install(_ continuation: CheckedContinuation<T, any Error>, cleanup: @escaping @Sendable () -> Void) {
        let result: Result<T, any Error>? = lock.withLock {
            if let early {
                self.early = nil
                return early
            }
            self.continuation = continuation
            self.cleanup = cleanup
            return nil
        }
        if let result {
            cleanup()
            continuation.resume(with: result)
        }
    }

    func resume(_ result: Result<T, any Error>) {
        let pending: (CheckedContinuation<T, any Error>, (@Sendable () -> Void)?)? = lock.withLock {
            guard !done else { return nil }
            done = true
            guard let continuation else {
                early = result
                return nil
            }
            let cleanup = self.cleanup
            self.continuation = nil
            self.cleanup = nil
            return (continuation, cleanup)
        }
        guard let (continuation, cleanup) = pending else { return }
        cleanup?()
        continuation.resume(with: result)
    }
}

/// Refuses every redirect: the redirect response itself is returned to the caller.
final class NoRedirectDelegate: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest
    ) async -> URLRequest? {
        nil
    }
}

/// Splits the stream's bytes into UTF-8 text at each LF, so a multi-byte character or a
/// CRLF is never cut between two pieces (LF and CR never occur inside a UTF-8 sequence).
/// Each piece keeps its line ending; `SseBuffer` normalises CRLF and CR.
struct SseLineSplitter: Sendable {
    /// Longest line accepted (1 MiB). Stricter than Android's `readUtf8Line`, which has no
    /// cap: a rogue or broken peer could otherwise grow memory with an unterminated line.
    static let maxLineBytes = 1 << 20

    private var pending: [UInt8] = []
    private(set) var overflowed = false

    /// Adds one byte; returns the text up to and including it when it is a LF. Once a line
    /// exceeds `maxLineBytes`, `overflowed` is set and nothing more is returned.
    mutating func push(_ byte: UInt8) -> String? {
        guard !overflowed else { return nil }
        guard pending.count < Self.maxLineBytes else {
            overflowed = true
            pending.removeAll()
            return nil
        }
        pending.append(byte)
        guard byte == 0x0A else { return nil }
        defer { pending.removeAll(keepingCapacity: true) }
        return String(decoding: pending, as: UTF8.self)
    }

    /// At the end of the stream: the unterminated rest plus a LF, as Android's
    /// `readUtf8Line` returns a last line without a terminator. nil when nothing is left.
    mutating func finish() -> String? {
        guard !pending.isEmpty else { return nil }
        defer { pending.removeAll() }
        return String(decoding: pending, as: UTF8.self) + "\n"
    }
}

/// State of one running stream, shared by the producer task, its header watchdog,
/// `cancelStream` and the consumer's termination handler.
final class StreamHandle: @unchecked Sendable {
    private let lock = NSLock()
    private var producer: Task<Void, Never>?
    private var cancelled = false
    private var didTimeOut = false
    private var gotHeaders = false
    private var redacted: String?

    var isCancelled: Bool { lock.withLock { cancelled } }
    var timedOut: Bool { lock.withLock { didTimeOut } }

    var redactedURL: String? {
        get { lock.withLock { redacted } }
        set { lock.withLock { redacted = newValue } }
    }

    func attach(_ task: Task<Void, Never>) {
        let cancelNow = lock.withLock {
            producer = task
            return cancelled || didTimeOut
        }
        if cancelNow { task.cancel() }
    }

    func cancel() {
        let task = lock.withLock {
            cancelled = true
            return producer
        }
        task?.cancel()
    }

    /// Called by the watchdog: fails the stream unless the headers have arrived.
    func headerDeadlinePassed() {
        let task: Task<Void, Never>? = lock.withLock {
            guard !gotHeaders && !cancelled else { return nil }
            didTimeOut = true
            return producer
        }
        task?.cancel()
    }

    /// Marks the headers as received; false if the deadline already passed or the stream
    /// was cancelled.
    func headersReceived() -> Bool {
        lock.withLock {
            guard !didTimeOut && !cancelled else { return false }
            gotHeaders = true
            return true
        }
    }
}

/// The stream `cancelStream` acts on (Android keeps one `streamCall`).
final class StreamRegistry: @unchecked Sendable {
    private let lock = NSLock()
    private var handle: StreamHandle?

    func set(_ handle: StreamHandle) { lock.withLock { self.handle = handle } }

    func current() -> StreamHandle? { lock.withLock { handle } }

    func clear(_ handle: StreamHandle) {
        lock.withLock { if self.handle === handle { self.handle = nil } }
    }
}
