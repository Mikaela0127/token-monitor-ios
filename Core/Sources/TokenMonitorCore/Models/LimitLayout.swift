import Foundation

/// What the Home page shows of each limit provider, like the desktop's "Home limit
/// providers" and "Visible usage items". A provider is identified by `layoutKey()`, so
/// two accounts of the same provider are set separately. The Limits page always lists
/// every provider and window, in the same order.
///
/// - Order: with no custom order, providers are sorted least remaining first (the
///   desktop default). With a custom order, known keys keep that order and providers
///   that appear later are appended in the default order.
/// - `hidden`: provider keys left off Home. They stay hidden until shown again, even
///   while the hub does not report them.
/// - Windows: by default a Home card shows the provider's 5-hour (`session`) and
///   `weekly` windows, or every window when it has neither. `windowsShown` and
///   `windowsHidden` hold the user's exceptions, keyed by `windowKey`.
public struct LimitLayout: Sendable, Hashable {
    public var hidden: Set<String>
    public var order: [String]
    public var windowsShown: Set<String>
    public var windowsHidden: Set<String>

    public init(
        hidden: Set<String> = [],
        order: [String] = [],
        windowsShown: Set<String> = [],
        windowsHidden: Set<String> = []
    ) {
        self.hidden = hidden
        self.order = order
        self.windowsShown = windowsShown
        self.windowsHidden = windowsHidden
    }

    public var customOrder: Bool { !order.isEmpty }

    public func isHidden(_ provider: LimitProvider) -> Bool {
        hidden.contains(provider.layoutKey())
    }

    public func withVisible(_ key: String, _ visible: Bool) -> LimitLayout {
        var result = self
        if visible {
            result.hidden.remove(key)
        } else {
            result.hidden.insert(key)
        }
        return result
    }

    /// Moves `key` one place up (negative `delta`) or down within `current`, and pins the result.
    public func moved(_ current: [LimitProvider], key: String, delta: Int) -> LimitLayout {
        var keys = current.map { $0.layoutKey() }
        guard let from = keys.firstIndex(of: key) else { return self }
        let to = min(max(from &+ delta, 0), keys.count - 1)
        if to == from { return self }
        keys.insert(keys.remove(at: from), at: to)
        return pinned(keys)
    }

    public func withDefaultOrder() -> LimitLayout {
        var result = self
        result.order = []
        return result
    }

    /// Applies a drag on Home: `reordered` is the new order of the Home cards' keys. They
    /// fill the places those keys hold in `current` (every provider, in display order),
    /// so providers that are not on Home keep their places.
    public func reordered(_ current: [LimitProvider], _ reordered: [String]) -> LimitLayout {
        let keys = current.map { $0.layoutKey() }
        let moving = Set(reordered)
        if moving.count != reordered.count || !Set(keys).isSuperset(of: moving) { return self }
        var queue = reordered[...]
        // Android throws if `current` repeats a moving key; here the extra slot keeps its key.
        let result = keys.map { key in moving.contains(key) ? (queue.popFirst() ?? key) : key }
        if result == keys { return self }
        return pinned(result)
    }

    /// Stores `display` (the providers reported now, in their new order) as the custom
    /// order. Keys of providers the hub does not report right now keep their slots in the
    /// stored order, so a temporary absence does not demote them.
    private func pinned(_ display: [String]) -> LimitLayout {
        let present = Set(display)
        let base = order + display.filter { !order.contains($0) }
        var queue = display[...]
        var result = self
        // Android throws if a hand-built `order` repeats a present key; here it keeps its key.
        result.order = base.map { key in present.contains(key) ? (queue.popFirst() ?? key) : key }
        return result
    }

    /// The windows a Home card shows for `provider`, in the hub's order.
    public func homeWindows(_ provider: LimitProvider) -> [LimitWindow] {
        let defaults = LimitLayout.defaultHomeWindows(provider)
        return provider.windows.filter { window in
            let key = LimitLayout.windowKey(provider, window)
            if windowsHidden.contains(key) { return false }
            if windowsShown.contains(key) { return true }
            return defaults.contains(window)
        }
    }

    public func withWindow(_ provider: LimitProvider, _ window: LimitWindow, visible: Bool) -> LimitLayout {
        let key = LimitLayout.windowKey(provider, window)
        // Store only exceptions to the default, so a default that changes later still applies.
        let byDefault = LimitLayout.defaultHomeWindows(provider).contains(window)
        var result = self
        if visible && !byDefault {
            result.windowsShown.insert(key)
        } else {
            result.windowsShown.remove(key)
        }
        if !visible && byDefault {
            result.windowsHidden.insert(key)
        } else {
            result.windowsHidden.remove(key)
        }
        return result
    }

    private static let separator = "\n"
    private static let homeKinds: Set<String> = ["session", "weekly"]

    public static func decode(
        hidden: String?,
        order: String?,
        windowsShown: String? = nil,
        windowsHidden: String? = nil
    ) -> LimitLayout {
        LimitLayout(
            hidden: Set(split(hidden)),
            order: ModelsCompat.distinct(split(order)),
            windowsShown: Set(split(windowsShown)),
            windowsHidden: Set(split(windowsHidden))
        )
    }

    public static func encodeHidden(_ layout: LimitLayout) -> String { sortedJoined(layout.hidden) }

    public static func encodeOrder(_ layout: LimitLayout) -> String { layout.order.joined(separator: separator) }

    public static func encodeWindowsShown(_ layout: LimitLayout) -> String { sortedJoined(layout.windowsShown) }

    public static func encodeWindowsHidden(_ layout: LimitLayout) -> String { sortedJoined(layout.windowsHidden) }

    /// Identity of one window of one provider account; the label separates same-kind windows.
    public static func windowKey(_ provider: LimitProvider, _ window: LimitWindow) -> String {
        "\(provider.layoutKey())\t\(clean(window.kind))\t\(clean(window.label))"
    }

    /// Hub text must not contain the separators used when the keys are stored.
    static func clean(_ text: String) -> String {
        ModelsCompat.replacingScalars(text, ["\n", "\t"], with: " ")
    }

    private static func defaultHomeWindows(_ provider: LimitProvider) -> [LimitWindow] {
        let preferred = provider.windows.filter { homeKinds.contains($0.kind) }
        return preferred.isEmpty ? provider.windows : preferred
    }

    private static func sortedJoined(_ keys: Set<String>) -> String {
        keys.sorted(by: ModelsCompat.less).joined(separator: separator)
    }

    /// Kotlin `split("\n")` by scalar, dropping blank entries.
    private static func split(_ raw: String?) -> [String] {
        (raw ?? "").unicodeScalars
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { String(String.UnicodeScalarView($0)) }
            .filter { !ModelsCompat.isBlank($0) }
    }
}

extension LimitProvider {
    /// Stable identity of one provider account; `accountKey` is a hash or empty.
    public func layoutKey() -> String {
        LimitLayout.clean(ModelsCompat.isBlank(accountKey) ? provider : "\(provider)|\(accountKey)")
    }

    /// Highest used share among the provider's metered windows, or nil when it has none.
    func peakUsedPercent() -> Double? {
        windows.compactMap { window -> Double? in
            guard let percent = window.usedPercent, window.showMeter, percent.isFinite, percent >= 0 else { return nil }
            return percent
        }.max { ModelsCompat.greater($1, $0) } // Kotlin `maxOrNull` (Math.max): 0.0 beats -0.0.
    }
}

extension Array where Element == LimitProvider {
    /// Every provider, hidden ones included, in display order (for the settings list).
    public func inLayoutOrder(_ layout: LimitLayout) -> [LimitProvider] {
        // Least remaining first; providers without a meter keep the hub's order at the end.
        let byDefault = ModelsCompat.stableSorted(self) { lhs, rhs in
            let left = lhs.peakUsedPercent()
            let right = rhs.peakUsedPercent()
            if (left == nil) != (right == nil) { return left != nil }
            return ModelsCompat.greater(left ?? 0, right ?? 0)
        }
        if !layout.customOrder { return byDefault }
        var rank: [String: Int] = [:]
        for (index, key) in layout.order.enumerated() { rank[key] = index }
        let ranked = byDefault.compactMap { provider in rank[provider.layoutKey()].map { (provider, $0) } }
        let pinned = ModelsCompat.stableSorted(ranked) { $0.1 < $1.1 }.map(\.0)
        let fresh = byDefault.filter { rank[$0.layoutKey()] == nil }
        return pinned + fresh
    }

    /// The providers shown on Home, in display order.
    public func arranged(_ layout: LimitLayout) -> [LimitProvider] {
        inLayoutOrder(layout).filter { !layout.isHidden($0) }
    }
}

extension StatsSnapshot {
    /// The snapshot as Home shows it: Home providers with their chosen windows only.
    public func withLimitLayout(_ layout: LimitLayout) -> StatsSnapshot {
        var result = self
        result.providers = providers.arranged(layout).map { provider in
            var shown = provider
            shown.windows = layout.homeWindows(provider)
            return shown
        }
        return result
    }
}
