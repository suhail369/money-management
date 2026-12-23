import MoneyCore
import SwiftUI

struct UnclearFile: Identifiable {
    let id = UUID()
    let file: StatementFile
    let columns: StatementColumns
}

/// "Which column is which?" for a statement with titles the app doesn't know, or got wrong.
struct StatementColumnsForm: View {
    let file: StatementFile
    let onDone: (StatementColumns) throws -> Void
    @State private var columns: StatementColumns
    /// Money out and in have a column each.
    @State private var isSplit: Bool

    init(file: StatementFile, columns: StatementColumns, onDone: @escaping (StatementColumns) throws -> Void) {
        self.file = file
        self.onDone = onDone
        _columns = State(initialValue: columns)
        _isSplit = State(initialValue: columns.amount == nil)
    }

    var body: some View {
        FormSheet(title: "Which column is which?", buttonTitle: "Done", edited: [columns], save: { try onDone(columns) }) {
            sample
            VStack(spacing: 0) {
                row("Date", \.date)
                row("Bank's text", \.text)
                row("Balance", \.balance)
            }
            .card(padding: 14)
            SegmentedPill(options: [true, false], selection: Binding { isSplit } set: { split($0) }) { $0 ? "Out and in apart" : "One amount" }
            VStack(alignment: .leading, spacing: 0) {
                if isSplit {
                    row("Money out", \.out)
                    row("Money in", \.in)
                } else {
                    row("Amount", \.amount)
                    row("Debit or credit", \.sign)
                }
            }
            .card(padding: 14)
            if !isSplit {
                FormField(label: "An amount without a sign is") {
                    SegmentedPill<Bool?>(options: [true, false], selection: $columns.plainIsOut) { $0 == true ? "Money out" : "Money in" }
                }
            }
        }
    }

    private func split(_ isSplit: Bool) {
        self.isSplit = isSplit
        if isSplit { (columns.amount, columns.sign) = (nil, nil) } else { (columns.out, columns.in) = (nil, nil) }
    }

    private func row(_ title: String, _ column: WritableKeyPath<StatementColumns, Int?>) -> some View {
        MenuRow(title: title, options: [nil] + file.titles.indices.map(Optional.some), selection: Binding { columns[keyPath: column] } set: { columns[keyPath: column] = $0 }) { index in
            index.map { file.titles[$0].isEmpty ? "Column \($0 + 1)" : file.titles[$0] } ?? "None"
        }
    }

    /// The first rows as they are in the file.
    private var sample: some View {
        ScrollView(.horizontal) {
            Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 8) {
                GridRow { ForEach(file.titles.indices, id: \.self) { cell(file.titles[$0]).fontWeight(.semibold).foregroundStyle(Color.textPrimary) } }
                ForEach(Array(file.sample.enumerated()), id: \.offset) { _, cells in
                    GridRow { ForEach(file.titles.indices, id: \.self) { cell(cells.indices.contains($0) ? cells[$0] : "").foregroundStyle(Color.textSecondary) } }
                }
            }
            .padding(14)
        }
        .scrollIndicators(.hidden)
        .card(padding: 0)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("The first row of the file")
        .accessibilityValue(firstRow)
    }

    private var firstRow: String {
        zip(file.titles, file.sample.first ?? []).filter { !$1.isEmpty }.map { "\($0): \($1)" }.joined(separator: ", ")
    }

    private func cell(_ text: String) -> some View { Text(text.count > 28 ? "\(text.prefix(27))…" : text).textStyle(.label).lineLimit(1).fixedSize() }
}
