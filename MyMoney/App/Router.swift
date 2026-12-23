import MoneyCore
import Observation
import SwiftUI

enum Page: Hashable {
    case account(UUID)
    case creditLine(CreditLine.ID)
    case arrange
    case categories
    case category(UUID)
    case gallery
}

enum SheetPage: Identifiable, Hashable {
    case account(Account?)
    case limitGroup(LimitGroup)
    case confirm(Checkpoint.Target)
    case payBill(cardID: UUID?)
    case category(MoneyCategory, isNew: Bool)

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

    /// Runs a change that has no form to show a problem in, and says what went wrong.
    func attempt(_ work: () throws -> Void) {
        do { try work() } catch { say(error.localizedDescription) }
    }
}
