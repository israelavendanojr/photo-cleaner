import SwiftUI

/// Onboarding's second question, "What's taking up space?", just before photo access: pick any, or "Not sure" on its own (JUN-159).
/// "All of the above" picks the four specific answers at once (JUN-166), and is checked whenever they all are.
/// The answers name what the photo access page, next, will look for; they never change the deck.
struct SpaceQuestionView: View {
    @Environment(FeedViewModel.self) private var vm
    let onContinue: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            QuestionTitle(text: OnboardingCopy.spaceQuestion, hint: OnboardingCopy.spaceHint)
                .onboardingEntrance(order: 0)
            VStack(spacing: DS.Spacing.xs) {
                ForEach(SpaceAnswer.specificAnswers) { answer in
                    answerRow(answer)
                }
                ChoiceRow(title: SpaceAnswer.allTitle, isSelected: SpaceAnswer.isAll(vm.onboardingSpaceAnswers)) {
                    Haptics.answerPicked()
                    withAnimation(DS.Motion.calm) { vm.toggleAllSpaceAnswers() }
                }
                .accessibilityIdentifier("onboarding.space.all")
                answerRow(.notSure)
            }
            .padding(.top, DS.Spacing.l)
            .onboardingEntrance(order: 1)
        }
        .onboardingLayout(footerOrder: 2) {
            Button("Continue") {
                Haptics.advance()
                onContinue()
            }
            .buttonStyle(.pill(.ink))
            .disabled(vm.onboardingSpaceAnswers.isEmpty)
            .accessibilityIdentifier("onboarding.space.continue")
        }
    }

    private func answerRow(_ answer: SpaceAnswer) -> some View {
        ChoiceRow(title: answer.title, isSelected: vm.onboardingSpaceAnswers.contains(answer)) {
            Haptics.answerPicked()
            withAnimation(DS.Motion.calm) { vm.toggleSpaceAnswer(answer) }
        }
        .accessibilityIdentifier("onboarding.space.\(answer.rawValue)")
    }
}

/// Onboarding's first question, "What brings you here?" (JUN-159). Tapping an answer picks it and Continue
/// moves on, as on the second question, so a pick can be changed before going on. "Other" also opens a line
/// to type in. The typed words stay on the phone and aren't used yet.
struct ReasonQuestionView: View {
    @Environment(FeedViewModel.self) private var vm
    let onContinue: () -> Void

    @State private var isTypingOther = false
    @State private var otherText = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            QuestionTitle(text: OnboardingCopy.reasonQuestion, hint: nil)
                .onboardingEntrance(order: 0)
            VStack(spacing: DS.Spacing.xs) {
                ForEach(ReasonAnswer.allCases) { answer in
                    ChoiceRow(title: answer.title, isSelected: isSelected(answer)) { pick(answer) }
                        .accessibilityIdentifier("onboarding.reason.\(answer.rawValue)")
                }
                if isTypingOther {
                    PaperTextField(placeholder: OnboardingCopy.reasonOtherPlaceholder, text: $otherText, onSubmit: continueWithOther)
                        .accessibilityIdentifier("onboarding.reason.otherText")
                        .transition(.opacity)
                }
            }
            .padding(.top, DS.Spacing.l)
            .onboardingEntrance(order: 1)
        }
        .onboardingLayout(footerOrder: 2) {
            Button("Continue", action: continueTapped)
                .buttonStyle(.pill(.ink))
                .disabled(!hasAnswer)
                .accessibilityIdentifier("onboarding.reason.continue")
        }
        .onAppear {
            // Coming back to it, "Other" opens with what was typed.
            if vm.onboardingReason == .other {
                isTypingOther = true
                otherText = vm.onboardingReasonDetail ?? ""
            }
        }
    }

    private func isSelected(_ answer: ReasonAnswer) -> Bool {
        isTypingOther ? answer == .other : vm.onboardingReason == answer
    }

    /// Something is picked, so Continue can go on. "Other" counts as soon as it's tapped; the words are optional.
    private var hasAnswer: Bool {
        isTypingOther || vm.onboardingReason != nil
    }

    private func pick(_ answer: ReasonAnswer) {
        Haptics.answerPicked()
        withAnimation(DS.Motion.calm) {
            if answer == .other {
                isTypingOther = true
            } else {
                isTypingOther = false
                vm.answerReason(answer)
            }
        }
    }

    private func continueTapped() {
        if isTypingOther {
            continueWithOther()
            return
        }
        guard vm.onboardingReason != nil else { return }
        Haptics.advance()
        onContinue()
    }

    private func continueWithOther() {
        Haptics.advance()
        vm.answerReason(.other, detail: otherText)
        onContinue()
    }
}

/// Onboarding's first step after photo access, "Leave your Favorites out?" (JUN-188), shown only when the user
/// has shared some: how many there are, then one toggle, on to start, for the same setting as Settings'
/// "Skip favorites". It's saved as it's flipped, so Continue only moves on. The first deck is dealt as access
/// is granted, so leaving with the other answer deals it again underneath (`setSkipFavorites`). No
/// thumbnails: onboarding's sampled photos mix in recent ones, which mustn't pass for Favorites.
struct FavoritesQuestionView: View {
    @Environment(FeedViewModel.self) private var vm
    let onContinue: () -> Void

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: DS.Radius.tile, style: .continuous)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            QuestionTitle(text: OnboardingCopy.favoritesQuestion, hint: nil)
                .onboardingEntrance(order: 0)
            VStack(alignment: .leading, spacing: DS.Spacing.s) {
                Text(OnboardingCopy.favoritesCount(vm.onboardingFavoriteCount))
                    .font(.body)
                    .foregroundStyle(DS.Palette.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("onboarding.favorites.count")
                Toggle(OnboardingCopy.favoritesToggle, isOn: skipFavorites)
                    .font(.body)
                    .foregroundStyle(DS.Palette.ink)
                    .tint(DS.Palette.ink)
                    .padding(.horizontal, DS.Spacing.m)
                    .padding(.vertical, DS.Spacing.s)
                    .frame(maxWidth: .infinity, minHeight: DS.Tap.minimum, alignment: .leading)
                    .background { shape.fill(DS.Palette.card).softShadow() }
                    .overlay { shape.strokeBorder(DS.Palette.outline, lineWidth: DS.Control.ring) }
                    .accessibilityIdentifier("onboarding.favorites.skip")
                Text(OnboardingCopy.favoritesCaption)
                    .font(.footnote)
                    .foregroundStyle(DS.Palette.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, DS.Spacing.l)
            .onboardingEntrance(order: 1)
        }
        .onboardingLayout(footerOrder: 2) {
            Button("Continue") {
                Haptics.advance()
                onContinue()
            }
            .buttonStyle(.pill(.ink))
            .accessibilityIdentifier("onboarding.favorites.continue")
        }
    }

    /// Reads the setting and flips it through the view model's intent. No haptic of our own: the switch
    /// plays the system's, as Settings' does.
    private var skipFavorites: Binding<Bool> {
        Binding(get: { vm.skipFavorites }, set: { vm.setSkipFavorites($0) })
    }
}

/// A question's title, in onboarding's page serif, and an optional line under it.
private struct QuestionTitle: View {
    let text: String
    let hint: String?

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.s) {
            Text(text)
                .dsSerif(40, relativeTo: .largeTitle, weight: .medium)
                .foregroundStyle(DS.Palette.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if let hint {
                Text(hint)
                    .font(.body)
                    .foregroundStyle(DS.Palette.secondary)
            }
        }
    }
}

/// "Your library", onboarding's step after photo access (JUN-159): its headline follows why the user came,
/// then a row for each main category whose size and count count up as the page appears and climb on as
/// the scan finds more. There's no total: the rows overlap (a blurry shot can also be a similar one), so a
/// sum would overstate it. Continue always works; nobody waits for the scan.
/// The numbers describe the library and never change the deck.
struct YourLibraryView: View {
    @Environment(FeedViewModel.self) private var vm
    let onContinue: () -> Void

    var body: some View {
        let findings = vm.onboardingFindings
        let foundAny = findings.contains { if case .found = $0.state { true } else { false } }
        VStack(alignment: .leading, spacing: 0) {
            Text(OnboardingCopy.libraryHeadline(for: vm.onboardingReason))
                .dsSerif(40, relativeTo: .largeTitle, weight: .medium)
                .foregroundStyle(DS.Palette.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("onboarding.library.title")
                .onboardingEntrance(order: 0)
            Text(OnboardingCopy.libraryStatus(vm.libraryScanProgress, foundAny: foundAny))
                .font(.body)
                .foregroundStyle(DS.Palette.secondary)
                .contentTransition(.opacity)
                .padding(.top, DS.Spacing.m)
                .accessibilityIdentifier("onboarding.library.status")
                .onboardingEntrance(order: 1)
            VStack(spacing: 0) {
                ForEach(findings) { finding in
                    Rule()
                    FindingRow(finding: finding)
                }
                Rule()
            }
            .padding(.top, DS.Spacing.l)
            .onboardingEntrance(order: 2)
            if vm.access == .limited {
                Text(OnboardingCopy.libraryLimited)
                    .font(.footnote)
                    .foregroundStyle(DS.Palette.secondary)
                    .padding(.top, DS.Spacing.s)
                    .onboardingEntrance(order: 3)
            }
        }
        .onboardingLayout(footerOrder: 3) {
            Button("Continue") {
                Haptics.advance()
                onContinue()
            }
            .buttonStyle(.pill(.ink))
            .accessibilityIdentifier("onboarding.library.continue")
        }
        .task { await vm.followLibraryScan() }
        .animation(DS.Motion.calm, value: vm.libraryScanProgress)
    }
}

/// One category and what's been found of it: its size, and how many items under that, both counting up
/// (`CountUpText`); "Still looking…" until there's something, or "None found" once the scan is done.
private struct FindingRow: View {
    let finding: LibraryFinding
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: DS.Spacing.s) {
            Text(finding.answer.title)
                .font(.body.weight(.semibold))
                .foregroundStyle(DS.Palette.ink)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: DS.Spacing.xs)
            value
        }
        .padding(.vertical, DS.Spacing.s)
        .frame(minHeight: DS.Tap.minimum)
        .animation(reduceMotion ? nil : DS.Motion.calm, value: finding.state)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("onboarding.library.row.\(finding.answer.rawValue)")
    }

    @ViewBuilder
    private var value: some View {
        switch finding.state {
        case .found(let count, let bytes):
            VStack(alignment: .trailing, spacing: 0) {
                CountUpText(value: Double(bytes), format: { Format.size(Int64($0)) },
                            startDelay: OnboardingEntrance.delay(order: 2))
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(DS.Palette.ink)
                CountUpText(value: Double(count), format: { OnboardingCopy.itemCount(Int($0)) },
                            startDelay: OnboardingEntrance.delay(order: 2))
                    .font(.footnote)
                    .foregroundStyle(DS.Palette.secondary)
            }
            .transition(.opacity)
        case .none:
            Text(OnboardingCopy.rowNone)
                .font(.footnote)
                .foregroundStyle(DS.Palette.secondary)
        case .looking:
            Text(OnboardingCopy.rowLooking)
                .font(.footnote)
                .foregroundStyle(DS.Palette.secondary)
        }
    }
}

#if DEBUG
#Preview("Space") {
    SpaceQuestionView(onContinue: {})
        .paperBackground()
        .environment(FeedViewModel.mock(startingAt: .onboarding))
}

#Preview("Space, XXL") {
    SpaceQuestionView(onContinue: {})
        .paperBackground()
        .environment(FeedViewModel.mock(startingAt: .onboarding))
        .dynamicTypeSize(.xxLarge)
}

#Preview("Reason, XXL") {
    ReasonQuestionView(onContinue: {})
        .paperBackground()
        .environment(FeedViewModel.mock(startingAt: .onboarding))
        .dynamicTypeSize(.xxLarge)
}

#Preview("Favorites") {
    let vm = FeedViewModel.mock(startingAt: .onboarding)
    FavoritesQuestionView(onContinue: {})
        .paperBackground()
        .environment(vm)
        // Into onboarding, then access, so the mock's Favorites are counted.
        .task { await vm.start(); await vm.start() }
}

#Preview("Favorites, XXL") {
    let vm = FeedViewModel.mock(startingAt: .onboarding)
    FavoritesQuestionView(onContinue: {})
        .paperBackground()
        .environment(vm)
        .dynamicTypeSize(.xxLarge)
        .task { await vm.start(); await vm.start() }
}

#Preview("Your library") {
    YourLibraryView(onContinue: {})
        .paperBackground()
        .environment(FeedViewModel.mock(startingAt: .onboarding))
}

#Preview("Your library, XXL") {
    YourLibraryView(onContinue: {})
        .paperBackground()
        .environment(FeedViewModel.mock(startingAt: .onboarding))
        .dynamicTypeSize(.xxLarge)
}
#endif
