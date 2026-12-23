import MoneyCore
import MoneyStorage
import PDFKit
import SwiftUI

/// Chooses what goes in a PDF report, and shows it before it goes anywhere.
struct ReportView: View {
    private struct Made: Identifiable { let id = UUID(), file: URL }

    @Environment(MoneyStore.self) private var store
    @AppStorage("reportHasEntries") private var hasEntries = true
    @AppStorage("reportHasBalances") private var hasBalances = false
    /// Nil for the last full month.
    @State private var chosen: Period?
    @State private var making: Task<Void, Never>?
    @State private var progress = ""
    @State private var made: Made?
    @State private var problem: String?

    init(period: Period?) { _chosen = State(initialValue: period) }

    var body: some View {
        let isEmpty = !store.ledger.hasOwnActivity(in: period)
        VStack(spacing: 0) {
            SheetHeader(title: "PDF report")
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(spacing: 8) {
                        PeriodBar(period: periodChoice)
                        SegmentedPill(options: Period.Unit.allCases, selection: Binding { period.unit } set: { chosen = period.changed(to: $0, today: store.today) }) { $0.title }
                        if case .dates(let first, let last) = period { DatesPicker(first: first, last: last) { chosen = $0 } }
                    }
                    Text("It starts with a summary: spent, income, every category and your biggest notes.").textStyle(.body).foregroundStyle(Color.textSecondary)
                    VStack(spacing: 0) {
                        toggle("Every entry", "By day, with note, category and account", isOn: $hasEntries)
                        Color.cardBorder.frame(height: 1).padding(.vertical, 12)
                        toggle("Accounts and balances", "As they are today", isOn: $hasBalances)
                    }
                    .card()
                    Text("The file isn't locked. Anyone who has it can read it.").textStyle(.label).foregroundStyle(Color.textSecondary)
                }
                .padding(.horizontal, Metrics.margin)
                .padding(.vertical, 8)
                .disabled(making != nil)
            }
            .scrollIndicators(.hidden)
            VStack(spacing: 8) {
                if let problem { Text(problem).textStyle(.label).foregroundStyle(Color.danger).multilineTextAlignment(.center) }
                Button(making != nil ? progress : isEmpty ? "No entries in this time" : "Make the report", action: make)
                    .buttonStyle(.pill(making != nil ? .secondary : isEmpty ? .blocked : .primary))
                    .disabled(isEmpty || making != nil)
            }
            .padding(.horizontal, Metrics.margin)
            .padding(.top, 8)
            .padding(.bottom, 6)
        }
        .onChange(of: period) { problem = nil }
        .onDisappear { making?.cancel() }
        .sheet(item: $made) { ReportPreview(file: $0.file).appSheet() }
    }

    private var period: Period {
        if let chosen { return chosen }
        let last = Period.month(store.today.inMonth.previous)
        return store.ledger.hasOwnActivity(in: last) ? last : .month(store.today.inMonth)
    }

    private var periodChoice: Binding<Period> { Binding { period } set: { chosen = $0 } }

    private func toggle(_ title: String, _ detail: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).textStyle(.row).foregroundStyle(Color.textPrimary)
                Text(detail).textStyle(.label).foregroundStyle(Color.textSecondary)
            }
        }
        .tint(.accent)
    }

    private func make() {
        problem = nil
        progress = "Getting it ready…"
        making = Task {
            do {
                let file = try await ReportFile.make(period, from: store, withEntries: hasEntries, withBalances: hasBalances) { progress = "Making page \($0) of \($1)…" }
                made = Made(file: file)
            } catch {
                if !Task.isCancelled { problem = error.localizedDescription }
            }
            making = nil
        }
    }
}

/// The finished report. The app's copy goes when this closes.
private struct ReportPreview: View {
    let file: URL

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: "Your report")
            PDFPages(file: file)
            ShareLink(item: file) { Text("Share, print or save") }
                .buttonStyle(.pill())
                .padding(.horizontal, Metrics.margin)
                .padding(.top, 10)
                .padding(.bottom, 6)
        }
        .onDisappear { SharedFiles.clear() }
    }
}

private struct PDFPages: UIViewRepresentable {
    let file: URL

    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.backgroundColor = UIColor(Color.track)
        view.document = PDFDocument(url: file)
        return view
    }

    func updateUIView(_ view: PDFView, context: Context) {}
}

@MainActor
enum ReportFile {
    struct Problem: LocalizedError { var errorDescription: String? { "The report couldn't be made. Please try again." } }

    /// Says which page it is on, because a year with every entry can have a hundred.
    static func make(_ period: Period, from store: MoneyStore, withEntries: Bool, withBalances: Bool, onPage: (Int, Int) -> Void) async throws -> URL {
        let (ledger, categories, budgets, today) = (store.ledger, store.categories, store.budgets, store.today)
        let report = await Task.detached(priority: .userInitiated) {
            Report(on: period, ledger: ledger, categories: categories, budgets: budgets, today: today, withEntries: withEntries, withBalances: withBalances)
        }.value
        let pages = ReportPages(report, store: store), data = NSMutableData()
        var box = CGRect(origin: .zero, size: ReportPages.size)
        let properties = [kCGPDFContextTitle: pages.title, kCGPDFContextCreator: "MyMoney"] as CFDictionary
        guard let consumer = CGDataConsumer(data: data), let context = CGContext(consumer: consumer, mediaBox: &box, properties) else { throw Problem() }
        for number in 0..<pages.count {
            onPage(number + 1, pages.count)
            // Pages can only be drawn where the screen is too. A short rest lets the screen answer in between.
            try await Task.sleep(for: .milliseconds(1))
            ImageRenderer(content: pages.page(number)).render { _, draw in
                context.beginPDFPage(nil)
                draw(context)
                context.endPDFPage()
            }
        }
        context.closePDF()
        return try SharedFiles.save(data as Data, name: Report.fileName(period))
    }
}
