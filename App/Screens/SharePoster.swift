import Foundation
import SwiftUI
import TokenMonitorCore
import UIKit
import UniformTypeIdentifiers

// MARK: - Poster constants

/// Android renders share posters at 1080×1350 px; logical size is 360×450 pt rendered at @3x.
private enum PosterSpec {
    static let pixelScale: CGFloat = 3
    static let pixelWidth: CGFloat = 1080
    static let pixelHeight: CGFloat = 1350
    static let logicalWidth: CGFloat = pixelWidth / pixelScale
    static let logicalHeight: CGFloat = pixelHeight / pixelScale
    static let inset: CGFloat = 84

    static let ink = Color(hex: 0x1C1F26)
    static let muted = Color(hex: 0x5B626D)
    static let accent = Color(hex: 0x2F8AE6)
    static let accentDeep = Color(hex: 0x1F74E8)
    static let track = Color(hex: 0xE5F3FC)
    static let cost = Color(hex: 0x15A35E)
    static let line = Color(hex: 0x22C07A)
    static let negative = Color(hex: 0xE04560)
    static let hotOrange = Color(hex: 0xFF6A1A)
}

private struct PosterTitles {
    let brand: String
    let usage: String
    let spend: String
    let models: String
    let tools: String
    let trend: String
    let unit: String
    let versus: String
    let unattributed: String

    static func localized() -> PosterTitles {
        PosterTitles(
            brand: String(localized: "poster_brand"),
            usage: String(localized: "poster_kind_tokens"),
            spend: String(localized: "poster_kind_cost"),
            models: String(localized: "poster_kind_models"),
            tools: String(localized: "poster_kind_tools"),
            trend: String(localized: "poster_kind_trend"),
            unit: String(localized: "poster_unit"),
            versus: String(localized: "poster_versus"),
            unattributed: String(localized: "unattributed")
        )
    }
}

private enum TextAlignmentMode {
    case leading
    case center
    case trailing
}

// MARK: - Poster view & renderer

/// Draws one `ShareCard` at the poster's 4:5 logical size (360×450 pt, matching Android's 1080×1350 px at @3x).
struct SharePosterView: View {
    static let logicalWidth: CGFloat = PosterSpec.logicalWidth
    static let logicalHeight: CGFloat = PosterSpec.logicalHeight

    let card: ShareCard
    let periodLabel: String

    init(card: ShareCard, periodLabel: String) {
        self.card = card
        self.periodLabel = periodLabel
    }

    var body: some View {
        let titles = PosterTitles.localized()

        Canvas { context, _ in
            drawBackdrop(context)
            drawMasthead(context, brand: titles.brand, period: periodLabel)
            switch card {
            case .tokens(let tokens):
                drawTokens(context, card: tokens, titles: titles)
            case .cost(let cost):
                drawCost(context, card: cost, titles: titles)
            case .models(let models):
                drawModels(context, rows: models.rows, titles: titles)
            case .tools(let tools):
                drawTools(context, rows: tools.rows, titles: titles)
            case .trend(let trend):
                drawTrend(context, card: trend, title: titles.trend)
            }
        }
        .frame(width: Self.logicalWidth, height: Self.logicalHeight)
    }
}

/// Renders one `ShareCard` into a 1080×1350 px `UIImage` using `ImageRenderer`.
@MainActor
func renderSharePoster(_ card: ShareCard, periodLabel: String) -> UIImage? {
    let renderer = ImageRenderer(
        content: SharePosterView(card: card, periodLabel: periodLabel)
    )
    renderer.scale = PosterSpec.pixelScale
    renderer.proposedSize = ProposedViewSize(
        width: SharePosterView.logicalWidth,
        height: SharePosterView.logicalHeight
    )
    return renderer.uiImage
}

// MARK: - Transferable PNG wrapper

private struct PosterTransferImage: Transferable, Sendable {
    let pngData: Data

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { item in
            item.pngData
        }
    }
}

// MARK: - Share sheet

/// Full-screen poster preview carousel with system share action, ported from Android's `ShareSheet`.
struct ShareSheet: View {
    let cards: [ShareCard]
    let periodLabel: String
    let onDismiss: () -> Void

    @State private var selection = 0
    @State private var renderedImages: [Int: UIImage] = [:]
    @State private var renderedPngs: [Int: Data] = [:]

    init(cards: [ShareCard], periodLabel: String, onDismiss: @escaping () -> Void) {
        self.cards = cards
        self.periodLabel = periodLabel
        self.onDismiss = onDismiss
    }

    private struct RenderKey: Equatable {
        let cards: [ShareCard]
        let periodLabel: String
    }

    private var safeIndex: Int {
        guard !cards.isEmpty else { return 0 }
        return min(max(selection, 0), cards.count - 1)
    }

    private var currentCard: ShareCard? {
        guard cards.indices.contains(safeIndex) else { return nil }
        return cards[safeIndex]
    }

    var body: some View {
        let key = RenderKey(cards: cards, periodLabel: periodLabel)

        ZStack {
            Color.black.opacity(0.42)
                .ignoresSafeArea()

            VStack(spacing: 0) {
                HStack {
                    Spacer()
                    GlassIconButton(
                        systemImage: "xmark",
                        description: String(localized: "close"),
                        onClick: onDismiss
                    )
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)

                TabView(selection: $selection) {
                    ForEach(Array(cards.enumerated()), id: \.offset) { index, card in
                        posterPage(card: card, index: index)
                            .padding(.horizontal, 28)
                            .padding(.top, 8)
                            .padding(.bottom, cards.count > 1 ? 36 : 8)
                            .tag(index)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: cards.count > 1 ? .automatic : .never))
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                if let currentCard {
                    Text(verbatim: Self.kindLabel(currentCard))
                        .font(.system(size: 28, weight: .semibold))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .lineLimit(1)
                        .padding(.top, 16)
                        .padding(.bottom, 18)
                }

                shareActionBar
                    .padding(.horizontal, 24)
                    .padding(.bottom, 20)
            }
        }
        .onChange(of: key, initial: true) { _, _ in
            renderAll()
        }
        .onChange(of: cards.count) { _, newCount in
            if newCount > 0 && selection >= newCount {
                selection = 0
            }
        }
    }

    @ViewBuilder
    private func posterPage(card: ShareCard, index: Int) -> some View {
        let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)
        if let image = renderedImages[index] {
            Image(uiImage: image)
                .resizable()
                .aspectRatio(SharePosterView.logicalWidth / SharePosterView.logicalHeight, contentMode: .fit)
                .clipShape(shape)
                .accessibilityLabel(Text(verbatim: Self.kindLabel(card)))
        } else {
            GeometryReader { proxy in
                let scale = min(
                    proxy.size.width / SharePosterView.logicalWidth,
                    proxy.size.height / SharePosterView.logicalHeight
                )
                SharePosterView(card: card, periodLabel: periodLabel)
                    .scaleEffect(scale)
                    .frame(width: proxy.size.width, height: proxy.size.height)
            }
            .aspectRatio(SharePosterView.logicalWidth / SharePosterView.logicalHeight, contentMode: .fit)
            .clipShape(shape)
            .accessibilityLabel(Text(verbatim: Self.kindLabel(card)))
        }
    }

    @ViewBuilder
    private var shareActionBar: some View {
        if let card = currentCard,
           let image = renderedImages[safeIndex],
           let png = renderedPngs[safeIndex] {
            let label = Self.kindLabel(card)
            let transferItem = PosterTransferImage(pngData: png)
            ShareLink(
                item: transferItem,
                preview: SharePreview(label, image: Image(uiImage: image))
            ) {
                sharePillLabel
            }
            .buttonStyle(PressScaleButtonStyle())
        } else {
            sharePillLabel
                .opacity(0.5)
        }
    }

    private var sharePillLabel: some View {
        HStack(spacing: 8) {
            Image(systemName: TokenIcon.share)
                .font(.system(size: 16, weight: .semibold))
            Text("poster_share")
                .font(.system(size: 18, weight: .semibold))
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .foregroundStyle(PosterSpec.ink)
        .frame(maxWidth: .infinity)
        .frame(height: 50)
        .background(Color.white, in: Capsule())
    }

    @MainActor
    private func renderAll() {
        var images: [Int: UIImage] = [:]
        var pngs: [Int: Data] = [:]
        for (index, card) in cards.enumerated() {
            if let image = renderSharePoster(card, periodLabel: periodLabel) {
                images[index] = image
                if let data = image.pngData() {
                    pngs[index] = data
                }
            }
        }
        renderedImages = images
        renderedPngs = pngs
        if !cards.isEmpty && selection >= cards.count {
            selection = 0
        }
    }

    static func kindLabel(_ card: ShareCard) -> String {
        switch card {
        case .tokens: return String(localized: "poster_kind_tokens")
        case .cost: return String(localized: "poster_kind_cost")
        case .models: return String(localized: "poster_kind_models")
        case .tools: return String(localized: "poster_kind_tools")
        case .trend: return String(localized: "poster_kind_trend")
        }
    }
}

// MARK: - Canvas coordinate helpers

private func pt(_ px: CGFloat) -> CGFloat {
    px / PosterSpec.pixelScale
}

private func pxRect(_ left: CGFloat, _ top: CGFloat, _ right: CGFloat, _ bottom: CGFloat) -> CGRect {
    CGRect(x: pt(left), y: pt(top), width: pt(right - left), height: pt(bottom - top))
}

private let unconstrainedSize = CGSize(
    width: CGFloat.greatestFiniteMagnitude,
    height: CGFloat.greatestFiniteMagnitude
)

private func makeFont(size pxSize: CGFloat, bold: Bool, monospaced: Bool = false) -> Font {
    .system(
        size: pt(pxSize),
        weight: bold ? .bold : .regular,
        design: monospaced ? .monospaced : .default
    )
}

private func resolveText(
    _ context: GraphicsContext,
    _ string: String,
    pxSize: CGFloat,
    color: Color,
    bold: Bool,
    monospaced: Bool = false
) -> GraphicsContext.ResolvedText {
    context.resolve(
        Text(verbatim: string)
            .font(makeFont(size: pxSize, bold: bold, monospaced: monospaced))
            .foregroundStyle(color)
    )
}

@discardableResult
private func drawBaselineText(
    _ context: GraphicsContext,
    _ string: String,
    pxX: CGFloat,
    pxBaseline: CGFloat,
    pxSize: CGFloat,
    color: Color,
    bold: Bool,
    monospaced: Bool = false,
    align: TextAlignmentMode = .leading
) -> (widthPx: CGFloat, topPx: CGFloat) {
    let resolved = resolveText(context, string, pxSize: pxSize, color: color, bold: bold, monospaced: monospaced)
    let measured = resolved.measure(in: unconstrainedSize)
    let firstBaseline = resolved.firstBaseline(in: unconstrainedSize)
    let topPt = pt(pxBaseline) - firstBaseline
    let anchor: UnitPoint = switch align {
    case .leading: .topLeading
    case .center: .top
    case .trailing: .topTrailing
    }
    context.draw(resolved, at: CGPoint(x: pt(pxX), y: topPt), anchor: anchor)
    return (measured.width * PosterSpec.pixelScale, topPt * PosterSpec.pixelScale)
}

private func drawCenteredText(
    _ context: GraphicsContext,
    _ string: String,
    pxX: CGFloat,
    pxCenterY: CGFloat,
    pxSize: CGFloat,
    color: Color,
    bold: Bool,
    monospaced: Bool = false,
    align: TextAlignmentMode = .leading
) {
    let resolved = resolveText(context, string, pxSize: pxSize, color: color, bold: bold, monospaced: monospaced)
    let anchor: UnitPoint = switch align {
    case .leading: .leading
    case .center: .center
    case .trailing: .trailing
    }
    context.draw(resolved, at: CGPoint(x: pt(pxX), y: pt(pxCenterY)), anchor: anchor)
}

private func measureTextPx(
    _ context: GraphicsContext,
    _ string: String,
    pxSize: CGFloat,
    bold: Bool,
    monospaced: Bool = false
) -> CGFloat {
    let resolved = resolveText(context, string, pxSize: pxSize, color: PosterSpec.ink, bold: bold, monospaced: monospaced)
    return resolved.measure(in: unconstrainedSize).width * PosterSpec.pixelScale
}

private func fittedSizePx(
    _ context: GraphicsContext,
    text: String,
    maxWidthPx: CGFloat,
    maxSizePx: CGFloat,
    minSizePx: CGFloat,
    monospaced: Bool = true
) -> CGFloat {
    var size = maxSizePx
    while size > minSizePx && measureTextPx(context, text, pxSize: size, bold: true, monospaced: monospaced) > maxWidthPx {
        size -= 2
    }
    while size > 48 && measureTextPx(context, text, pxSize: size, bold: true, monospaced: monospaced) > maxWidthPx {
        size -= 2
    }
    return size
}

private func ellipsizePx(
    _ context: GraphicsContext,
    text: String,
    maxWidthPx: CGFloat,
    pxSize: CGFloat,
    bold: Bool
) -> String {
    guard maxWidthPx > 0 else { return "" }
    if measureTextPx(context, text, pxSize: pxSize, bold: bold) <= maxWidthPx {
        return text
    }
    let chars = Array(text)
    var low = 0
    var high = chars.count
    var best = "…"
    while low <= high {
        let mid = (low + high) / 2
        let candidate = String(chars.prefix(mid)) + "…"
        if measureTextPx(context, candidate, pxSize: pxSize, bold: bold) <= maxWidthPx {
            best = candidate
            low = mid + 1
        } else {
            high = mid - 1
        }
    }
    return best
}

// MARK: - Backdrop & masthead

private func drawBackdrop(_ context: GraphicsContext) {
    let bounds = CGRect(x: 0, y: 0, width: PosterSpec.logicalWidth, height: PosterSpec.logicalHeight)
    let linear = Gradient(stops: [
        .init(color: Color(hex: 0xF4FAFF), location: 0),
        .init(color: .white, location: 0.42),
        .init(color: Color(hex: 0xF2FBF7), location: 1),
    ])
    context.fill(
        Path(bounds),
        with: .linearGradient(
            linear,
            startPoint: .zero,
            endPoint: CGPoint(x: 0, y: PosterSpec.logicalHeight)
        )
    )

    let topCenter = CGPoint(x: pt(960), y: pt(20))
    let topRadius = pt(560)
    context.fill(
        Path(ellipseIn: CGRect(
            x: topCenter.x - topRadius,
            y: topCenter.y - topRadius,
            width: topRadius * 2,
            height: topRadius * 2
        )),
        with: .radialGradient(
            Gradient(colors: [
                Color(hex: 0xC4E6FF, opacity: 168.0 / 255.0),
                Color(hex: 0xC4E6FF, opacity: 0),
            ]),
            center: topCenter,
            startRadius: 0,
            endRadius: topRadius
        )
    )

    let bottomCenter = CGPoint(x: pt(80), y: pt(1280))
    let bottomRadius = pt(520)
    context.fill(
        Path(ellipseIn: CGRect(
            x: bottomCenter.x - bottomRadius,
            y: bottomCenter.y - bottomRadius,
            width: bottomRadius * 2,
            height: bottomRadius * 2
        )),
        with: .radialGradient(
            Gradient(colors: [
                Color(hex: 0xC6F6E0, opacity: 168.0 / 255.0),
                Color(hex: 0xC6F6E0, opacity: 0),
            ]),
            center: bottomCenter,
            startRadius: 0,
            endRadius: bottomRadius
        )
    )
}

private func drawMasthead(_ context: GraphicsContext, brand: String, period: String) {
    let logoPx: CGFloat = 86
    let topPx: CGFloat = 72
    drawBrandMark(context, rect: pxRect(PosterSpec.inset, topPx, PosterSpec.inset + logoPx, topPx + logoPx))

    let centerY = topPx + logoPx / 2
    drawCenteredText(
        context,
        brand,
        pxX: PosterSpec.inset + logoPx + 22,
        pxCenterY: centerY,
        pxSize: 44,
        color: PosterSpec.ink,
        bold: true,
        align: .leading
    )
    drawCenteredText(
        context,
        period,
        pxX: PosterSpec.pixelWidth - PosterSpec.inset,
        pxCenterY: centerY,
        pxSize: 36,
        color: PosterSpec.muted,
        bold: false,
        align: .trailing
    )
}

/// Simple drawn brand emblem used in place of Android's launcher bitmap asset.
private func drawBrandMark(_ context: GraphicsContext, rect: CGRect) {
    let radius = rect.width * 0.26
    let bg = Path(roundedRect: rect, cornerRadius: radius)
    context.fill(
        bg,
        with: .linearGradient(
            Gradient(colors: [Color(hex: 0x33C2FF), PosterSpec.accentDeep]),
            startPoint: CGPoint(x: rect.minX, y: rect.minY),
            endPoint: CGPoint(x: rect.maxX, y: rect.maxY)
        )
    )
    context.stroke(bg, with: .color(.white.opacity(0.35)), lineWidth: pt(2))

    let inner = rect.insetBy(dx: rect.width * 0.22, dy: rect.height * 0.24)
    let heights: [CGFloat] = [0.46, 0.72, 1.0]
    let gap = inner.width * 0.14
    let barWidth = (inner.width - gap * 2) / 3
    for (index, ratio) in heights.enumerated() {
        let barHeight = inner.height * ratio
        let x = inner.minX + CGFloat(index) * (barWidth + gap)
        let barRect = CGRect(x: x, y: inner.maxY - barHeight, width: barWidth, height: barHeight)
        let barPath = Path(roundedRect: barRect, cornerRadius: barWidth / 2)
        context.fill(barPath, with: .color(.white.opacity(index == 2 ? 1.0 : 0.85)))
    }
}

// MARK: - Card renderers

private func drawTokens(_ context: GraphicsContext, card: ShareCard.Tokens, titles: PosterTitles) {
    let titleMetrics = drawBaselineText(
        context,
        titles.usage,
        pxX: PosterSpec.inset,
        pxBaseline: 300,
        pxSize: 72,
        color: PosterSpec.accent,
        bold: true
    )
    drawSparkle(context, pxCx: PosterSpec.inset + titleMetrics.widthPx + 36, pxCy: 268, pxRadius: 14, color: PosterSpec.accent)

    let number = Format.groupedTokens(card.tokens)
    let size = fittedSizePx(context, text: number, maxWidthPx: PosterSpec.pixelWidth - PosterSpec.inset * 2, maxSizePx: 108, minSizePx: 64)
    let baseline: CGFloat = 470
    let heroMetrics = drawBaselineText(
        context,
        number,
        pxX: PosterSpec.inset,
        pxBaseline: baseline,
        pxSize: size,
        color: PosterSpec.ink,
        bold: true,
        monospaced: true
    )

    let ruleWidth = min(260, heroMetrics.widthPx * 0.34)
    let ruleRect = pxRect(PosterSpec.inset, baseline + 22, PosterSpec.inset + ruleWidth, baseline + 34)
    context.fill(Path(roundedRect: ruleRect, cornerRadius: pt(6)), with: .color(PosterSpec.accent))

    drawBaselineText(
        context,
        titles.unit,
        pxX: PosterSpec.inset,
        pxBaseline: baseline + 96,
        pxSize: 40,
        color: PosterSpec.muted,
        bold: false
    )

    if let change = card.change, change.isFinite {
        drawChange(context, change: change, label: titles.versus, pxX: PosterSpec.inset, pxBaseline: baseline + 176)
    }

    if card.bars.contains(where: { $0.tokens > 0 }) {
        let areaPx = CGRect(x: PosterSpec.inset, y: 860, width: PosterSpec.pixelWidth - PosterSpec.inset * 2, height: 300)
        drawColumns(context, bars: card.bars, areaPx: areaPx, pill: true)
        drawAxis(context, bars: card.bars, axisStart: card.axisStart, axisEnd: card.axisEnd, areaPx: areaPx, pxY: 1236)
    }
}

private func drawCost(_ context: GraphicsContext, card: ShareCard.Cost, titles: PosterTitles) {
    drawBaselineText(
        context,
        titles.spend,
        pxX: PosterSpec.inset,
        pxBaseline: 300,
        pxSize: 72,
        color: PosterSpec.cost,
        bold: true
    )

    let amount = Format.costUsd(card.costUsd)
    let size = fittedSizePx(context, text: amount, maxWidthPx: PosterSpec.pixelWidth - PosterSpec.inset * 2, maxSizePx: 132, minSizePx: 72)
    drawBaselineText(
        context,
        amount,
        pxX: PosterSpec.inset,
        pxBaseline: 500,
        pxSize: size,
        color: PosterSpec.cost,
        bold: true,
        monospaced: true
    )

    if let change = card.change, change.isFinite {
        drawChange(context, change: change, label: titles.versus, pxX: PosterSpec.inset, pxBaseline: 620)
    }

    if card.series.filter({ $0 > 0 }).count >= 2 {
        let sparkArea = CGRect(x: PosterSpec.inset, y: 760, width: PosterSpec.pixelWidth - 300 - PosterSpec.inset, height: 300)
        drawSparkline(context, values: card.series, areaPx: sparkArea)
        drawEnds(context, start: card.start, end: card.end, pxY: 1188)
    }

    drawBill(context, pxCx: PosterSpec.pixelWidth - 190, pxCy: 980)
}

private func drawModels(_ context: GraphicsContext, rows: [ShareRank], titles: PosterTitles) {
    drawBaselineText(
        context,
        titles.models,
        pxX: PosterSpec.inset,
        pxBaseline: 280,
        pxSize: 72,
        color: PosterSpec.accent,
        bold: true
    )
    guard let first = rows.first else { return }

    let cardPx = CGRect(x: 64, y: 340, width: PosterSpec.pixelWidth - 128, height: 320)
    drawPlate(context, rectPx: cardPx, pxRadius: 56)
    drawRankLine(
        context,
        row: first,
        pxLeft: cardPx.minX + 40,
        pxTop: cardPx.minY + 64,
        pxRight: cardPx.maxX - 40,
        emphasize: true,
        isTools: false,
        unattributedLabel: titles.unattributed,
        pxBar: 20
    )

    for (index, row) in rows.dropFirst().enumerated() {
        drawRankLine(
            context,
            row: row,
            pxLeft: PosterSpec.inset,
            pxTop: 720 + CGFloat(index) * 240,
            pxRight: PosterSpec.pixelWidth - PosterSpec.inset,
            emphasize: false,
            isTools: false,
            unattributedLabel: titles.unattributed,
            pxBar: 14
        )
    }
}

private func drawTools(_ context: GraphicsContext, rows: [ShareRank], titles: PosterTitles) {
    drawBaselineText(
        context,
        titles.tools,
        pxX: PosterSpec.inset,
        pxBaseline: 280,
        pxSize: 72,
        color: PosterSpec.ink,
        bold: true
    )
    guard let first = rows.first else { return }

    let cardPx = CGRect(x: 64, y: 340, width: PosterSpec.pixelWidth - 128, height: 360)
    drawPlate(context, rectPx: cardPx, pxRadius: 56)
    drawRankLine(
        context,
        row: first,
        pxLeft: cardPx.minX + 40,
        pxTop: cardPx.minY + 64,
        pxRight: cardPx.maxX - 40,
        emphasize: true,
        isTools: true,
        unattributedLabel: titles.unattributed,
        pxBar: 22
    )

    for (index, row) in rows.dropFirst().enumerated() {
        drawRankLine(
            context,
            row: row,
            pxLeft: PosterSpec.inset,
            pxTop: 760 + CGFloat(index) * 220,
            pxRight: PosterSpec.pixelWidth - PosterSpec.inset,
            emphasize: false,
            isTools: true,
            unattributedLabel: titles.unattributed,
            pxBar: 12
        )
    }
}

private func drawTrend(_ context: GraphicsContext, card: ShareCard.Trend, title: String) {
    drawBaselineText(
        context,
        title,
        pxX: PosterSpec.inset,
        pxBaseline: 320,
        pxSize: 80,
        color: PosterSpec.accent,
        bold: true
    )

    let peak = card.heat?.cells.map(\.tokens).max() ?? card.bars.map(\.tokens).max() ?? 0
    let total = Format.compactTokens(peak)
    let size = fittedSizePx(context, text: total, maxWidthPx: PosterSpec.pixelWidth * 0.42, maxSizePx: 92, minSizePx: 56)
    drawBaselineText(
        context,
        total,
        pxX: PosterSpec.pixelWidth - PosterSpec.inset,
        pxBaseline: 320,
        pxSize: size,
        color: PosterSpec.ink,
        bold: true,
        monospaced: true,
        align: .trailing
    )

    if let heat = card.heat {
        let areaPx = CGRect(x: 48, y: 400, width: PosterSpec.pixelWidth - 96, height: 860)
        drawHeat(context, heat: heat, areaPx: areaPx)
        return
    }

    guard !card.bars.isEmpty else { return }
    let areaPx = CGRect(x: PosterSpec.inset, y: 460, width: PosterSpec.pixelWidth - PosterSpec.inset * 2, height: 680)
    drawColumns(context, bars: card.bars, areaPx: areaPx, pill: false)
    drawAxis(context, bars: card.bars, axisStart: card.axisStart, axisEnd: card.axisEnd, areaPx: areaPx, pxY: 1224)
}

// MARK: - Chart & element helpers

private func drawHeat(_ context: GraphicsContext, heat: ShareHeat, areaPx: CGRect) {
    guard heat.weeks > 0, !heat.cells.isEmpty else { return }
    let weeks = CGFloat(heat.weeks)
    let rows: CGFloat = 7
    let gap: CGFloat = 6
    let labelSpace: CGFloat = 44
    let cell = max(
        min(
            (areaPx.width - gap * (weeks - 1)) / weeks,
            (areaPx.height - labelSpace - gap * (rows - 1)) / rows
        ),
        6
    )
    let gridWidth = weeks * cell + (weeks - 1) * gap
    let gridHeight = rows * cell + (rows - 1) * gap
    let left = areaPx.minX + (areaPx.width - gridWidth) / 2
    let top = areaPx.minY + (areaPx.height - labelSpace - gridHeight) / 2
    let radius = pt(cell * 0.22)

    for item in heat.cells {
        let x = left + CGFloat(item.column) * (cell + gap)
        let y = top + CGFloat(item.row) * (cell + gap)
        let rect = CGRect(x: pt(x), y: pt(y), width: pt(cell), height: pt(cell))
        context.fill(Path(roundedRect: rect, cornerRadius: radius), with: .color(heatFill(level: item.level, mark: item.mark)))
    }

    var lastRight: CGFloat = -1000
    let baseline = top + gridHeight + 22 + 10
    for month in heat.months {
        let x = left + CGFloat(month.column) * (cell + gap)
        let width = measureTextPx(context, month.label, pxSize: 22, bold: false)
        if x < lastRight + 6 { continue }
        drawBaselineText(context, month.label, pxX: x, pxBaseline: baseline, pxSize: 22, color: PosterSpec.muted, bold: false)
        lastRight = x + width
    }
}

private func heatFill(level: Int, mark: ShareMark) -> Color {
    if level <= 0 && mark != .today { return Color(hex: 0xEEF3F8) }
    let index = min(max(level, 0), 4)
    let history: [UInt32] = [0xEEF3F8, 0xC5E6FF, 0x7EBEFF, 0x3B93F5, 0x1F74E8]
    let month: [UInt32] = [0xEEF3F8, 0xB7E7CC, 0x5ED49A, 0x22B573, 0x0E9A5C]
    switch mark {
    case .today: return PosterSpec.hotOrange
    case .month: return Color(hex: month[index])
    case .none: return Color(hex: history[index])
    }
}

private func drawRankLine(
    _ context: GraphicsContext,
    row: ShareRank,
    pxLeft: CGFloat,
    pxTop: CGFloat,
    pxRight: CGFloat,
    emphasize: Bool,
    isTools: Bool,
    unattributedLabel: String,
    pxBar: CGFloat
) {
    let displayName: String = if row.id == unattributedId {
        unattributedLabel
    } else if isTools {
        TokenFormatting.providerName(row.id)
    } else {
        row.id
    }

    let markPx: CGFloat = emphasize ? 92 : 72
    let logoRect = pxRect(pxLeft, pxTop + 16, pxLeft + markPx, pxTop + 16 + markPx)
    drawRankBadge(context, id: row.id, displayName: displayName, rect: logoRect)

    let textLeft = pxLeft + markPx + 28
    let value = Format.compactTokens(row.tokens)
    let valueSize: CGFloat = emphasize ? 52 : 40
    let nameSize: CGFloat = emphasize ? 46 : 40
    let valueWidth = measureTextPx(context, value, pxSize: valueSize, bold: true, monospaced: true)
    let crownRoom: CGFloat = emphasize ? 52 : 0
    let maxNameWidth = max(pxRight - textLeft - valueWidth - 24 - crownRoom, 40)
    let name = ellipsizePx(context, text: displayName, maxWidthPx: maxNameWidth, pxSize: nameSize, bold: true)

    let nameBaseline = pxTop + (emphasize ? 58 : 48)
    let nameMetrics = drawBaselineText(
        context,
        name,
        pxX: textLeft,
        pxBaseline: nameBaseline,
        pxSize: nameSize,
        color: PosterSpec.ink,
        bold: true
    )

    if emphasize {
        drawEmoji(
            context,
            emoji: "👑",
            center: CGPoint(x: pt(textLeft + nameMetrics.widthPx + 20), y: pt(nameMetrics.topPx + 4)),
            size: pt(44),
            degrees: 22
        )
    }

    drawBaselineText(
        context,
        value,
        pxX: pxRight,
        pxBaseline: nameBaseline,
        pxSize: valueSize,
        color: emphasize ? PosterSpec.accent : PosterSpec.muted,
        bold: true,
        monospaced: true,
        align: .trailing
    )

    let barTop = nameBaseline + 28
    drawShareBar(context, rect: pxRect(textLeft, barTop, pxRight, barTop + pxBar), fraction: CGFloat(row.fraction))
}

/// Drawn monogram emblem used in place of Android's bundled SVG vendor marks.
private func drawRankBadge(_ context: GraphicsContext, id: String, displayName: String, rect: CGRect) {
    let radius = rect.width * 0.28
    let path = Path(roundedRect: rect, cornerRadius: radius)

    if id == unattributedId {
        context.fill(path, with: .color(Color(hex: 0xEEF3F8)))
        drawCenteredText(
            context,
            "—",
            pxX: rect.midX * PosterSpec.pixelScale,
            pxCenterY: rect.midY * PosterSpec.pixelScale,
            pxSize: rect.width * PosterSpec.pixelScale * 0.44,
            color: PosterSpec.muted,
            bold: true,
            align: .center
        )
        return
    }

    let tint = vendorTint(for: id)
    context.fill(path, with: .color(tint.opacity(0.14)))
    context.stroke(path, with: .color(tint.opacity(0.24)), lineWidth: pt(2))

    let initial = displayName.first(where: { $0.isLetter || $0.isNumber }).map { String($0).uppercased() } ?? "•"
    drawCenteredText(
        context,
        initial,
        pxX: rect.midX * PosterSpec.pixelScale,
        pxCenterY: rect.midY * PosterSpec.pixelScale,
        pxSize: rect.width * PosterSpec.pixelScale * 0.46,
        color: tint,
        bold: true,
        align: .center
    )
}

private func vendorTint(for id: String) -> Color {
    let lower = id.lowercased()
    if lower.contains("claude") || lower.contains("anthropic") || lower.contains("sonnet") || lower.contains("opus") || lower.contains("haiku") {
        return Color(hex: 0xD97757)
    }
    if lower.contains("gpt") || lower.contains("openai") || lower.contains("codex") || lower.contains("chatgpt") {
        return Color(hex: 0x1C1F26)
    }
    if lower.contains("gemini") || lower.contains("gemma") || lower.contains("google") {
        return Color(hex: 0x2F8AE6)
    }
    if lower.contains("cursor") {
        return Color(hex: 0x4F46E5)
    }
    if lower.contains("deepseek") {
        return Color(hex: 0x2563EB)
    }
    if lower.contains("qwen") || lower.contains("qwq") {
        return Color(hex: 0x6D28D9)
    }
    if lower.contains("kimi") || lower.contains("moonshot") {
        return Color(hex: 0x0F766E)
    }
    if lower.contains("grok") || lower.contains("xai") {
        return Color(hex: 0x27272A)
    }
    if lower.contains("mistral") || lower.contains("codestral") {
        return Color(hex: 0xEA580C)
    }
    if lower.contains("llama") || lower.contains("meta") {
        return Color(hex: 0x1D4ED8)
    }
    return PosterSpec.accent
}

private struct BarLayout {
    let slot: CGFloat
    let gap: CGFloat
    let left: CGFloat
}

private func barLayout(count: Int, areaPx: CGRect) -> BarLayout {
    let n = CGFloat(max(count, 1))
    let gap: CGFloat = count > 8 ? 16 : 24
    let natural = (areaPx.width - gap * (n - 1)) / n
    let slot = count > 8 ? natural : min(natural, 96)
    let group = n * slot + gap * (n - 1)
    return BarLayout(slot: slot, gap: gap, left: areaPx.minX + (areaPx.width - group) / 2)
}

private func drawAxis(
    _ context: GraphicsContext,
    bars: [ShareBar],
    axisStart: String,
    axisEnd: String,
    areaPx: CGRect,
    pxY: CGFloat
) {
    guard !bars.isEmpty else { return }
    if bars.count > 8 {
        let start = axisStart.isEmpty ? (bars.first?.label ?? "") : axisStart
        let end = axisEnd.isEmpty ? (bars.last?.label ?? "") : axisEnd
        drawEnds(context, start: start, end: end, pxY: pxY)
        return
    }

    let layout = barLayout(count: bars.count, areaPx: areaPx)
    var left = layout.left
    for bar in bars {
        let parts = bar.label.components(separatedBy: "–")
        let center = left + layout.slot / 2
        if parts.count == 2 {
            drawBaselineText(context, parts[0], pxX: center, pxBaseline: pxY, pxSize: 22, color: PosterSpec.muted, bold: false, align: .center)
            drawBaselineText(context, parts[1], pxX: center, pxBaseline: pxY + 28, pxSize: 22, color: PosterSpec.muted, bold: false, align: .center)
        } else {
            var size: CGFloat = 22
            while size > 16 && measureTextPx(context, bar.label, pxSize: size, bold: false) > layout.slot + 8 {
                size -= 1
            }
            drawBaselineText(context, bar.label, pxX: center, pxBaseline: pxY, pxSize: size, color: PosterSpec.muted, bold: false, align: .center)
        }
        left += layout.slot + layout.gap
    }
}

private func drawColumns(_ context: GraphicsContext, bars: [ShareBar], areaPx: CGRect, pill: Bool) {
    guard !bars.isEmpty else { return }
    let layout = barLayout(count: bars.count, areaPx: areaPx)
    let slot = layout.slot
    var left = layout.left

    var peakIndex = 0
    var peakTokens = bars[0].tokens
    for (index, bar) in bars.enumerated() where bar.tokens > peakTokens {
        peakTokens = bar.tokens
        peakIndex = index
    }
    let peak = max(peakTokens, 1)
    var peakCenter = left + slot / 2

    for (index, bar) in bars.enumerated() {
        if bar.tokens > 0 {
            let heightPx = max(areaPx.height * CGFloat(bar.tokens) / CGFloat(peak), min(slot, 48))
            let rect = pxRect(left, areaPx.maxY - heightPx, left + slot, areaPx.maxY)
            let hot = pill && index == peakIndex
            let path = columnPath(rect)

            if hot {
                context.drawLayer { layer in
                    layer.addFilter(.blur(radius: pt(16)))
                    layer.fill(path, with: .color(Color(hex: 0xFF7A2A, opacity: 102.0 / 255.0)))
                }
            }

            let topColor: Color
            let bottomColor: Color
            if hot {
                topColor = Color(hex: 0xFFC14D)
                bottomColor = Color(hex: 0xFF5C1A)
            } else if index == peakIndex {
                topColor = Color(hex: 0x8ED0FF)
                bottomColor = PosterSpec.accentDeep
            } else {
                topColor = Color(hex: 0xC4E7FF)
                bottomColor = Color(hex: 0x7EBEFF)
            }

            context.fill(
                path,
                with: .linearGradient(
                    Gradient(colors: [topColor, bottomColor]),
                    startPoint: CGPoint(x: rect.minX, y: rect.minY),
                    endPoint: CGPoint(x: rect.minX, y: rect.maxY)
                )
            )
        }
        if index == peakIndex {
            peakCenter = left + slot / 2
        }
        left += slot + layout.gap
    }

    guard pill, bars[peakIndex].tokens > 0 else { return }
    let value = Format.compactTokens(bars[peakIndex].tokens)
    let emojiPx: CGFloat = 34
    let valueWidth = measureTextPx(context, value, pxSize: 28, bold: true)
    let pillWidth = emojiPx + valueWidth + 48
    let pillHeight: CGFloat = 58
    let center = min(max(peakCenter, areaPx.minX + pillWidth / 2), areaPx.maxX - pillWidth / 2)
    let rect = pxRect(center - pillWidth / 2, areaPx.minY - pillHeight - 12, center + pillWidth / 2, areaPx.minY - 12)
    let pillPath = Path(roundedRect: rect, cornerRadius: rect.height / 2)

    context.drawLayer { layer in
        layer.addFilter(.shadow(color: Color(hex: 0xFF6A1A, opacity: 102.0 / 255.0), radius: pt(16), x: 0, y: pt(6)))
        layer.fill(pillPath, with: .color(PosterSpec.hotOrange))
    }

    drawEmoji(
        context,
        emoji: "🔥",
        center: CGPoint(x: rect.minX + pt(16 + emojiPx / 2), y: rect.midY),
        size: pt(emojiPx),
        degrees: 0
    )
    drawCenteredText(
        context,
        value,
        pxX: (rect.minX * PosterSpec.pixelScale) + 24 + emojiPx,
        pxCenterY: rect.midY * PosterSpec.pixelScale,
        pxSize: 28,
        color: .white,
        bold: true,
        align: .leading
    )
}

private func columnPath(_ rect: CGRect) -> Path {
    var path = Path()
    let radius = rect.width / 2
    if rect.height <= rect.width {
        let r = min(rect.width, rect.height) / 2
        path.addRoundedRect(in: rect, cornerSize: CGSize(width: r, height: r))
        return path
    }
    path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
    path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + radius))
    path.addRelativeArc(
        center: CGPoint(x: rect.midX, y: rect.minY + radius),
        radius: radius,
        startAngle: .degrees(180),
        delta: .degrees(180)
    )
    path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
    path.closeSubpath()
    return path
}

private func drawSparkline(_ context: GraphicsContext, values: [Double], areaPx: CGRect) {
    guard values.count >= 2 else { return }
    let finite = values.map { $0.isFinite ? $0 : 0 }
    guard let maxVal = finite.max(), let minVal = finite.min() else { return }
    let span = maxVal - minVal
    guard span > 0 else { return }

    let pad = areaPx.height * 0.14
    let points = finite.enumerated().map { index, value -> CGPoint in
        let x = areaPx.minX + areaPx.width * CGFloat(index) / CGFloat(finite.count - 1)
        let y = areaPx.minY + pad + (areaPx.height - pad * 2) * CGFloat(1 - (value - minVal) / span)
        return CGPoint(x: pt(x), y: pt(y))
    }

    let curve = smoothCurve(points)
    guard let first = points.first, let last = points.last else { return }
    var fill = curve
    fill.addLine(to: CGPoint(x: last.x, y: pt(areaPx.maxY)))
    fill.addLine(to: CGPoint(x: first.x, y: pt(areaPx.maxY)))
    fill.closeSubpath()

    context.fill(
        fill,
        with: .linearGradient(
            Gradient(colors: [
                Color(hex: 0x34E0A0, opacity: 115.0 / 255.0),
                Color(hex: 0x34E0A0, opacity: 0),
            ]),
            startPoint: CGPoint(x: 0, y: pt(areaPx.minY)),
            endPoint: CGPoint(x: 0, y: pt(areaPx.maxY))
        )
    )

    context.stroke(
        curve,
        with: .color(Color(hex: 0x20C97A, opacity: 64.0 / 255.0)),
        style: StrokeStyle(lineWidth: pt(20), lineCap: .round, lineJoin: .round)
    )
    context.stroke(
        curve,
        with: .color(PosterSpec.line),
        style: StrokeStyle(lineWidth: pt(8), lineCap: .round, lineJoin: .round)
    )

    let outerR = pt(11)
    context.fill(
        Path(ellipseIn: CGRect(x: last.x - outerR, y: last.y - outerR, width: outerR * 2, height: outerR * 2)),
        with: .color(.white)
    )
    let innerR = pt(6)
    context.fill(
        Path(ellipseIn: CGRect(x: last.x - innerR, y: last.y - innerR, width: innerR * 2, height: innerR * 2)),
        with: .color(PosterSpec.line)
    )
}

private func smoothCurve(_ points: [CGPoint]) -> Path {
    var path = Path()
    guard let first = points.first else { return path }
    path.move(to: first)
    if points.count < 3 {
        if points.count == 2 {
            path.addLine(to: points[1])
        }
        return path
    }
    for index in 0..<(points.count - 1) {
        let previous = points[max(index - 1, 0)]
        let current = points[index]
        let next = points[index + 1]
        let after = points[min(index + 2, points.count - 1)]
        path.addCurve(
            to: next,
            control1: CGPoint(
                x: current.x + (next.x - previous.x) / 6,
                y: current.y + (next.y - previous.y) / 6
            ),
            control2: CGPoint(
                x: next.x - (after.x - current.x) / 6,
                y: next.y - (after.y - current.y) / 6
            )
        )
    }
    return path
}

private func drawEnds(_ context: GraphicsContext, start: String, end: String, pxY: CGFloat) {
    guard !start.isEmpty || !end.isEmpty else { return }
    drawBaselineText(context, start, pxX: PosterSpec.inset, pxBaseline: pxY, pxSize: 28, color: PosterSpec.muted, bold: false)
    drawBaselineText(
        context,
        end,
        pxX: PosterSpec.pixelWidth - PosterSpec.inset,
        pxBaseline: pxY,
        pxSize: 28,
        color: PosterSpec.muted,
        bold: false,
        align: .trailing
    )
}

private func drawChange(_ context: GraphicsContext, change: Float, label: String, pxX: CGFloat, pxBaseline: CGFloat) {
    let up = change >= 0
    let color = up ? PosterSpec.cost : PosterSpec.negative
    let formatted = String(format: "%+.1f%%", locale: Locale(identifier: "en_US_POSIX"), Double(change) * 100.0)
    let body = "\(up ? "↑" : "↓") \(formatted)"
    let widthPx = measureTextPx(context, body, pxSize: 32, bold: true) + 40
    let pillRect = pxRect(pxX, pxBaseline - 46, pxX + widthPx, pxBaseline + 16)
    context.fill(
        Path(roundedRect: pillRect, cornerRadius: pt(28)),
        with: .color(up ? Color(hex: 0xD9F8EA) : Color(hex: 0xFFE4EA))
    )
    drawBaselineText(context, body, pxX: pxX + 20, pxBaseline: pxBaseline, pxSize: 32, color: color, bold: true)
    drawBaselineText(context, label, pxX: pxX + widthPx + 18, pxBaseline: pxBaseline, pxSize: 32, color: PosterSpec.muted, bold: false)
}

private func drawSparkle(_ context: GraphicsContext, pxCx: CGFloat, pxCy: CGFloat, pxRadius: CGFloat, color: Color) {
    let cx = pt(pxCx)
    let cy = pt(pxCy)
    let r = pt(pxRadius)
    var path = Path()
    path.move(to: CGPoint(x: cx, y: cy - r))
    path.addQuadCurve(to: CGPoint(x: cx + r, y: cy), control: CGPoint(x: cx + r * 0.22, y: cy - r * 0.22))
    path.addQuadCurve(to: CGPoint(x: cx, y: cy + r), control: CGPoint(x: cx + r * 0.22, y: cy + r * 0.22))
    path.addQuadCurve(to: CGPoint(x: cx - r, y: cy), control: CGPoint(x: cx - r * 0.22, y: cy + r * 0.22))
    path.addQuadCurve(to: CGPoint(x: cx, y: cy - r), control: CGPoint(x: cx - r * 0.22, y: cy - r * 0.22))
    path.closeSubpath()
    context.fill(path, with: .color(color))
}

private func drawPlate(_ context: GraphicsContext, rectPx: CGRect, pxRadius: CGFloat) {
    let radius = pt(pxRadius)
    let shadowRect = pxRect(rectPx.minX + 10, rectPx.minY + 18, rectPx.maxX - 10, rectPx.maxY + 8)
    context.drawLayer { layer in
        layer.addFilter(.blur(radius: pt(28)))
        layer.fill(
            Path(roundedRect: shadowRect, cornerRadius: radius),
            with: .color(Color(hex: 0x67B4F0, opacity: 51.0 / 255.0))
        )
    }

    let rect = pxRect(rectPx.minX, rectPx.minY, rectPx.maxX, rectPx.maxY)
    let platePath = Path(roundedRect: rect, cornerRadius: radius)
    context.fill(
        platePath,
        with: .linearGradient(
            Gradient(colors: [.white, Color(hex: 0xF5FAFF)]),
            startPoint: CGPoint(x: rect.minX, y: rect.minY),
            endPoint: CGPoint(x: rect.minX, y: rect.maxY)
        )
    )
    context.stroke(platePath, with: .color(.white.opacity(242.0 / 255.0)), lineWidth: pt(2))
}

private func drawEmoji(
    _ context: GraphicsContext,
    emoji: String,
    center: CGPoint,
    size: CGFloat,
    degrees: Double
) {
    let resolved = context.resolve(Text(verbatim: emoji).font(.system(size: size)))
    context.drawLayer { layer in
        layer.translateBy(x: center.x, y: center.y)
        if degrees != 0 {
            layer.rotate(by: .degrees(degrees))
        }
        layer.draw(resolved, at: .zero, anchor: .center)
    }
}

private func drawBill(_ context: GraphicsContext, pxCx: CGFloat, pxCy: CGFloat) {
    context.drawLayer { layer in
        layer.translateBy(x: pt(pxCx), y: pt(pxCy))
        layer.rotate(by: .degrees(16))

        let shadowRect = CGRect(x: pt(-102), y: pt(-46), width: pt(204), height: pt(108))
        layer.drawLayer { blurLayer in
            blurLayer.addFilter(.blur(radius: pt(20)))
            blurLayer.fill(
                Path(roundedRect: shadowRect, cornerRadius: pt(20)),
                with: .color(Color(hex: 0x20C97A, opacity: 64.0 / 255.0))
            )
        }

        let bodyRect = CGRect(x: pt(-96), y: pt(-52), width: pt(192), height: pt(104))
        layer.fill(
            Path(roundedRect: bodyRect, cornerRadius: pt(20)),
            with: .linearGradient(
                Gradient(colors: [Color(hex: 0xC8F6DE), Color(hex: 0x3DCF8C)]),
                startPoint: CGPoint(x: bodyRect.minX, y: bodyRect.minY),
                endPoint: CGPoint(x: bodyRect.maxX, y: bodyRect.maxY)
            )
        )

        let innerRect = CGRect(x: pt(-74), y: pt(-32), width: pt(148), height: pt(64))
        layer.stroke(
            Path(roundedRect: innerRect, cornerRadius: pt(14)),
            with: .color(.white.opacity(230.0 / 255.0)),
            lineWidth: pt(3)
        )

        let circleR = pt(20)
        layer.fill(
            Path(ellipseIn: CGRect(x: -circleR, y: -circleR, width: circleR * 2, height: circleR * 2)),
            with: .color(.white)
        )

        let mark = layer.resolve(
            Text(verbatim: "$")
                .font(makeFont(size: 28, bold: true))
                .foregroundStyle(PosterSpec.cost)
        )
        layer.draw(mark, at: .zero, anchor: .center)
    }
}

private func drawShareBar(_ context: GraphicsContext, rect: CGRect, fraction: CGFloat) {
    let radius = rect.height / 2
    context.fill(Path(roundedRect: rect, cornerRadius: radius), with: .color(PosterSpec.track))

    let clamped = min(max(fraction, 0), 1)
    let fillWidth = rect.width * clamped
    guard fillWidth > pt(1) else { return }

    let filled = CGRect(x: rect.minX, y: rect.minY, width: fillWidth, height: rect.height)
    let fillRadius = min(filled.width, filled.height) / 2
    context.fill(
        Path(roundedRect: filled, cornerRadius: fillRadius),
        with: .linearGradient(
            Gradient(colors: [Color(hex: 0x8ED0FF), PosterSpec.accentDeep]),
            startPoint: CGPoint(x: filled.minX, y: filled.minY),
            endPoint: CGPoint(x: filled.maxX, y: filled.minY)
        )
    )
}

// MARK: - Previews

private enum SharePosterPreviewSamples {
    static let today = LocalDate(year: 2026, month: 5, day: 18)
    static let cards = shareCards(PreviewData.snapshot, period: .today, today: today)
}

#Preview("ShareSheet — Light") {
    TokenMonitorTheme(theme: .light) {
        AppBackdrop {
            ShareSheet(
                cards: SharePosterPreviewSamples.cards,
                periodLabel: String(localized: "today"),
                onDismiss: {}
            )
        }
    }
}

#Preview("ShareSheet — Dark") {
    TokenMonitorTheme(theme: .dark) {
        AppBackdrop {
            ShareSheet(
                cards: SharePosterPreviewSamples.cards,
                periodLabel: String(localized: "today"),
                onDismiss: {}
            )
        }
    }
}

#Preview("Poster Cards") {
    ScrollView {
        VStack(spacing: 20) {
            ForEach(Array(SharePosterPreviewSamples.cards.enumerated()), id: \.offset) { _, card in
                SharePosterView(card: card, periodLabel: String(localized: "today"))
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .shadow(color: .black.opacity(0.12), radius: 12, y: 6)
            }
        }
        .padding(16)
    }
}
