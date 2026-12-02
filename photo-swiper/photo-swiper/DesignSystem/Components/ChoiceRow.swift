import SwiftUI

/// One answer to pick: its words on a card, with the same mark and ring as a chosen plan (an ink ring and
/// a filled mark when picked, an outline ring and an empty mark when not). Onboarding's questions.
///
/// A tap, not a `Button`: onboarding pages move with a sideways swipe, and a button would also fire when
/// a swipe starts and ends on the same full-width row. A tap fails once the finger moves.
struct ChoiceRow: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void

    @ScaledMetric(relativeTo: .body) private var mark = DS.Paywall.mark

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: DS.Radius.tile, style: .continuous)
    }

    var body: some View {
        HStack(spacing: DS.Spacing.s) {
            Text(title)
                .font(.body)
                .foregroundStyle(DS.Palette.ink)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: DS.Spacing.xs)
            selectionMark
        }
        .padding(.horizontal, DS.Spacing.m)
        .padding(.vertical, DS.Spacing.s)
        .frame(maxWidth: .infinity, minHeight: DS.Tap.minimum, alignment: .leading)
        .background {
            // The shadow goes on the shape, so the text doesn't get a halo.
            shape.fill(DS.Palette.card).softShadow(raised: isSelected)
        }
        .overlay {
            shape.strokeBorder(isSelected ? DS.Palette.ink : DS.Palette.outline,
                               lineWidth: isSelected ? DS.Paywall.selectedRing : DS.Control.ring)
        }
        .contentShape(shape)
        .onTapGesture(perform: action)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { action() }
    }

    private var selectionMark: some View {
        ZStack {
            Circle()
                .strokeBorder(DS.Palette.secondary, lineWidth: DS.Control.ring)
                .opacity(isSelected ? 0 : 1)
            Circle()
                .fill(DS.Palette.ink)
                .overlay {
                    Image(systemName: "checkmark")
                        .font(.caption2.weight(.heavy))
                        .foregroundStyle(DS.Palette.onInk)
                }
                .scaleEffect(isSelected ? 1 : 0.4)
                .opacity(isSelected ? 1 : 0)
        }
        .frame(width: mark, height: mark)
        .accessibilityHidden(true)
    }
}

/// A single-line field on paper: body text on a card, an outline ring that turns ink while typing.
struct PaperTextField: View {
    let placeholder: String
    @Binding var text: String
    var onSubmit: () -> Void = {}

    @FocusState private var isFocused: Bool

    var body: some View {
        TextField(placeholder, text: $text)
            .font(.body)
            .foregroundStyle(DS.Palette.ink)
            .tint(DS.Palette.ink)
            .submitLabel(.done)
            .onSubmit(onSubmit)
            .focused($isFocused)
            .padding(.horizontal, DS.Spacing.m)
            .frame(minHeight: DS.Tap.minimum + DS.Spacing.xs)
            .background(DS.Palette.card, in: RoundedRectangle(cornerRadius: DS.Radius.tile, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: DS.Radius.tile, style: .continuous)
                    .strokeBorder(isFocused ? DS.Palette.ink : DS.Palette.outline, lineWidth: DS.Control.ring)
            }
    }
}

#if DEBUG
#Preview {
    @Previewable @State var text = ""
    VStack(spacing: DS.Spacing.s) {
        ChoiceRow(title: "Screenshots", isSelected: true) {}
        ChoiceRow(title: "Duplicates & similar shots", isSelected: false) {}
        PaperTextField(placeholder: "Tell us in a few words", text: $text)
    }
    .padding()
    .paperBackground()
}
#endif
