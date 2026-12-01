import Observation
import SwiftUI
import TokenMonitorCore

/// Coordinates long-press-and-drag reordering of Home limit cards inside a scroll view,
/// ported from Android's `HomeReorder.kt`.
///
/// While a drag runs, `order` holds the local card order; the new order is committed once
/// when the finger lifts (an interrupted gesture discards it).
@MainActor
@Observable
final class HomeCardDrag {
    static let coordinateSpace = "homeCardReorder"

    private(set) var draggingKey: String?
    private(set) var offset: CGFloat = 0
    private(set) var hapticTrigger = 0

    private var order: [String] = []
    private var frames: [String: CGRect] = [:]
    private var initialSlotMinY: CGFloat = 0
    private var expectedSlotMinY: CGFloat?
    private var lastTranslationY: CGFloat?

    /// The card order to render: local dragged order while dragging, otherwise `keys`.
    func displayed(_ keys: [String]) -> [String] {
        guard draggingKey != nil else { return keys }
        let present = Set(keys)
        let known = Set(order)
        return order.filter { present.contains($0) } + keys.filter { !known.contains($0) }
    }

    func updateFrames(_ updated: [String: CGRect]) {
        frames = updated
        if let key = draggingKey,
           let expected = expectedSlotMinY,
           let current = frames[key],
           abs(current.minY - expected) < 2 {
            expectedSlotMinY = nil
        }
    }

    func start(key: String, keys: [String]) {
        guard draggingKey == nil else { return }
        order = keys
        offset = 0
        initialSlotMinY = frames[key]?.minY ?? 0
        expectedSlotMinY = nil
        lastTranslationY = nil
        draggingKey = key
        hapticTrigger &+= 1
    }

    func drag(key: String, translationY: CGFloat) {
        guard draggingKey == key else { return }
        let dy = translationY - (lastTranslationY ?? translationY)
        lastTranslationY = translationY

        let desiredTop = initialSlotMinY + translationY
        let referenceMinY = expectedSlotMinY ?? frames[key]?.minY ?? initialSlotMinY
        offset = desiredTop - referenceMinY

        // Wait until the layout frames reflect the latest swap before checking another swap.
        let laidOut = frames
            .filter { order.contains($0.key) }
            .sorted { $0.value.minY < $1.value.minY }
            .map(\.key)
        let expectedLaidOut = order.filter { frames[$0] != nil }
        guard laidOut == expectedLaidOut,
              let position = laidOut.firstIndex(of: key),
              let currentFrame = frames[key]
        else { return }

        let middle = desiredTop + currentFrame.height / 2
        let targetKey: String?
        if dy > 0, position + 1 < laidOut.count {
            let candidate = laidOut[position + 1]
            if let targetFrame = frames[candidate], middle > targetFrame.midY {
                targetKey = candidate
            } else {
                targetKey = nil
            }
        } else if dy < 0, position - 1 >= 0 {
            let candidate = laidOut[position - 1]
            if let targetFrame = frames[candidate], middle < targetFrame.midY {
                targetKey = candidate
            } else {
                targetKey = nil
            }
        } else {
            targetKey = nil
        }

        guard let targetKey,
              let targetFrame = frames[targetKey],
              let from = order.firstIndex(of: key),
              let to = order.firstIndex(of: targetKey)
        else { return }

        var nextOrder = order
        let moved = nextOrder.remove(at: from)
        nextOrder.insert(moved, at: to)
        order = nextOrder

        let newSlotMinY = to > from
            ? targetFrame.maxY - currentFrame.height
            : targetFrame.minY
        expectedSlotMinY = newSlotMinY
        offset = desiredTop - newSlotMinY
    }

    func end(key: String, keys: [String], onCommit: ([String]) -> Void) {
        guard draggingKey == key else { return }
        let result = displayed(keys)
        reset()
        onCommit(result)
    }

    func cancel(key: String) {
        if draggingKey == key {
            reset()
        }
    }

    private func reset() {
        draggingKey = nil
        offset = 0
        expectedSlotMinY = nil
        lastTranslationY = nil
    }
}

private struct HomeCardFramePreferenceKey: PreferenceKey {
    static let defaultValue: [String: CGRect] = [:]

    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, latest in latest })
    }
}

/// Long-press a Home limit card to lift it, then drag vertically to reorder.
private struct HomeCardDragModifier: ViewModifier {
    let drag: HomeCardDrag
    let key: String
    let keys: [String]
    let onCommit: ([String]) -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var startY: CGFloat = 0

    private var lifted: Bool {
        drag.draggingKey == key
    }

    private var gesture: LongPressDragRecognizer {
        LongPressDragRecognizer(
            minimumDuration: 0.35,
            coordinateSpace: HomeCardDrag.coordinateSpace,
            onBegan: { location in
                startY = location.y
                drag.start(key: key, keys: keys)
            },
            onChanged: { location in
                drag.drag(key: key, translationY: location.y - startY)
            },
            onEnded: { lifted in
                if lifted {
                    drag.end(key: key, keys: keys, onCommit: onCommit)
                } else {
                    drag.cancel(key: key)
                }
            }
        )
    }

    func body(content: Content) -> some View {
        let palette = TokenPalette.resolve(colorScheme)
        content
            .background {
                if lifted {
                    // Cards are translucent; back the lifted card so cards below do not show through.
                    RoundedRectangle(cornerRadius: TokenRadius.panel, style: .continuous)
                        .fill(palette.surface)
                }
            }
            .scaleEffect(lifted && !reduceMotion ? 1.02 : 1.0)
            .offset(y: lifted ? drag.offset : 0)
            .zIndex(lifted ? 1 : 0)
            .background {
                GeometryReader { proxy in
                    Color.clear.preference(
                        key: HomeCardFramePreferenceKey.self,
                        value: [key: proxy.frame(in: .named(HomeCardDrag.coordinateSpace))]
                    )
                }
            }
            .animation(
                lifted ? nil : Motion.tween(Motion.pressDuration, reduceMotion: reduceMotion),
                value: lifted
            )
            .gesture(gesture)
    }
}

extension View {
    @MainActor
    func homeCardReorderContainer(drag: HomeCardDrag) -> some View {
        coordinateSpace(name: HomeCardDrag.coordinateSpace)
            .onPreferenceChange(HomeCardFramePreferenceKey.self) { frames in
                MainActor.assumeIsolated {
                    drag.updateFrames(frames)
                }
            }
            .sensoryFeedback(.impact(flexibility: .soft), trigger: drag.hapticTrigger)
    }

    @MainActor
    func homeCardDrag(
        drag: HomeCardDrag,
        key: String,
        keys: [String],
        onCommit: @escaping ([String]) -> Void
    ) -> some View {
        modifier(HomeCardDragModifier(drag: drag, key: key, keys: keys, onCommit: onCommit))
    }
}

/// Standalone view showing reorderable Home limit cards, useful for inspecting and testing
/// `HomeCardDrag` independently of `HomeScreen`.
struct HomeReorderScreen<Model: RemoteModeling>: View {
    let model: Model
    let onBack: (() -> Void)?

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var cardDrag = HomeCardDrag()

    init(model: Model, onBack: (() -> Void)? = nil) {
        self.model = model
        self.onBack = onBack
    }

    var body: some View {
        let palette = TokenPalette.resolve(colorScheme)
        let state = model.state
        let entries = HomeLimitCardEntry.entries(from: state.snapshot, layout: state.limitLayout)
        let homeKeys = entries.map(\.key)
        let byKey = Dictionary(uniqueKeysWithValues: entries.map { ($0.key, $0) })
        let displayedKeys = cardDrag.displayed(homeKeys)
        let displayedEntries = displayedKeys.compactMap { byKey[$0] }

        ScrollView {
            VStack(alignment: .leading, spacing: TokenSpacing.lg) {
                PageHeader(
                    title: String(localized: "limit_providers_title"),
                    onBack: onBack.map { back in { back() } }
                ) {
                    Text("limit_providers_note")
                        .tokenFont(.bodySmall)
                        .foregroundStyle(palette.onSurfaceVariant)
                }

                if displayedEntries.isEmpty {
                    let nothingChosen = !(state.snapshot?.providers.isEmpty ?? true)
                    Text(nothingChosen ? "limits_all_hidden" : "empty_limits")
                        .tokenFont(.bodyMedium)
                        .foregroundStyle(palette.onSurfaceVariant)
                } else {
                    VStack(spacing: TokenSpacing.lg) {
                        ForEach(displayedEntries) { entry in
                            HomeLimitCard(entry: entry)
                                .homeCardDrag(
                                    drag: cardDrag,
                                    key: entry.key,
                                    keys: homeKeys
                                ) { reordered in
                                    model.reorderHome(keys: reordered)
                                }
                                .accessibilityHomeReorderActions(
                                    entry: entry,
                                    keys: homeKeys
                                ) { reordered in
                                    model.reorderHome(keys: reordered)
                                }
                        }
                    }
                    .homeCardReorderContainer(drag: cardDrag)
                    .animation(
                        Motion.spring(reduceMotion: reduceMotion),
                        value: displayedKeys
                    )
                }

                if state.limitLayout.customOrder && !displayedEntries.isEmpty {
                    QuietAction(label: String(localized: "limit_providers_reset")) {
                        model.resetProviderOrder()
                    }
                }
            }
            .padding(.horizontal, TokenSpacing.pageHorizontal)
            .padding(.top, TokenSpacing.pageTop)
            .padding(.bottom, TokenSpacing.pageBottom)
        }
        .scrollDisabled(cardDrag.draggingKey != nil)
    }
}

/// Resolved provider + visible windows pair rendered as a single card on Home.
struct HomeLimitCardEntry: Identifiable, Hashable {
    let key: String
    let provider: LimitProvider
    let windows: [LimitWindow]

    var id: String { key }

    static func entries(from snapshot: StatsSnapshot?, layout: LimitLayout) -> [HomeLimitCardEntry] {
        guard let snapshot else { return [] }
        var order: [String] = []
        var byKey: [String: HomeLimitCardEntry] = [:]
        for provider in snapshot.providers.arranged(layout) {
            let windows = layout.homeWindows(provider)
            guard !windows.isEmpty else { continue }
            let key = provider.layoutKey()
            if byKey[key] == nil {
                order.append(key)
            }
            byKey[key] = HomeLimitCardEntry(key: key, provider: provider, windows: windows)
        }
        return order.compactMap { byKey[$0] }
    }
}

/// Limit provider card displayed on `HomeScreen` and `HomeReorderScreen`.
struct HomeLimitCard: View {
    let entry: HomeLimitCardEntry

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = TokenPalette.resolve(colorScheme)
        GraphitePanel {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .center, spacing: TokenSpacing.md) {
                    Text(verbatim: TokenFormatting.providerName(entry.provider.provider))
                        .tokenFont(.titleMedium)
                        .foregroundStyle(palette.onSurface)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    let plan = entry.provider.planLabel.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !plan.isEmpty {
                        Text(verbatim: plan)
                            .tokenFont(.bodySmall)
                            .foregroundStyle(palette.onSurfaceVariant)
                    }
                }
                ForEach(Array(entry.windows.enumerated()), id: \.offset) { _, window in
                    WindowRow(window: window)
                }
            }
            .padding(TokenSpacing.xl)
        }
    }
}

extension View {
    func accessibilityHomeReorderActions(
        entry: HomeLimitCardEntry,
        keys: [String],
        onCommit: @escaping ([String]) -> Void
    ) -> some View {
        modifier(
            HomeReorderAccessibilityModifier(
                entry: entry,
                keys: keys,
                onCommit: onCommit
            )
        )
    }
}

private struct HomeReorderAccessibilityModifier: ViewModifier {
    let entry: HomeLimitCardEntry
    let keys: [String]
    let onCommit: ([String]) -> Void

    func body(content: Content) -> some View {
        let name = DisplayFormatting.providerLabel(entry.provider)
        let index = keys.firstIndex(of: entry.key)
        let canMoveUp = (index ?? 0) > 0
        let canMoveDown = index.map { $0 + 1 < keys.count } ?? false

        content
            .modifier(
                ConditionalAccessibilityAction(
                    enabled: canMoveUp,
                    label: TokenFormatting.localizedFormat("move_up", name)
                ) {
                    guard let index, index > 0 else { return }
                    var next = keys
                    next.swapAt(index, index - 1)
                    onCommit(next)
                }
            )
            .modifier(
                ConditionalAccessibilityAction(
                    enabled: canMoveDown,
                    label: TokenFormatting.localizedFormat("move_down", name)
                ) {
                    guard let index, index + 1 < keys.count else { return }
                    var next = keys
                    next.swapAt(index, index + 1)
                    onCommit(next)
                }
            )
    }
}

private struct ConditionalAccessibilityAction: ViewModifier {
    let enabled: Bool
    let label: String
    let action: () -> Void

    @ViewBuilder
    func body(content: Content) -> some View {
        if enabled {
            content.accessibilityAction(named: Text(verbatim: label), action)
        } else {
            content
        }
    }
}

#Preview("HomeReorder — Light") {
    TokenMonitorTheme(theme: .light) {
        AppBackdrop {
            HomeReorderScreen(model: PreviewRemoteModel())
        }
    }
}

#Preview("HomeReorder — Dark") {
    TokenMonitorTheme(theme: .dark) {
        AppBackdrop {
            HomeReorderScreen(model: PreviewRemoteModel())
        }
    }
}
