import Foundation
@testable import TokenMonitorCore

/// What the stub server answers.
enum StubReply: Sendable {
    /// Status, headers and body pieces; `finish: false` keeps the response open until the
    /// task is cancelled (an endless event stream).
    case response(status: Int, headers: [String: String] = [:], chunks: [Data] = [], finish: Bool = true)
    /// A redirect to `location`, reported the way the HTTP loader reports one.
    case redirect(status: Int, location: String)
    case failure(URLError.Code)
    /// Never answers, not even with headers, until the task is cancelled.
    case hang
}

struct RecordedRequest: Sendable {
    var url: URL
    var method: String
    var headers: [String: String]
    var body: Data?

    func header(_ name: String) -> String? {
        headers.first { $0.key.caseInsensitiveCompare(name) == .orderedSame }?.value
    }
}

/// Shared state of `StubURLProtocol`. URLProtocol instances are created by URLSession, so
/// the handler has to be global; suites that use it are serialized.
final class StubServer: @unchecked Sendable {
    static let shared = StubServer()

    private let lock = NSLock()
    private var handler: @Sendable (URLRequest) -> StubReply = { _ in .response(status: 200) }
    private var recorded: [RecordedRequest] = []
    private var stopped = 0

    func reset(_ handler: @escaping @Sendable (URLRequest) -> StubReply) {
        lock.withLock {
            self.handler = handler
            recorded = []
            stopped = 0
        }
    }

    var requests: [RecordedRequest] { lock.withLock { recorded } }
    var stopCount: Int { lock.withLock { stopped } }

    fileprivate func handle(_ request: URLRequest) -> StubReply {
        var body = request.httpBody
        if body == nil, let stream = request.httpBodyStream {
            stream.open()
            var data = Data()
            var buffer = [UInt8](repeating: 0, count: 4096)
            while stream.hasBytesAvailable {
                let count = stream.read(&buffer, maxLength: buffer.count)
                if count <= 0 { break }
                data.append(buffer, count: count)
            }
            stream.close()
            body = data
        }
        let entry = RecordedRequest(
            url: request.url!,
            method: request.httpMethod ?? "GET",
            headers: request.allHTTPHeaderFields ?? [:],
            body: body
        )
        // The handler runs outside the lock, so it may read `requests`.
        let handler = lock.withLock {
            recorded.append(entry)
            return self.handler
        }
        return handler(request)
    }

    fileprivate func noteStopped() { lock.withLock { stopped += 1 } }

    /// An ephemeral configuration whose only protocol is the stub.
    static func configuration() -> URLSessionConfiguration {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        return configuration
    }
}

final class StubURLProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let reply = StubServer.shared.handle(request)
        guard let client, let url = request.url else { return }
        switch reply {
        case .response(let status, let headers, let chunks, let finish):
            let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!
            client.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            for chunk in chunks { client.urlProtocol(self, didLoad: chunk) }
            if finish { client.urlProtocolDidFinishLoading(self) }
        case .redirect(let status, let location):
            let response = HTTPURLResponse(
                url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: ["Location": location]
            )!
            var next = request
            next.url = URL(string: location)
            client.urlProtocol(self, wasRedirectedTo: next, redirectResponse: response)
            client.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client.urlProtocolDidFinishLoading(self)
        case .failure(let code):
            client.urlProtocol(self, didFailWithError: URLError(code, userInfo: [NSURLErrorFailingURLErrorKey: url]))
        case .hang:
            break
        }
    }

    override func stopLoading() {
        StubServer.shared.noteStopped()
    }
}

/// A resolver stuck like a blocking `getaddrinfo`: it ignores cancellation and only fails
/// after `seconds`, long after the tests that use it expect an answer.
struct StalledResolver: HostResolver {
    var seconds: TimeInterval = 5

    func resolve(_ host: String) async throws -> [ResolvedAddress] {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            DispatchQueue.global().asyncAfter(deadline: .now() + seconds) { continuation.resume() }
        }
        throw URLError(.cannotFindHost)
    }
}

/// A resolver with fixed answers that records what it was asked.
final class FakeResolver: HostResolver, @unchecked Sendable {
    private let lock = NSLock()
    private let answers: [String: [ResolvedAddress]]
    private var asked: [String] = []

    init(_ answers: [String: [String]]) {
        self.answers = answers.mapValues { $0.map { ResolvedAddress(bytes: CredentialPolicy.parseIPAddress($0)!) } }
    }

    var queries: [String] { lock.withLock { asked } }

    func resolve(_ host: String) async throws -> [ResolvedAddress] {
        lock.withLock { asked.append(host) }
        guard let answer = answers[host] else { throw URLError(.cannotFindHost) }
        return answer
    }
}
