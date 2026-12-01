import Foundation

public enum SnapshotJson {
    public static func encode(_ snapshot: StatsSnapshot) -> String {
        var writer = JSONWriter()
        writer.object { writeSnapshot(&$0, snapshot) }
        return writer.text
    }

    public static func decode(_ raw: String) -> StatsSnapshot? {
        do {
            guard case .object(let root) = try JSONValue.parse(raw) else { return nil }
            return try decodeSnapshot(root)
        } catch {
            return nil
        }
    }

    // MARK: - Encoding

    private static func writeSnapshot(_ w: inout JSONWriter, _ snapshot: StatsSnapshot) {
        w.field("updatedAt", snapshot.updatedAt)
        w.nullableField("staleAfterMs", snapshot.staleAfterMs)
        w.objectField("today") { writePeriod(&$0, snapshot.today) }
        w.objectField("month") { writePeriod(&$0, snapshot.month) }
        w.objectField("allTime") { writePeriod(&$0, snapshot.allTime) }
        w.arrayField("providers", snapshot.providers) { w, provider in
            w.object { writeProvider(&$0, provider) }
        }
        w.nullableField("limitsUpdatedAt", snapshot.limitsUpdatedAt)
        w.arrayField("devices", snapshot.devices) { w, device in
            w.object { writeDevice(&$0, device) }
        }
        w.arrayField("week", snapshot.week) { w, day in
            w.object { writeDay(&$0, day) }
        }
        w.arrayField("daily", snapshot.daily) { w, day in
            w.object { writeDay(&$0, day) }
        }
        w.arrayField("monthly", snapshot.monthly) { w, month in
            w.object { writeMonth(&$0, month) }
        }
        w.nullableObjectField("history", snapshot.history) { w, history in
            writeHistory(&w, history)
        }
        w.field("historyRevision", snapshot.historyRevision)
        w.arrayField("historyDaily", snapshot.historyDaily) { w, day in
            w.object { writeDay(&$0, day) }
        }
    }

    private static func writePeriod(_ w: inout JSONWriter, _ period: PeriodSummary) {
        w.field("totalTokens", period.totalTokens)
        w.field("costUsd", period.costUsd)
        w.arrayField("clients", period.clients) { w, client in
            w.object { writeClient(&$0, client) }
        }
        w.arrayField("models", period.models) { w, model in
            w.object { writeClient(&$0, model) }
        }
        w.arrayField("toolModels", period.toolModels) { w, group in
            w.object { writeToolModel(&$0, group) }
        }
    }

    private static func writeClient(_ w: inout JSONWriter, _ client: ClientUsage) {
        w.field("id", client.id)
        w.field("tokens", client.tokens)
        w.field("costUsd", client.costUsd)
    }

    private static func writeToolModel(_ w: inout JSONWriter, _ group: ToolModelUsage) {
        w.field("toolId", group.toolId)
        w.arrayField("models", group.models) { w, model in
            w.object { writeClient(&$0, model) }
        }
    }

    private static func writeProvider(_ w: inout JSONWriter, _ provider: LimitProvider) {
        w.field("provider", provider.provider)
        w.field("status", provider.status)
        w.field("stale", provider.stale)
        w.field("planLabel", provider.planLabel)
        w.field("accountKey", provider.accountKey)
        w.arrayField("windows", provider.windows) { w, window in
            w.object { writeWindow(&$0, window) }
        }
    }

    private static func writeWindow(_ w: inout JSONWriter, _ window: LimitWindow) {
        w.field("label", window.label)
        w.field("kind", window.kind)
        w.nullableField("usedPercent", window.usedPercent)
        w.nullableField("remaining", window.remaining)
        w.nullableField("currency", window.currency)
        w.nullableField("metric", window.metric)
        w.nullableField("resetsAt", window.resetsAt)
        w.field("showMeter", window.showMeter)
    }

    private static func writeDevice(_ w: inout JSONWriter, _ device: DeviceSummary) {
        w.field("deviceId", device.deviceId)
        w.field("hostname", device.hostname)
        w.field("stale", device.stale)
        w.nullableField("ageMs", device.ageMs)
        w.field("todayTokens", device.todayTokens)
        w.field("monthTokens", device.monthTokens)
        w.field("allTimeTokens", device.allTimeTokens)
        w.nullableField("updatedAt", device.updatedAt)
        w.nullableField("receivedAt", device.receivedAt)
    }

    private static func writeDay(_ w: inout JSONWriter, _ day: DayUsage) {
        w.field("date", day.date)
        w.nullableField("tokens", day.tokens)
        w.nullableField("costUsd", day.costUsd)
    }

    private static func writeMonth(_ w: inout JSONWriter, _ month: MonthUsage) {
        w.field("month", month.month)
        w.field("tokens", month.tokens)
        w.field("costUsd", month.costUsd)
    }

    private static func writeHistory(_ w: inout JSONWriter, _ history: HistorySummary) {
        w.field("totalTokens", history.totalTokens)
        w.field("costUsd", history.costUsd)
        w.field("activeDays", history.activeDays)
        w.field("currentStreak", history.currentStreak)
        w.field("peakDayTokens", history.peakDayTokens)
        w.field("favoriteModel", history.favoriteModel)
        w.field("messages", history.messages)
        w.field("activeTimeMs", history.activeTimeMs)
    }

    // MARK: - Decoding

    private enum DecodeError: Error {
        case invalid
    }

    private static func decodeSnapshot(_ obj: JSONObject) throws -> StatsSnapshot {
        StatsSnapshot(
            updatedAt: try string(obj, "updatedAt", default: ""),
            staleAfterMs: try nullableLong(obj, "staleAfterMs"),
            today: try object(obj, "today", default: PeriodSummary(), decode: decodePeriod),
            month: try object(obj, "month", default: PeriodSummary(), decode: decodePeriod),
            allTime: try object(obj, "allTime", default: PeriodSummary(), decode: decodePeriod),
            providers: try array(obj, "providers", decode: decodeProvider),
            limitsUpdatedAt: try nullableString(obj, "limitsUpdatedAt"),
            devices: try array(obj, "devices", decode: decodeDevice),
            week: try array(obj, "week", decode: decodeDay),
            daily: try array(obj, "daily", decode: decodeDay),
            monthly: try array(obj, "monthly", decode: decodeMonth),
            history: try nullableObject(obj, "history", decode: decodeHistory),
            historyRevision: try string(obj, "historyRevision", default: ""),
            historyDaily: try array(obj, "historyDaily", decode: decodeDay)
        )
    }

    private static func decodePeriod(_ obj: JSONObject) throws -> PeriodSummary {
        PeriodSummary(
            totalTokens: try long(obj, "totalTokens", default: 0),
            costUsd: try double(obj, "costUsd", default: 0.0),
            clients: try array(obj, "clients", decode: decodeClient),
            models: try array(obj, "models", decode: decodeClient),
            toolModels: try array(obj, "toolModels", decode: decodeToolModel)
        )
    }

    private static func decodeClient(_ obj: JSONObject) throws -> ClientUsage {
        ClientUsage(
            id: try requiredString(obj, "id"),
            tokens: try requiredLong(obj, "tokens"),
            costUsd: try requiredDouble(obj, "costUsd")
        )
    }

    private static func decodeToolModel(_ obj: JSONObject) throws -> ToolModelUsage {
        ToolModelUsage(
            toolId: try requiredString(obj, "toolId"),
            models: try array(obj, "models", decode: decodeClient)
        )
    }

    private static func decodeProvider(_ obj: JSONObject) throws -> LimitProvider {
        LimitProvider(
            provider: try requiredString(obj, "provider"),
            status: try requiredString(obj, "status"),
            stale: try requiredBool(obj, "stale"),
            planLabel: try requiredString(obj, "planLabel"),
            accountKey: try string(obj, "accountKey", default: ""),
            windows: try array(obj, "windows", decode: decodeWindow)
        )
    }

    private static func decodeWindow(_ obj: JSONObject) throws -> LimitWindow {
        LimitWindow(
            label: try requiredString(obj, "label"),
            kind: try requiredString(obj, "kind"),
            usedPercent: try nullableDouble(obj, "usedPercent"),
            remaining: try nullableDouble(obj, "remaining"),
            currency: try nullableString(obj, "currency"),
            metric: try nullableString(obj, "metric"),
            resetsAt: try nullableString(obj, "resetsAt"),
            showMeter: try bool(obj, "showMeter", default: true)
        )
    }

    private static func decodeDevice(_ obj: JSONObject) throws -> DeviceSummary {
        DeviceSummary(
            deviceId: try requiredString(obj, "deviceId"),
            hostname: try requiredString(obj, "hostname"),
            stale: try requiredBool(obj, "stale"),
            ageMs: try nullableLong(obj, "ageMs"),
            todayTokens: try long(obj, "todayTokens", default: 0),
            monthTokens: try long(obj, "monthTokens", default: 0),
            allTimeTokens: try long(obj, "allTimeTokens", default: 0),
            updatedAt: try nullableString(obj, "updatedAt"),
            receivedAt: try nullableString(obj, "receivedAt")
        )
    }

    private static func decodeDay(_ obj: JSONObject) throws -> DayUsage {
        DayUsage(
            date: try requiredString(obj, "date"),
            tokens: try nullableLong(obj, "tokens"),
            costUsd: try nullableDouble(obj, "costUsd")
        )
    }

    private static func decodeMonth(_ obj: JSONObject) throws -> MonthUsage {
        MonthUsage(
            month: try requiredString(obj, "month"),
            tokens: try long(obj, "tokens", default: 0),
            costUsd: try double(obj, "costUsd", default: 0.0)
        )
    }

    private static func decodeHistory(_ obj: JSONObject) throws -> HistorySummary {
        HistorySummary(
            totalTokens: try long(obj, "totalTokens", default: 0),
            costUsd: try double(obj, "costUsd", default: 0.0),
            activeDays: try int32(obj, "activeDays", default: 0),
            currentStreak: try int32(obj, "currentStreak", default: 0),
            peakDayTokens: try long(obj, "peakDayTokens", default: 0),
            favoriteModel: try string(obj, "favoriteModel", default: ""),
            messages: try long(obj, "messages", default: 0),
            activeTimeMs: try long(obj, "activeTimeMs", default: 0)
        )
    }

    private static func requiredString(_ obj: JSONObject, _ key: String) throws -> String {
        guard case .string(let value)? = obj[key] else { throw DecodeError.invalid }
        return value
    }

    private static func string(_ obj: JSONObject, _ key: String, default fallback: String) throws -> String {
        guard let raw = obj[key] else { return fallback }
        guard case .string(let value) = raw else { throw DecodeError.invalid }
        return value
    }

    private static func nullableString(_ obj: JSONObject, _ key: String) throws -> String? {
        guard let raw = obj[key] else { return nil }
        switch raw {
        case .null: return nil
        case .string(let value): return value
        default: throw DecodeError.invalid
        }
    }

    private static func requiredBool(_ obj: JSONObject, _ key: String) throws -> Bool {
        guard let raw = obj[key] else { throw DecodeError.invalid }
        return try decodeBool(raw)
    }

    private static func bool(_ obj: JSONObject, _ key: String, default fallback: Bool) throws -> Bool {
        guard let raw = obj[key] else { return fallback }
        return try decodeBool(raw)
    }

    private static func decodeBool(_ value: JSONValue) throws -> Bool {
        guard case .literal(let raw) = value else { throw DecodeError.invalid }
        if raw == "true" { return true }
        if raw == "false" { return false }
        throw DecodeError.invalid
    }

    private static func requiredLong(_ obj: JSONObject, _ key: String) throws -> Int {
        guard let raw = obj[key] else { throw DecodeError.invalid }
        return try decodeLong(raw)
    }

    private static func long(_ obj: JSONObject, _ key: String, default fallback: Int) throws -> Int {
        guard let raw = obj[key] else { return fallback }
        return try decodeLong(raw)
    }

    private static func nullableLong(_ obj: JSONObject, _ key: String) throws -> Int? {
        guard let raw = obj[key] else { return nil }
        if case .null = raw { return nil }
        return try decodeLong(raw)
    }

    private static func decodeLong(_ value: JSONValue) throws -> Int {
        guard case .literal(let raw) = value, let parsed = Int64(raw) else { throw DecodeError.invalid }
        return Int(parsed)
    }

    private static func int32(_ obj: JSONObject, _ key: String, default fallback: Int) throws -> Int {
        guard let raw = obj[key] else { return fallback }
        guard case .literal(let text) = raw, let parsed = Int32(text) else { throw DecodeError.invalid }
        return Int(parsed)
    }

    private static func requiredDouble(_ obj: JSONObject, _ key: String) throws -> Double {
        guard let raw = obj[key] else { throw DecodeError.invalid }
        return try decodeDouble(raw)
    }

    private static func double(_ obj: JSONObject, _ key: String, default fallback: Double) throws -> Double {
        guard let raw = obj[key] else { return fallback }
        return try decodeDouble(raw)
    }

    private static func nullableDouble(_ obj: JSONObject, _ key: String) throws -> Double? {
        guard let raw = obj[key] else { return nil }
        if case .null = raw { return nil }
        return try decodeDouble(raw)
    }

    private static func decodeDouble(_ value: JSONValue) throws -> Double {
        guard case .literal(let raw) = value, let parsed = Double(raw), parsed.isFinite else {
            throw DecodeError.invalid
        }
        return parsed
    }

    private static func object<T>(
        _ obj: JSONObject,
        _ key: String,
        default fallback: T,
        decode: (JSONObject) throws -> T
    ) throws -> T {
        guard let raw = obj[key] else { return fallback }
        guard case .object(let child) = raw else { throw DecodeError.invalid }
        return try decode(child)
    }

    private static func nullableObject<T>(
        _ obj: JSONObject,
        _ key: String,
        decode: (JSONObject) throws -> T
    ) throws -> T? {
        guard let raw = obj[key] else { return nil }
        switch raw {
        case .null: return nil
        case .object(let child): return try decode(child)
        default: throw DecodeError.invalid
        }
    }

    private static func array<T>(
        _ obj: JSONObject,
        _ key: String,
        decode: (JSONObject) throws -> T
    ) throws -> [T] {
        guard let raw = obj[key] else { return [] }
        guard case .array(let items) = raw else { throw DecodeError.invalid }
        return try items.map { element in
            guard case .object(let child) = element else { throw DecodeError.invalid }
            return try decode(child)
        }
    }
}

/// Compact JSON writer matching kotlinx.serialization's default formatting: exact field
/// order, no whitespace, UTF-8 kept literal, `/` unescaped, and control characters below
/// 0x20 escaped as `\b`, `\t`, `\n`, `\f`, `\r` or lowercase `\u00xx`.
struct JSONWriter {
    private var bytes: [UInt8] = []
    private var needsComma: [Bool] = []
    private static let hex: [UInt8] = Array("0123456789abcdef".utf8)

    var text: String { String(decoding: bytes, as: UTF8.self) }

    mutating func object(_ body: (inout JSONWriter) -> Void) {
        bytes.append(UInt8(ascii: "{"))
        needsComma.append(false)
        body(&self)
        needsComma.removeLast()
        bytes.append(UInt8(ascii: "}"))
    }

    mutating func field(_ key: String, _ value: String) {
        fieldPrefix(key)
        writeString(value)
    }

    mutating func field(_ key: String, _ value: Int) {
        fieldPrefix(key)
        writeInt(value)
    }

    mutating func field(_ key: String, _ value: Double) {
        fieldPrefix(key)
        writeDouble(value)
    }

    mutating func field(_ key: String, _ value: Bool) {
        fieldPrefix(key)
        writeBool(value)
    }

    mutating func nullableField(_ key: String, _ value: String?) {
        fieldPrefix(key)
        if let value { writeString(value) } else { writeNull() }
    }

    mutating func nullableField(_ key: String, _ value: Int?) {
        fieldPrefix(key)
        if let value { writeInt(value) } else { writeNull() }
    }

    mutating func nullableField(_ key: String, _ value: Double?) {
        fieldPrefix(key)
        if let value { writeDouble(value) } else { writeNull() }
    }

    mutating func objectField(_ key: String, _ body: (inout JSONWriter) -> Void) {
        fieldPrefix(key)
        object(body)
    }

    mutating func nullableObjectField<T>(_ key: String, _ value: T?, _ body: (inout JSONWriter, T) -> Void) {
        fieldPrefix(key)
        if let value {
            object { body(&$0, value) }
        } else {
            writeNull()
        }
    }

    mutating func arrayField<S: Sequence>(_ key: String, _ items: S, _ body: (inout JSONWriter, S.Element) -> Void) {
        fieldPrefix(key)
        bytes.append(UInt8(ascii: "["))
        var first = true
        for item in items {
            if !first { bytes.append(UInt8(ascii: ",")) }
            first = false
            body(&self, item)
        }
        bytes.append(UInt8(ascii: "]"))
    }

    private mutating func fieldPrefix(_ key: String) {
        let last = needsComma.count - 1
        if needsComma[last] { bytes.append(UInt8(ascii: ",")) }
        needsComma[last] = true
        writeString(key)
        bytes.append(UInt8(ascii: ":"))
    }

    private mutating func writeNull() {
        bytes.append(contentsOf: "null".utf8)
    }

    private mutating func writeBool(_ value: Bool) {
        bytes.append(contentsOf: (value ? "true" : "false").utf8)
    }

    private mutating func writeInt(_ value: Int) {
        bytes.append(contentsOf: String(value).utf8)
    }

    private mutating func writeDouble(_ value: Double) {
        bytes.append(contentsOf: (value.isFinite ? String(value) : "0.0").utf8)
    }

    private mutating func writeString(_ value: String) {
        bytes.append(UInt8(ascii: "\""))
        for byte in value.utf8 {
            switch byte {
            case 0x22: bytes.append(contentsOf: [UInt8(ascii: "\\"), UInt8(ascii: "\"")])
            case 0x5C: bytes.append(contentsOf: [UInt8(ascii: "\\"), UInt8(ascii: "\\")])
            case 0x08: bytes.append(contentsOf: [UInt8(ascii: "\\"), UInt8(ascii: "b")])
            case 0x09: bytes.append(contentsOf: [UInt8(ascii: "\\"), UInt8(ascii: "t")])
            case 0x0A: bytes.append(contentsOf: [UInt8(ascii: "\\"), UInt8(ascii: "n")])
            case 0x0C: bytes.append(contentsOf: [UInt8(ascii: "\\"), UInt8(ascii: "f")])
            case 0x0D: bytes.append(contentsOf: [UInt8(ascii: "\\"), UInt8(ascii: "r")])
            case 0x00...0x1F:
                bytes.append(contentsOf: [
                    UInt8(ascii: "\\"),
                    UInt8(ascii: "u"),
                    UInt8(ascii: "0"),
                    UInt8(ascii: "0"),
                    Self.hex[Int(byte >> 4)],
                    Self.hex[Int(byte & 0x0F)],
                ])
            default:
                bytes.append(byte)
            }
        }
        bytes.append(UInt8(ascii: "\""))
    }
}
