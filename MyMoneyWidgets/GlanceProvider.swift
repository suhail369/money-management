import Foundation
import MoneyCore
import WidgetKit

extension Glance.Turn: @retroactive TimelineEntry {}

/// Reads what the app left for its widgets. Each coming day is in there already, so nothing is worked out here.
struct GlanceProvider: TimelineProvider {
    func placeholder(in context: Context) -> Glance.Turn { Glance.Turn(date: .now, glance: .sample) }

    func getSnapshot(in context: Context, completion: @escaping (Glance.Turn) -> Void) {
        let turn = turns()[0]
        completion(turn.glance == nil && context.isPreview ? placeholder(in: context) : turn)
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<Glance.Turn>) -> Void) {
        let turns = turns()
        // The app asks for a new one after every change. Without figures it also looks again later, because the file can't be read right after the iPhone restarts.
        completion(Timeline(entries: turns, policy: turns.last?.glance == nil ? .after(.now + 3_600) : .atEnd))
    }

    private func turns() -> [Glance.Turn] { Glance.turns(of: GlanceFile.shared?.read() ?? [], from: .now, atMost: 7) }
}

extension Glance {
    /// Invented figures, for the list of widgets while there are no real ones.
    static var sample: Glance {
        let today = Day(.now)
        return Glance(day: today, inBank: Money(rupees: 48_250), cardDues: Money(rupees: 12_400), accountsNotSet: 0, limitsNotSet: 0,
                      budget: BudgetReport(budget: Money(rupees: 40_000), spent: Money(rupees: 40_000 * Int64(today.day) / 40), today: today))
    }
}
