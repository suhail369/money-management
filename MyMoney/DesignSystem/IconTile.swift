import SwiftUI

/// Coloured icon: a rounded tile on cards, a circle in lists.
struct IconTile: View {
    enum Shape { case tile, round }

    let symbol: String
    var color: Color = .iconBlue
    var shape: Shape = .tile

    var body: some View {
        let side = shape == .tile ? Metrics.iconTile : Metrics.rowIcon
        Image(systemName: symbol)
            .font(.system(size: side * 0.46, weight: .semibold))
            .foregroundStyle(color == .track ? Color.textPrimary : .white)
            .frame(width: side, height: side)
            .background(color, in: RoundedRectangle(cornerRadius: shape == .tile ? 10 : side / 2, style: .continuous))
            .accessibilityHidden(true)
    }
}
