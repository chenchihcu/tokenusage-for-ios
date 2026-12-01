import SwiftUI

/// A company badge used as a button, with a 44×44 pt touch target (Apple HIG). The badge stays
/// its own size; negative padding gives the extra space back, so the layout and the look do not
/// change. Found by the UI gate (rule L6): the badges were 32–36 pt targets.
struct BadgeButton: View {
    let provider: DirectProvider
    let base: CGFloat
    let dimmed: Bool
    let label: String
    var selected = false
    let action: () -> Void
    @ScaledMetric(relativeTo: .headline) private var scale: CGFloat = 1

    var body: some View {
        let grow = max(0, (44 - base * scale) / 2)
        Button(action: action) {
            ProviderBadge(id: provider.rawValue, name: provider.name, base: base)
                .opacity(dimmed ? 0.35 : 1)
                .padding(grow)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .padding(-grow)
    }
}
