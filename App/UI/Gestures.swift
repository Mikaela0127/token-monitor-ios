import SwiftUI
import UIKit

/// Long-press-then-drag backed by `UILongPressGestureRecognizer`.
///
/// SwiftUI's `LongPressGesture.sequenced(before: DragGesture)` claims every touch that
/// starts on the view, so a scroll view under it never sees a plain swipe. The UIKit
/// recognizer fails as soon as the finger moves before the press duration, which leaves the
/// swipe to the scroll view, and blocks the scroll view's pan once it has begun.
struct LongPressDragRecognizer: UIGestureRecognizerRepresentable {
    let minimumDuration: TimeInterval
    let coordinateSpace: String
    /// Called once the press is recognised, with the touch location.
    let onBegan: (CGPoint) -> Void
    let onChanged: (CGPoint) -> Void
    /// `true` when the finger lifted normally, `false` when the system cancelled the touch.
    let onEnded: (Bool) -> Void

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let recognizer = UILongPressGestureRecognizer()
        recognizer.minimumPressDuration = minimumDuration
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer: UILongPressGestureRecognizer, context: Context) {
        let location = context.converter.location(in: .named(coordinateSpace))
        switch recognizer.state {
        case .began: onBegan(location)
        case .changed: onChanged(location)
        case .ended: onEnded(true)
        case .cancelled, .failed: onEnded(false)
        default: break
        }
    }
}

/// Pan that starts only at the leading screen edge, for swipe-to-go-back.
private struct EdgePanRecognizer: UIGestureRecognizerRepresentable {
    let leadingEdge: UIRectEdge
    let onChanged: (CGFloat) -> Void
    /// Horizontal translation and velocity at release; `nil` when cancelled.
    let onEnded: ((translation: CGFloat, velocity: CGFloat)?) -> Void

    func makeUIGestureRecognizer(context: Context) -> UIScreenEdgePanGestureRecognizer {
        let recognizer = UIScreenEdgePanGestureRecognizer()
        recognizer.edges = leadingEdge
        return recognizer
    }

    func updateUIGestureRecognizer(_ recognizer: UIScreenEdgePanGestureRecognizer, context: Context) {
        recognizer.edges = leadingEdge
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIScreenEdgePanGestureRecognizer, context: Context) {
        // Translation towards the trailing side is positive in either layout direction.
        let sign: CGFloat = leadingEdge == .right ? -1 : 1
        switch recognizer.state {
        case .began, .changed:
            onChanged((context.converter.translation(in: .global)?.x ?? 0) * sign)
        case .ended:
            onEnded((
                (context.converter.translation(in: .global)?.x ?? 0) * sign,
                (context.converter.velocity(in: .global)?.x ?? 0) * sign
            ))
        case .cancelled, .failed:
            onEnded(nil)
        default:
            break
        }
    }
}

/// Swipe in from the leading edge to go back: the page follows the finger and fades, and
/// `onBack` runs when it is let go far or fast enough. The page should be removed by
/// `onBack`, as it is not moved back afterwards.
private struct EdgeSwipeBack: ViewModifier {
    let onBack: () -> Void

    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dragX: CGFloat = 0
    @State private var width: CGFloat = 390

    func body(content: Content) -> some View {
        let progress = min(1, dragX / max(width, 1))
        content
            .offset(x: layoutDirection == .rightToLeft ? -dragX : dragX)
            .opacity(1 - progress * 0.5)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .gesture(EdgePanRecognizer(
                leadingEdge: layoutDirection == .rightToLeft ? .right : .left,
                onChanged: { dragX = max(0, $0) },
                onEnded: { release in
                    let commit = release.map { $0.translation > width * 0.35 || $0.velocity > 700 } ?? false
                    if commit {
                        withAnimation(Motion.tween(Motion.fadeDuration, reduceMotion: reduceMotion)) {
                            dragX = width
                        } completion: {
                            onBack()
                        }
                    } else {
                        withAnimation(Motion.spring(reduceMotion: reduceMotion)) {
                            dragX = 0
                        }
                    }
                }
            ))
    }
}

extension View {
    /// Adds the iOS swipe-from-the-edge back gesture to a pushed page.
    func edgeSwipeBack(_ onBack: @escaping () -> Void) -> some View {
        modifier(EdgeSwipeBack(onBack: onBack))
    }
}
