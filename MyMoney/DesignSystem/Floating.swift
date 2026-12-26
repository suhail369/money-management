import SwiftUI

/// The floating bar of page icons, and the round + button beside it.
struct BottomBar<Page: Hashable>: View {
    struct Item { let page: Page, symbol: String, title: String }

    let items: [Item]
    @Binding var selection: Page
    let onAdd: () -> Void
    let onHoldAdd: () -> Void

    var body: some View {
        HStack {
            HStack(spacing: 2) {
                ForEach(items, id: \.page) { item in
                    Button { selection = item.page } label: {
                        Image(systemName: item.symbol)
                            .font(.system(size: 19, weight: .medium))
                            .foregroundStyle(item.page == selection ? Color.accentText : .textLargeMuted)
                            .frame(width: 50, height: 46)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(item.title)
                    .accessibilityAddTraits(item.page == selection ? .isSelected : [])
                }
            }
            .padding(.horizontal, 6)
            .background(Color.raised, in: Capsule())
            .shadow(color: .black.opacity(0.12), radius: 14, y: 4)
            Spacer()
            AddButton(onTap: onAdd, onHold: onHoldAdd)
        }
        .padding(.horizontal, Metrics.margin)
    }
}

/// Tap to add an expense at once. Hold for the other kinds.
struct AddButton: View {
    let onTap: () -> Void
    let onHold: () -> Void
    @State private var isPressed = false

    var body: some View {
        Image(systemName: "plus")
            .font(.system(size: 22, weight: .semibold))
            .foregroundStyle(Color.onAccent)
            .frame(width: Metrics.addButton, height: Metrics.addButton)
            .background(Color.accent, in: Circle())
            .shadow(color: Color.accent.opacity(0.35), radius: 12, y: 5)
            .scaleEffect(isPressed ? 0.92 : 1)
            .contentShape(Circle())
            .onTapGesture(perform: onTap)
            .onLongPressGesture(minimumDuration: 0.35, perform: onHold) { pressing in
                withAnimation(.snappy(duration: 0.2)) { isPressed = pressing }
            }
            .accessibilityElement()
            .accessibilityLabel("Add")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction(.default, onTap)
            .accessibilityAction(named: "More choices", onHold)
    }
}

/// Short message at the top of the screen, such as "Saved" with Undo.
struct StatusPill: View {
    let message: String
    var isProblem = false
    var actionTitle: String?
    var action: () -> Void = {}

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: isProblem ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                .foregroundStyle(isProblem ? Color.danger : .income).accessibilityHidden(true)
            Text(message).foregroundStyle(Color.textPrimary)
            if let actionTitle {
                Button(action: action) {
                    Text(actionTitle).foregroundStyle(Color.accentText).fixedSize().padding(.horizontal, 8).frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.trailing, -8)
            }
        }
        .textStyle(.label)
        .fontWeight(.medium)
        .padding(.horizontal, 16)
        .frame(minHeight: 44)
        .background(Color.raised, in: Capsule())
        .shadow(color: .black.opacity(0.12), radius: 14, y: 4)
    }
}

extension View {
    /// Rounded sheet that floats over a blurred screen.
    func floatingSheet<Content: View>(isPresented: Binding<Bool>, @ViewBuilder content: @escaping () -> Content) -> some View {
        modifier(FloatingSheet(isPresented: isPresented, sheet: content))
    }
}

private struct FloatingSheet<Sheet: View>: ViewModifier {
    @Binding var isPresented: Bool
    @ViewBuilder let sheet: () -> Sheet
    @Environment(Router.self) private var router: Router?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .blur(radius: isPresented ? 14 : 0)
            .accessibilityHidden(isPresented)
            .overlay {
                if isPresented {
                    Color(light: 0x8A8A8A, dark: 0x000000).opacity(0.45)
                        .ignoresSafeArea()
                        .onTapGesture { isPresented = false }
                        .accessibilityHidden(true)
                        .transition(.opacity)
                }
            }
            .overlay(alignment: .bottom) {
                if isPresented {
                    // Scrolls only when it's too tall, such as a long note in large text.
                    ViewThatFits(in: .vertical) {
                        sheet().padding(20)
                        ScrollView { sheet().padding(20) }
                    }
                        .frame(maxWidth: .infinity)
                        .background(Color(light: 0xFFFFFF, dark: 0x141414),
                                    in: RoundedRectangle(cornerRadius: Metrics.sheetRadius, style: .continuous))
                        .overlay(alignment: .topTrailing) {
                            Button { isPresented = false } label: {
                                Image(systemName: "xmark").font(.system(size: 15, weight: .medium))
                                    .foregroundStyle(Color.textSecondary).frame(width: 44, height: 44)
                            }
                            .accessibilityLabel("Close")
                            .padding(8)
                        }
                        .padding(.horizontal, 10)
                        .padding(.bottom, 4)
                        // Hides the page behind it from VoiceOver, but not while that would hide a message above it, with its Undo.
                        .accessibilityElement(children: .contain)
                        .accessibilityAddTraits(router?.message == nil ? .isModal : [])
                        .accessibilityAction(.escape) { isPresented = false }
                        .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(reduceMotion ? .easeOut(duration: 0.2) : .spring(duration: 0.38, bounce: 0.18), value: isPresented)
    }
}
