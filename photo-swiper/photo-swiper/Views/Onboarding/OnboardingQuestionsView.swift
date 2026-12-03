import SwiftUI

/// Onboarding's first question, "What's taking up space?": pick any, or "Not sure" on its own (JUN-159).
/// The answers name what the photo access page will look for; they never change the deck.
struct SpaceQuestionView: View {
    @Environment(FeedViewModel.self) private var vm
    let onContinue: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            QuestionTitle(text: OnboardingCopy.spaceQuestion, hint: OnboardingCopy.spaceHint)
                .onboardingEntrance(order: 0)
            VStack(spacing: DS.Spacing.xs) {
                ForEach(SpaceAnswer.allCases) { answer in
                    ChoiceRow(title: answer.title, isSelected: vm.onboardingSpaceAnswers.contains(answer)) {
                        Haptics.answerPicked()
                        withAnimation(DS.Motion.calm) { vm.toggleSpaceAnswer(answer) }
                    }
                    .accessibilityIdentifier("onboarding.space.\(answer.rawValue)")
                }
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
}

/// Onboarding's second question, "What brings you here?" (JUN-159). Tapping an answer picks it and Continue
/// moves on, as on the first question, so a pick can be changed before going on. "Other" also opens a line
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
/// then the space found so far as one big number and a row for each main category, all counting up as the
/// page appears and climbing on as the scan finds more. Continue always works; nobody waits for the scan.
/// The numbers describe the library and never change the deck.
struct YourLibraryView: View {
    @Environment(FeedViewModel.self) private var vm
    let onContinue: () -> Void

    var body: some View {
        let findings = vm.onboardingFindings
        let total = LibraryFindings.totalBytes(findings)
        VStack(alignment: .leading, spacing: 0) {
            Text(OnboardingCopy.libraryHeadline(for: vm.onboardingReason))
                .dsSerif(40, relativeTo: .largeTitle, weight: .medium)
                .foregroundStyle(DS.Palette.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("onboarding.library.title")
                .onboardingEntrance(order: 0)
            VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                // Held in place but hidden until something is found, so the page doesn't jump, and so it
                // never claims a 0 that may not be real.
                CountUpText(value: Double(total), format: { Format.size(Int64($0)) },
                            startDelay: OnboardingEntrance.delay(order: 1))
                    .dsSerif(56, relativeTo: .largeTitle)
                    .foregroundStyle(DS.Palette.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .opacity(total > 0 ? 1 : 0)
                    .accessibilityHidden(total == 0)
                    .accessibilityIdentifier("onboarding.library.total")
                Text(OnboardingCopy.libraryStatus(vm.libraryScanProgress, foundAny: total > 0))
                    .font(.body)
                    .foregroundStyle(DS.Palette.secondary)
                    .contentTransition(.opacity)
                    .accessibilityIdentifier("onboarding.library.status")
            }
            .padding(.top, DS.Spacing.m)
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
        .animation(DS.Motion.calm, value: total > 0)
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

#Preview("Reason, XXL") {
    ReasonQuestionView(onContinue: {})
        .paperBackground()
        .environment(FeedViewModel.mock(startingAt: .onboarding))
        .dynamicTypeSize(.xxLarge)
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
