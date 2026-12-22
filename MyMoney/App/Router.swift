import MoneyCore
import Observation
import SwiftUI

enum Page: Hashable {
    case account(UUID)
    case creditLine(CreditLine.ID)
    case arrange
    case gallery
}

enum SheetPage: Identifiable, Hashable {
    case account(Account?)
    case limitGroup(LimitGroup)
    case confirm(Checkpoint.Target)
    case payBill(cardID: UUID?)

    var id: Self { self }
}

/// Which page, sheet and message are showing.
@MainActor @Observable
final class Router {
    struct Message: Identifiable {
        let id = UUID()
        let text: String
        var undo: (() -> Void)?
    }

    var path: [Page] = []
    var sheet: SheetPage?
    var message: Message?

    func say(_ text: String, undo: (() -> Void)? = nil) {
        withAnimation(.snappy) { message = Message(text: text, undo: undo) }
    }
}
