// Port of android/core/.../LinkApi.kt: wire shapes for the Node hub pairing API.
//
// The device token (`tmk_...`) is a credential. It never appears in `description`,
// `debugDescription` or a mirror (so not in `print`, `dump`, string interpolation or a
// failed test expectation), and the persisted binding JSON never contains it.
//
// Stricter than Android:
// - a token must be printable ASCII without spaces, at most 512 bytes, and longer than
//   the prefix (the hub sends `tmk_` plus 43 base64url characters); Android only checks
//   the prefix, so it also accepts a bare `tmk_`. This keeps control characters out of
//   the Authorization header.
// - a `token` that is an object or array is `.malformed`; kotlinx's `jsonPrimitive`
//   throws there, out of `classifyPairResponse`.
// - integer fields (`port`, `attemptsRemaining`) must be an optional `-` and ASCII digits
//   in the 32-bit range, as a JSON number or a string; kotlinx's `intOrNull` also takes
//   exponent forms (`1e3`) and surrounding whitespace inside a string.
//
// More lenient than Android, on fields that never carry a credential:
// - `attemptsRemaining` and `addresses` of the wrong JSON type read as nil and [] where
//   kotlinx throws out of `classifyPairResponse`;
// - like Android, `HubLinkBindingJson.decode` does not check the `v` field.

import Foundation

/// Hub identity from `GET /api/link` or `POST /api/pair`.
public struct HubIdentity: Sendable, Hashable {
    public var id: String
    public var name: String
    public var port: Int
    public var addresses: [String]

    public init(id: String, name: String, port: Int, addresses: [String]) {
        self.id = id
        self.name = name
        self.port = port
        self.addresses = addresses
    }
}

/// Successful `/api/pair` response. The token is the only credential a phone stores.
public struct PairSuccess: Sendable, Hashable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public var token: String
    public var hub: HubIdentity
    public var deviceId: String?
    public var deviceName: String?

    public init(token: String, hub: HubIdentity, deviceId: String?, deviceName: String?) {
        self.token = token
        self.hub = hub
        self.deviceId = deviceId
        self.deviceName = deviceName
    }

    public var description: String {
        "PairSuccess(token: \(redactedPlaceholder), hub: \(hub), deviceId: \(String(describing: deviceId)), deviceName: \(String(describing: deviceName)))"
    }

    public var debugDescription: String { description }

    public var customMirror: Mirror {
        Mirror(
            self,
            children: ["token": redactedPlaceholder, "hub": hub, "deviceId": deviceId as Any, "deviceName": deviceName as Any],
            displayStyle: .struct
        )
    }
}

/// `GET /api/link` payload for a device token.
public struct LinkStatus: Sendable, Hashable {
    public var hub: HubIdentity
    public var role: String
    public var linkId: String?

    public init(hub: HubIdentity, role: String, linkId: String?) {
        self.hub = hub
        self.role = role
        self.linkId = linkId
    }
}

public enum PairOutcome: Sendable, Hashable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    case paired(token: String, hub: HubIdentity)
    case invalidCode(attemptsRemaining: Int?)
    case locked
    case inactive
    case expired
    case badRequest
    case unreachable
    case malformed

    public var description: String {
        switch self {
        case .paired(_, let hub): return "paired(token: \(redactedPlaceholder), hub: \(hub))"
        case .invalidCode(let remaining): return "invalidCode(attemptsRemaining: \(String(describing: remaining)))"
        case .locked: return "locked"
        case .inactive: return "inactive"
        case .expired: return "expired"
        case .badRequest: return "badRequest"
        case .unreachable: return "unreachable"
        case .malformed: return "malformed"
        }
    }

    public var debugDescription: String { description }

    public var customMirror: Mirror {
        switch self {
        case .paired(_, let hub):
            return Mirror(self, children: ["token": redactedPlaceholder, "hub": hub], displayStyle: .enum)
        case .invalidCode(let remaining):
            return Mirror(self, children: ["attemptsRemaining": remaining as Any], displayStyle: .enum)
        default:
            return Mirror(self, children: [], displayStyle: .enum)
        }
    }
}

private let tokenPrefix = Array("tmk_".utf8)
private let maxTokenBytes = 512

/// A device token as the hub issues it: `tmk_` then at least one printable ASCII
/// character, no spaces.
func isDeviceToken(_ token: String) -> Bool {
    let bytes = token.utf8
    return bytes.count > tokenPrefix.count
        && bytes.count <= maxTokenBytes
        && bytes.starts(with: tokenPrefix)
        && bytes.allSatisfy { $0 > 0x20 && $0 < 0x7F }
}

/// Request body for `POST /api/pair`; values are JSON-escaped, never interpolated raw.
/// The platform defaults to "ios" (Android sends "android").
public func pairRequestBody(code: String, deviceId: String, deviceName: String, platform: String = "ios") -> String {
    "{" + [
        LinkJson.field("code", LinkJson.string(code)),
        LinkJson.field("deviceId", LinkJson.string(deviceId)),
        LinkJson.field("deviceName", LinkJson.string(deviceName)),
        LinkJson.field("platform", LinkJson.string(platform)),
    ].joined(separator: ",") + "}"
}

public func classifyPairResponse(status: Int, body: String) -> PairOutcome {
    let root = LinkJson.parseObject(body)
    if (200...299).contains(status) {
        guard case .string(let token)? = root?["token"], isDeviceToken(token) else { return .malformed }
        guard let hub = root?.child("hub").flatMap(hubIdentity) else { return .malformed }
        return .paired(token: token, hub: hub)
    }
    switch status {
    case 401: return .invalidCode(attemptsRemaining: LinkJson.intOrNull(root?["attemptsRemaining"]))
    case 404: return .inactive
    case 410: return .expired
    case 429: return .locked
    case 400, 413: return .badRequest
    case 500...599: return .unreachable
    default: return .malformed
    }
}

public func parsePairSuccess(status: Int, body: String) -> PairSuccess? {
    guard case .paired(let token, let hub) = classifyPairResponse(status: status, body: body),
          let root = LinkJson.parseObject(body)
    else { return nil }
    let device = root.child("device")
    return PairSuccess(
        token: token,
        hub: hub,
        deviceId: device.map { $0.text("id") }.flatMap { $0.isEmpty ? nil : $0 },
        deviceName: device.map { $0.text("name") }.flatMap { $0.isEmpty ? nil : $0 }
    )
}

/// Returns nil for non-2xx responses (older hubs return 404) and malformed bodies.
public func parseLinkStatus(status: Int, body: String) -> LinkStatus? {
    guard (200...299).contains(status),
          let root = LinkJson.parseObject(body),
          let hub = root.child("hub").flatMap(hubIdentity)
    else { return nil }
    let linkId = root.child("link").map { $0.text("id") }.flatMap { $0.isEmpty ? nil : $0 }
    return LinkStatus(hub: hub, role: root.text("role"), linkId: linkId)
}

/// Serialized form of the persisted binding; the token is never part of this JSON.
public enum HubLinkBindingJson {
    public static func encode(_ binding: HubLinkBinding) -> String {
        "{" + [
            LinkJson.field("v", "1"),
            LinkJson.field("hubId", LinkJson.string(binding.hubId)),
            LinkJson.field("hubName", LinkJson.string(binding.hubName)),
            LinkJson.field("port", String(binding.port)),
            LinkJson.field("pairedAt", LinkJson.string(binding.pairedAt)),
            LinkJson.field("candidates", "[" + binding.candidates.map(LinkJson.string).joined(separator: ",") + "]"),
        ].joined(separator: ",") + "}"
    }

    public static func decode(_ raw: String?) -> HubLinkBinding? {
        guard let raw, !ModelsCompat.isBlank(raw), let root = LinkJson.parseObject(raw) else { return nil }
        guard let hubId = normalizeHubId(root.text("hubId")),
              let port = LinkJson.intOrNull(root["port"]), (1...65535).contains(port)
        else { return nil }
        let hubName = cleanDisplayName(root.text("hubName")) ?? "Token Monitor"
        let items: [JSONValue] = root["candidates"].asArray ?? []
        let candidates = ModelsCompat.distinct(
            items.compactMap { normalizeCandidate(Optional($0).contentOrNull ?? "") }
        )
        return HubLinkBinding(
            hubId: hubId,
            hubName: hubName,
            port: port,
            candidates: Array(candidates.prefix(maxLinkCandidates)),
            pairedAt: ModelsCompat.trim(root.text("pairedAt"))
        )
    }
}

/// Exponential reconnect delay: 1 s, 2 s, 5 s, 10 s, 30 s, then 30 s forever. `reset()`
/// is called on the first successful stats frame.
public struct ReconnectBackoff: Sendable {
    public static let defaultSteps: [Int] = [1_000, 2_000, 5_000, 10_000, 30_000]

    private let stepsMs: [Int]
    private var index = 0

    /// `stepsMs` must not be empty (Android throws `IllegalArgumentException`).
    public init(stepsMs: [Int] = ReconnectBackoff.defaultSteps) {
        precondition(!stepsMs.isEmpty, "backoff needs at least one step")
        self.stepsMs = stepsMs
    }

    public mutating func nextDelayMs() -> Int {
        let delay = stepsMs[min(max(index, 0), stepsMs.count - 1)]
        if index < stepsMs.count - 1 { index += 1 }
        return delay
    }

    public mutating func reset() {
        index = 0
    }
}

private func hubIdentity(_ object: JSONObject) -> HubIdentity? {
    guard let id = normalizeHubId(object.text("id")),
          let port = LinkJson.intOrNull(object["port"]), (1...65535).contains(port)
    else { return nil }
    let name = cleanDisplayName(object.text("name")) ?? "Token Monitor"
    let items: [JSONValue] = object["addresses"].asArray ?? []
    let addresses = ModelsCompat.distinct(
        items.compactMap { Optional($0).contentOrNull.map(ModelsCompat.trim) }.filter(isIpv4)
    )
    return HubIdentity(id: id, name: name, port: port, addresses: Array(addresses.prefix(4)))
}

/// JSON helpers matching kotlinx.serialization's output and `intOrNull`.
enum LinkJson {
    static func parseObject(_ body: String) -> JSONObject? {
        guard case .object(let object)? = try? JSONValue.parse(body) else { return nil }
        return object
    }

    /// kotlinx `JsonPrimitive.intOrNull`, restricted to `-?[0-9]+` in the Int32 range.
    static func intOrNull(_ value: JSONValue?) -> Int? {
        let content: String
        switch value {
        case .literal(let raw)?: content = raw
        case .string(let text)?: content = text
        default: return nil
        }
        var digits = Substring(content).utf8
        if digits.first == UInt8(ascii: "-") { digits = digits.dropFirst() }
        guard !digits.isEmpty, digits.allSatisfy(IPLiteral.isDigit),
              let parsed = Int(content), parsed >= Int(Int32.min), parsed <= Int(Int32.max)
        else { return nil }
        return parsed
    }

    static func field(_ key: String, _ encodedValue: String) -> String {
        string(key) + ":" + encodedValue
    }

    /// A quoted JSON string escaped like kotlinx: `"`, `\` and U+0000–U+001F (short forms
    /// for \b \t \n \f \r, `\u00xx` otherwise); everything else is written as is.
    static func string(_ value: String) -> String {
        var out = "\""
        for scalar in value.unicodeScalars {
            switch scalar {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\u{08}": out += "\\b"
            case "\t": out += "\\t"
            case "\n": out += "\\n"
            case "\u{0C}": out += "\\f"
            case "\r": out += "\\r"
            case "\u{00}"..."\u{1F}":
                let hex = String(scalar.value, radix: 16)
                out += "\\u" + String(repeating: "0", count: 4 - hex.count) + hex
            default:
                out.unicodeScalars.append(scalar)
            }
        }
        return out + "\""
    }
}
