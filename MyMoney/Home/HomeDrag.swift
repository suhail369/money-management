import MoneyCore
import SwiftUI

/// The card or part of Home that is being dragged, and where everything is on the page.
@MainActor @Observable
final class HomeDrag {
    enum Item: Hashable { case card(HomeCard.ID), part(HomeLayout.Part) }

    struct Lifted {
        let id = UUID()
        let item: Item
        let size: CGSize
        /// From the middle of the card to the finger, so it doesn't jump when it is lifted.
        let grab: CGSize
    }

    /// The page's own coordinates, which stay the same while it scrolls.
    nonisolated static let space = "home"

    private(set) var lifted: Lifted?
    /// The middle of the lifted card on the page.
    private(set) var center = CGPoint.zero
    /// The new order, until the card is let go. Only of the cards or parts it can change places with.
    private(set) var cards: [HomeCard] = []
    private(set) var parts: [HomeLayout.Part] = []
    /// Points to scroll at a time while the finger is near the top or bottom.
    private(set) var scrollStep: CGFloat = 0

    // Not observed, because these change with every bit of scrolling.
    @ObservationIgnored var frames: [Item: CGRect] = [:]
    @ObservationIgnored private var finger = CGPoint.zero
    @ObservationIgnored private var page = CGRect.zero
    /// The part of the screen that Home scrolls in.
    @ObservationIgnored var window = CGRect.zero

    var isDragging: Bool { lifted != nil }

    func onPage(_ screen: CGPoint) -> CGPoint { CGPoint(x: screen.x - page.minX, y: screen.y - page.minY) }

    func lift(_ item: Item, at screen: CGPoint, cards: [HomeCard] = [], parts: [HomeLayout.Part] = []) {
        guard let frame = frames[item] else { return }
        finger = screen
        let point = onPage(screen)
        // The title of a section stands for all of it.
        let size = item.isSection ? CGSize(width: frame.width, height: 52) : frame.size
        center = item.isSection ? CGPoint(x: frame.midX, y: point.y) : CGPoint(x: frame.midX, y: frame.midY)
        (self.cards, self.parts) = (cards, parts)
        withAnimation(.snappy(duration: 0.2)) {
            lifted = Lifted(item: item, size: size, grab: CGSize(width: point.x - center.x, height: point.y - center.y))
        }
    }

    func move(to screen: CGPoint) {
        finger = screen
        follow()
        let edge: CGFloat = 70
        scrollStep = screen.y < window.minY + edge ? -5 : screen.y > window.maxY - edge ? 5 : 0
    }

    /// The page scrolled or grew. A finger that holds still is then over another place.
    func pageMoved(to frame: CGRect) {
        page = frame
        if isDragging { follow() }
    }

    /// Where to scroll to next. Nil at the end.
    var nextOffset: CGFloat? {
        let now = window.minY - page.minY, next = min(max(0, now + scrollStep), max(0, page.height - window.height))
        return abs(next - now) < 0.5 ? nil : next
    }

    /// Lets the card go. `save` keeps the new order, before the card settles in its place.
    func drop(save: () -> Void) {
        guard let lifted else { return }
        scrollStep = 0
        save()
        withAnimation(.snappy(duration: 0.25)) {
            if let frame = frames[lifted.item] { center = CGPoint(x: frame.midX, y: lifted.item.isSection ? frame.minY + lifted.size.height / 2 : frame.midY) }
        } completion: {
            // Another one may be lifted by now.
            guard self.lifted?.id == lifted.id else { return }
            self.lifted = nil
        }
    }

    func cancel() {
        scrollStep = 0
        withAnimation(.snappy) { lifted = nil }
    }

    private func follow() {
        guard let lifted else { return }
        let point = onPage(finger)
        center = CGPoint(x: point.x - lifted.grab.width, y: point.y - lifted.grab.height)
        switch lifted.item {
        case .card(let id): cards = place(id, in: cards, at: point, id: \.id) { .card($0.id) }
        case .part(let part): parts = place(part, in: parts, at: point, id: \.self) { .part($0) }
        }
    }

    private func place<Element, ID: Equatable>(_ id: ID, in all: [Element], at point: CGPoint, id key: (Element) -> ID, item: (Element) -> Item) -> [Element] {
        guard let now = all.firstIndex(where: { key($0) == id }) else { return all }
        let places = all.compactMap { frames[item($0)] }
        guard places.count == all.count else { return all }
        let next = DropPlace.index(of: now, at: point, among: places)
        var order = all
        if next != now { order.insert(order.remove(at: now), at: next) }
        return order
    }
}

extension HomeDrag.Item {
    /// Sections are dragged by their title. The others are one card each.
    var isSection: Bool {
        switch self {
        case .card, .part(.bills), .part(.budget), .part(.regular): false
        case .part: true
        }
    }
}

extension View {
    /// Remembers where this is, for dragging.
    func place(of item: HomeDrag.Item, in drag: HomeDrag) -> some View {
        onGeometryChange(for: CGRect.self) { $0.frame(in: .named(HomeDrag.space)) } action: { drag.frames[item] = $0 }
    }
}

/// Hold for a moment, then drag. From UIKit, because it leaves scrolling and taps alone and says when it was interrupted.
struct HoldAndDrag: UIGestureRecognizerRepresentable {
    enum Phase { case start, move, end, cancel }

    let delay: TimeInterval
    /// Whether there is something to drag here, in screen coordinates.
    let canStart: (CGPoint) -> Bool
    let action: (Phase, CGPoint) -> Void

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var canStart: (CGPoint) -> Bool = { _ in false }

        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool { canStart(recognizer.location(in: nil)) }

        /// Buttons wait until it is clear that nothing is being held, or a card would open instead of being lifted. A quick tap still opens it.
        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool { !(other is UIPanGestureRecognizer) }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let recognizer = UILongPressGestureRecognizer()
        recognizer.delegate = context.coordinator
        return recognizer
    }

    func updateUIGestureRecognizer(_ recognizer: UILongPressGestureRecognizer, context: Context) {
        recognizer.minimumPressDuration = delay
        context.coordinator.canStart = canStart
    }

    func handleUIGestureRecognizerAction(_ recognizer: UILongPressGestureRecognizer, context: Context) {
        let point = recognizer.location(in: nil)
        switch recognizer.state {
        case .began: action(.start, point)
        case .changed: action(.move, point)
        case .ended: action(.end, point)
        case .cancelled, .failed: action(.cancel, point)
        default: break
        }
    }
}
