import MoneyCore
import SwiftUI
import WidgetKit

@main
struct MyMoneyWidgets: WidgetBundle {
    var body: some Widget {
        InBankWidget()
        CardDuesWidget()
        BudgetWidget()
        OverviewWidget()
    }
}

struct InBankWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "InBank", provider: GlanceProvider()) { turn in
            GlanceFrame(turn.glance, link: .home) { InBankCard(glance: $0) }
        }
        .configurationDisplayName("In bank")
        .description("The money in your bank accounts, cash and wallets.")
        .supportedFamilies([.systemSmall])
    }
}

struct CardDuesWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "CardDues", provider: GlanceProvider()) { turn in
            GlanceFrame(turn.glance, link: .bills) { CardDuesCard(glance: $0) }
        }
        .configurationDisplayName("Card dues")
        .description("What you owe on your credit cards so far.")
        .supportedFamilies([.systemSmall])
    }
}

struct BudgetWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "Budget", provider: GlanceProvider()) { turn in
            GlanceFrame(turn.glance, link: .budget) { BudgetPart(report: $0.budget) }
        }
        .configurationDisplayName("Budget")
        .description("What is left of this month's budget, and whether to slow down.")
        .supportedFamilies([.systemSmall])
    }
}

struct OverviewWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "Overview", provider: GlanceProvider()) { turn in
            GlanceFrame(turn.glance, link: .home) { OverviewCard(glance: $0) }
        }
        .configurationDisplayName("All in one")
        .description("In bank, card dues and budget together.")
        .supportedFamilies([.systemMedium])
    }
}
