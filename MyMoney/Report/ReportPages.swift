import MoneyCore
import MoneyStorage
import SwiftUI

/// A report spread over white A4 pages.
@MainActor
struct ReportPages {
    static let size = CGSize(width: 595, height: 842)
    private static let margin: CGFloat = 40, width: CGFloat = 515, height: CGFloat = 750
    private static let rowHeight: CGFloat = 19

    private struct Section {
        /// Its height, and how it looks where the section begins and where it goes on.
        let heading: (height: CGFloat, view: (_ isContinued: Bool) -> AnyView)
        var lines: [ReportBlock] = []
        var gap: CGFloat = 22
        var startsPage = false
        var staysWhole = false

        var shape: PageSection {
            PageSection(heading: heading.height, lines: lines.map { $0.height }, gap: gap, startsPage: startsPage, staysWhole: staysWhole)
        }
    }

    /// Such as `MyMoney report, November 2026`.
    let title: String
    private let made: String
    private let sections: [Section]
    private let pages: [[PageSection.Piece]]

    var count: Int { pages.count }

    init(_ report: Report, store: MoneyStore) {
        title = "MyMoney report, \(report.period.title)"
        made = "Made on \(report.day.date().formatted(.dateTime.day().month(.wide).year()))"
        sections = Self.summary(report, store) + Self.entries(report, store) + Self.balances(report)
        pages = PageSection.pages(sections.map(\.shape), height: Self.height)
    }

    /// Counted from 0.
    func page(_ number: Int) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(pages[number].enumerated()), id: \.offset) { index, piece in
                switch piece {
                case .heading(let section, let isContinued):
                    sections[section].heading.view(isContinued).frame(width: Self.width, height: sections[section].heading.height, alignment: .topLeading)
                        .padding(.top, index == 0 ? 0 : sections[section].gap)
                case .line(let section, let line):
                    let block = sections[section].lines[line]
                    block.view().frame(width: Self.width, height: block.height, alignment: .topLeading)
                }
            }
            Spacer(minLength: 0)
            HStack {
                Text(number == count - 1 ? "\(title). \(made)." : title)
                Spacer()
                Text("Page \(number + 1) of \(count)")
            }
            .reportText(.small, .textSecondary)
        }
        .padding(.horizontal, Self.margin)
        .padding(.top, Self.margin)
        .padding(.bottom, 24)
        .frame(width: Self.size.width, height: Self.size.height)
        .background(Color.appBackground)
        // Paper is white, also when the iPhone is dark.
        .environment(\.colorScheme, .light)
    }

    // MARK: Summary

    private static func summary(_ report: Report, _ store: MoneyStore) -> [Section] {
        var first = Section(heading: (report.upTo == nil ? 56 : 72, { _ in
            AnyView(VStack(alignment: .leading, spacing: 2) {
                Text("MyMoney report").reportText(.strong, .accent)
                Text(report.period.title).reportText(.title).lineLimit(1).minimumScaleFactor(0.6)
                if let day = report.upTo { Text("So far, up to \(day.shortDate)").reportText(.body, .textSecondary) }
            })
        }))
        first.lines.append(ReportBlock(60) {
            ReportFigures(figures: [("Spent", report.spent, .textPrimary), ("Income", report.received, .income), ("Left over", report.leftOver, .textPrimary)])
        })
        if let budget = report.budget, let percent = report.budgetPercent {
            first.lines.append(ReportBlock(40) { ReportBudget(budget: budget, spent: report.spent, percent: percent).padding(.top, 8) })
        }
        if report.leavesOutFamily {
            first.lines.append(ReportBlock(20) { Text("Family accounts aren't part of this report.").reportText(.small, .textSecondary).padding(.top, 8) })
        }

        var spending = section("Where it went")
        if report.spending.isEmpty {
            spending.lines = [text("Nothing was spent in this time.")]
        } else {
            let ringWidth: CGFloat = 150, legendWidth = width - ringWidth - 24
            let legend = report.spending.prefix(Color.chart.count).enumerated().map { index, line in
                category(line, store, color: line.share == nil ? .clear : Color.chart[index], width: legendWidth, least: 24)
            }
            let parts = report.spending.compactMap(\.share), rest = parts.dropFirst(Color.chart.count).reduce(0, +)
            spending.lines = [ReportBlock(max(legend.map(\.height).reduce(0, +), ringWidth) + 8) {
                HStack(spacing: 24) {
                    SplitRing(slices: Array(zip(parts, Color.chart)) + (rest > 0 ? [(rest, .chartRest)] : []), diameter: ringWidth, width: 20) {
                        VStack(spacing: 1) {
                            Text("Spent").reportText(.small, .textSecondary)
                            ReportAmount(text: report.spent.formatted(), style: .heading)
                        }
                    }
                    VStack(spacing: 0) { ForEach(legend.indices, id: \.self) { legend[$0].view().frame(height: legend[$0].height) } }
                }
                .frame(maxHeight: .infinity)
            }] + report.spending.dropFirst(Color.chart.count).map { category($0, store, color: $0.share == nil ? .clear : .chartRest, width: width) }
        }

        var others: [Section] = []
        if !report.columns.isEmpty {
            let title = if case .week = report.period { "Each week" } else { "Each month" }
            others.append(section(title, [ReportBlock(110) { ReportColumns(columns: report.columns, chosen: report.period) }]))
        }
        if let paid = report.paid, report.spent != .zero {
            others.append(section("Paid from", [row("Banks and cash", value: paid.accounts.formatted()), row("Cards", value: paid.cards.formatted())]))
        }
        if !report.notes.isEmpty {
            others.append(section("Biggest notes", report.notes.map { row($0.name, detail: $0.count == 1 ? "Once" : "\($0.count) times", value: $0.amount.formatted()) }))
        }
        if !report.income.isEmpty { others.append(section("Income", report.income.map { category($0, store, color: .income, width: width) })) }
        return [first, spending] + others
    }

    // MARK: Entries

    private static func entries(_ report: Report, _ store: MoneyStore) -> [Section] {
        guard !report.days.isEmpty else { return [] }
        let all = report.days.flatMap(\.entries)
        let uncounted = [all.contains { $0.kind == .transfer } ? "Transfers are listed but aren't spending, only their fees are." : nil,
                         all.contains(where: \.isEMIPurchase) ? "What was bought on EMI is listed at its price, but only the instalments are spending." : nil].compactMap(\.self)
        let intro = chapter("Every entry", ["\(counted(all.count, "entry", "entries")), newest first."] + uncounted)
        return [intro] + report.days.enumerated().map { index, day in
            Section(heading: (ReportDayHeader.height, { AnyView(ReportDayHeader(day: day, isContinued: $0)) }), lines: day.entries.map { entry in
                let row = ReportEntry(entry, in: store)
                return ReportBlock(row.height) { ReportEntryRow(row: row) }
            }, gap: index == 0 ? 14 : 10)
        }
    }

    // MARK: Balances

    private static func balances(_ report: Report) -> [Section] {
        guard let balances = report.balances else { return [] }
        let amounts = { (lines: [Report.Balances.Line]) in
            lines.map { row($0.name, value: $0.amount?.formatted() ?? "Not set yet", valueColor: $0.amount == nil ? .textSecondary : .textPrimary) }
        }
        var sections = [chapter("Accounts and balances", ["As they are on \(report.day.date().formatted(.dateTime.day().month(.wide).year())), the day this report was made."])]
        if !balances.accounts.isEmpty {
            sections.append(section("In bank", amounts(balances.accounts) + [total(balances.inBank)]))
        }
        if !balances.cards.isEmpty {
            let cards = balances.cards.map { card in
                ReportBlock(max(rowHeight, ReportText.body.height(of: card.name, width: width - 3 * ReportCardRow.columnWidth) + 6)) { ReportCardRow(card: card) }
            }
            var lines = [ReportBlock(14) { ReportCardRow() }] + cards + [total(balances.cardDues)]
            if balances.cards.contains(where: { $0.line.map { $0.emiToCome != .zero } ?? false }) {
                lines.append(text("EMI still to come takes up some of the limit too, but isn't owed yet."))
            }
            sections.append(section("Cards", lines))
        }
        if !balances.others.isEmpty { sections.append(section("Other accounts", amounts(balances.others))) }
        if sections.count == 1 { sections[0].lines = [text("There are no accounts to show.")] }
        return sections
    }

    // MARK: Pieces

    private static func section(_ title: String, _ lines: [ReportBlock] = []) -> Section {
        Section(heading: (24, { isContinued in AnyView(Text(title + (isContinued ? ", continued" : "")).reportText(.heading)) }), lines: lines, staysWhole: lines.count < 12)
    }

    /// Begins on a page of its own.
    private static func chapter(_ title: String, _ texts: [String]) -> Section {
        let heights = texts.map { ReportText.body.height(of: $0, width: width) + 2 }
        return Section(heading: (32 + heights.reduce(0, +), { _ in
            AnyView(VStack(alignment: .leading, spacing: 2) {
                Text(title).reportText(.title).frame(height: 32, alignment: .top)
                ForEach(texts, id: \.self) { Text($0).reportText(.body, .textSecondary) }
            })
        }), startsPage: true)
    }

    private static func category(_ line: Stats.Line, _ store: MoneyStore, color: Color, width: CGFloat, least: CGFloat = rowHeight) -> ReportBlock {
        let name = if case .category(let id) = line.topic, let category = store.categories[id] { category.emojiAndName } else { line.topic.title(in: store) }
        return ReportBlock(max(least, ReportText.body.height(of: name, width: ReportCategoryRow.nameWidth(in: width)) + 6)) {
            ReportCategoryRow(color: color, name: name, line: line)
        }
    }

    private static func row(_ title: String, detail: String = "", value: String, style: ReportText = .body, valueColor: Color = .textPrimary) -> ReportBlock {
        ReportBlock(max(rowHeight, style.height(of: title, width: width - 170) + 6)) {
            ReportRow(title: title, detail: detail, value: value, style: style, valueColor: valueColor)
        }
    }

    private static func total(_ amount: Money) -> ReportBlock {
        ReportBlock(25) {
            VStack(spacing: 0) {
                Color.cardBorder.frame(height: 1).padding(.top, 3)
                ReportRow(title: "Total", value: amount.formatted(), style: .strong)
            }
        }
    }

    private static func text(_ text: String) -> ReportBlock { ReportBlock(rowHeight) { Text(text).reportText(.body, .textSecondary) } }
}
