import Foundation

/// Classifies hub HTTP responses and server-sent events into `HubOutcome`s.
public enum HubResponses {
    /// The `error` field of a JSON error body, or nil when there is none.
    public static func errorCode(_ body: String) -> String? {
        guard case .object(let root)? = try? JSONValue.parse(body) else { return nil }
        return root["error"].contentOrNull
    }

    /// nil when `/api/health` answered 2xx, otherwise why the hub cannot be used.
    public static func classifyHealth(status: Int, body: String) -> HubFailure? {
        if (200...299).contains(status) { return nil }
        if status == 503 && errorCode(body) == "hub_stopping" { return .hubStopping }
        return .unreachable
    }

    public static func classifyStatsResponse(status: Int, body: String) -> HubOutcome {
        if status == 401 { return .failure(.unauthorized) }
        if status == 503 {
            switch errorCode(body) {
            case "secret_required"?: return .failure(.secretRequired)
            case "hub_stopping"?: return .failure(.hubStopping)
            default: return .failure(.unreachable)
            }
        }
        if !(200...299).contains(status) { return .failure(.unreachable) }
        do {
            return .stats(try StatsParser.parse(body))
        } catch {
            return .failure(.malformed)
        }
    }

    /// The outcome of one event from `/api/events`; nil for event types the app ignores.
    public static func classifySse(event: String, data: String) -> HubOutcome? {
        if event != "snapshot" && event != "stats" && event != "freshness" { return nil }
        guard case .object(let root)? = try? JSONValue.parse(data) else { return .failure(.malformed) }
        guard let stats = root["stats"] else { return .failure(.malformed) }
        if event == "freshness" { return parseFreshness(stats) }
        do {
            return .stats(try StatsParser.parseElement(stats))
        } catch {
            return .failure(.malformed)
        }
    }

    private static func parseFreshness(_ stats: JSONValue) -> HubOutcome {
        guard let node = Optional(stats).asObject else { return .failure(.malformed) }
        let devices = (node["devices"].asArray ?? []).compactMap { element -> DeviceFreshness? in
            guard let device = Optional(element).asObject else { return nil }
            let deviceId = device.text("deviceId")
            if deviceId.isEmpty { return nil }
            return DeviceFreshness(
                deviceId: deviceId,
                updatedAt: nonEmpty(device.text("updatedAt")),
                receivedAt: nonEmpty(device.text("receivedAt")),
                ageMs: device["ageMs"].asDoubleOrNull.map(ModelsCompat.toLong),
                stale: device["stale"].asBooleanOrNull
            )
        }
        return .freshness(
            FreshnessUpdate(
                updatedAt: nonEmpty(node.text("updatedAt")),
                staleAfterMs: node["staleAfterMs"].asDoubleOrNull.map(ModelsCompat.toLong),
                limitsUpdatedAt: nonEmpty(node.child("limits")?.text("updatedAt")),
                devices: devices
            )
        )
    }

    private static func nonEmpty(_ text: String?) -> String? {
        guard let text, !text.isEmpty else { return nil }
        return text
    }
}
