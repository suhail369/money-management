import SwiftUI

/// Colours from the design spec, each with a light and a dark value.
extension Color {
    static let appBackground = Color(light: 0xFFFFFF, dark: 0x000000)
    static let card = Color(light: 0xFDFDFD, dark: 0x141414)
    static let cardBorder = Color(light: 0xEDEDED, dark: 0x262626)
    /// Quiet fill behind segmented controls and neutral icons.
    static let track = Color(light: 0xF3F3F3, dark: 0x1E1E1E)
    /// The selected part of a segmented control, and floating bars.
    static let raised = Color(light: 0xFFFFFF, dark: 0x2A2A2A)
    static let tick = Color(light: 0xD6D6D6, dark: 0x3A3A3A)

    static let textPrimary = Color(light: 0x000000, dark: 0xFFFFFF)
    static let textSecondary = Color(light: 0x767676, dark: 0x8E8E8E)
    /// Paise in big numbers only. Too faint for small text.
    static let textLargeMuted = Color(light: 0x949494, dark: 0x7A7A7A)

    static let accent = Color(light: 0x5227E7, dark: 0x5227E7)
    static let accentText = Color(light: 0x5227E7, dark: 0x9B82FF)
    static let onAccent = Color(light: 0xFFFFFF, dark: 0xFFFFFF)

    static let income = Color(light: 0x2F7D3B, dark: 0x6ABF6E)
    static let danger = Color(light: 0xA32D2D, dark: 0xF09595)
    static let dangerBackground = Color(light: 0xFAE4E3, dark: 0x3A1616)
    static let dangerMark = Color(light: 0xD64545, dark: 0xE86A6A)
    /// Behind white text.
    static let dangerFill = Color(light: 0xC93A3A, dark: 0xC93A3A)
    static let warning = Color(light: 0x854F0B, dark: 0xEFB65A)
    static let warningBackground = Color(light: 0xFBF1DC, dark: 0x33240A)
    static let successBackground = Color(light: 0xE9F5EA, dark: 0x14301A)

    static let saturday = Color(light: 0x2F55D4, dark: 0x9DB2FF)
    static let saturdayBackground = Color(light: 0xE7ECFD, dark: 0x1B2547)

    static let iconBlue = Color(light: 0x5B7CF0, dark: 0x5B7CF0)
    static let iconOrange = Color(light: 0xF0945A, dark: 0xF0945A)
    static let iconViolet = Color(light: 0x8B6BE8, dark: 0x8B6BE8)
    static let iconGreen = Color(light: 0x3F9C50, dark: 0x3F9C50)
    static let iconBlack = Color(light: 0x2A2A2A, dark: 0x3A3A3A)
    static let flame = Color(light: 0xF2711C, dark: 0xFF8A3D)

    init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { UIColor(hex: $0.userInterfaceStyle == .dark ? dark : light) })
    }
}

private extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

enum Metrics {
    static let margin: CGFloat = 24
    static let cardRadius: CGFloat = 20
    static let cardGap: CGFloat = 11
    static let sheetRadius: CGFloat = 32
    static let buttonHeight: CGFloat = 48
    static let addButton: CGFloat = 52
    static let iconTile: CGFloat = 33
    static let rowIcon: CGFloat = 43
    static let rowHeight: CGFloat = 68
}

/// Text styles from the spec. All grow with the iPhone's text-size setting.
enum AppTextStyle {
    case bigNumber, amount, number, title, field, row, body, label, caption

    var size: CGFloat {
        switch self {
        case .bigNumber: 46
        case .amount: 32
        case .number: 24
        case .title, .field: 17
        case .row, .body: 15
        case .label: 13
        case .caption: 12
        }
    }

    var weight: Font.Weight {
        switch self {
        case .bigNumber: .bold
        case .amount, .number, .title: .semibold
        case .field, .row: .medium
        case .body, .label, .caption: .regular
        }
    }

    var relative: Font.TextStyle {
        switch self {
        case .bigNumber: .largeTitle
        case .amount: .title
        case .number: .title2
        case .title: .headline
        case .field: .body
        case .row, .body: .subheadline
        case .label: .footnote
        case .caption: .caption
        }
    }

    var tracking: CGFloat {
        switch self {
        case .bigNumber: -1.4
        case .amount: -0.8
        case .number: -0.5
        default: 0
        }
    }
}

private struct AppTextStyleModifier: ViewModifier {
    let style: AppTextStyle
    @ScaledMetric private var size: CGFloat

    init(style: AppTextStyle) {
        self.style = style
        _size = ScaledMetric(wrappedValue: style.size, relativeTo: style.relative)
    }

    func body(content: Content) -> some View {
        content.font(.system(size: size, weight: style.weight).monospacedDigit()).tracking(style.tracking)
    }
}

extension View {
    func textStyle(_ style: AppTextStyle) -> some View { modifier(AppTextStyleModifier(style: style)) }

    /// Outlined card. Dashed when it stands for something not set up yet.
    func card(dashed: Bool = false, padding: CGFloat = 16) -> some View {
        let shape = RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous)
        return self.padding(padding)
            .background(dashed ? Color.clear : Color.card, in: shape)
            .overlay(shape.strokeBorder(Color.cardBorder, style: StrokeStyle(lineWidth: 1, dash: dashed ? [5, 4] : [])))
            // Without a background, only the text and icon would take taps.
            .contentShape(shape)
    }
}
