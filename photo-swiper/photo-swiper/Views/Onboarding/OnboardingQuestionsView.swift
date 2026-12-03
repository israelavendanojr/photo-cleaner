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

/// Onboarding's second question, "What brings you here?" (JUN-159). Tapping an answer moves on; "Other"
/// opens a line to type in, and Continue. The typed words stay on the phone and aren't used yet.
struct ReasonQuestionView: View {
    @Environment(FeedViewModel.self) private var vm
    let onContinue: () -> Void

    @State private var isTypingOther = false
    @State private var otherText = ""
    /// Long enough to see the pick land before the page moves on.
    private static let pickPause = Duration.seconds(0.25)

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
            if isTypingOther {
                Button("Continue", action: continueWithOther)
                    .buttonStyle(.pill(.ink))
                    .accessibilityIdentifier("onboarding.reason.continue")
                    .transition(.opacity)
            }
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

    private func pick(_ answer: ReasonAnswer) {
        Haptics.answerPicked()
        if answer == .other {
            withAnimation(DS.Motion.calm) { isTypingOther = true }
            return
        }
        withAnimation(DS.Motion.calm) {
            isTypingOther = false
            vm.answerReason(answer)
        }
        Task {
            try? await Task.sleep(for: Self.pickPause)
            onContinue()
        }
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

/// "Your library", onboarding's step after photo access (JUN-159). Its headline follows why the user came.
struct YourLibraryView: View {
    @Environment(FeedViewModel.self) private var vm
    let onContinue: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(OnboardingCopy.libraryHeadline(for: vm.onboardingReason))
                .dsSerif(40, relativeTo: .largeTitle, weight: .medium)
                .foregroundStyle(DS.Palette.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("onboarding.library.title")
                .onboardingEntrance(order: 0)
            Text(OnboardingCopy.libraryLooking)
                .font(.body)
                .foregroundStyle(DS.Palette.secondary)
                .padding(.top, DS.Spacing.m)
                .onboardingEntrance(order: 1)
        }
        .onboardingLayout(footerOrder: 2) {
            Button("Continue") {
                Haptics.advance()
                onContinue()
            }
            .buttonStyle(.pill(.ink))
            .accessibilityIdentifier("onboarding.library.continue")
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
#endif
