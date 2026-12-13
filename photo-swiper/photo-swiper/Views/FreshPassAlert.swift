import SwiftUI

/// The words for "Start a fresh pass" (JUN-198), in one place: Settings and the caught-up screen both offer it,
/// and both ask with the same alert (`freshPassAlert`).
enum FreshPassCopy {
    static let action = "Start a fresh pass"
    static let detail = "Bring back everything you've kept or saved for later."
    static let title = "Start a fresh pass?"
    static let message = "Everything you kept or saved for later comes back into your deck. Your bin, edits and space freed stay as they are. This can't be undone."
    static let confirm = "Start fresh"
}

extension View {
    /// Asks before a fresh pass, then starts it (`FeedViewModel.startFreshPass`). Cancel changes nothing.
    func freshPassAlert(isPresented: Binding<Bool>) -> some View {
        modifier(FreshPassAlert(isPresented: isPresented))
    }
}

private struct FreshPassAlert: ViewModifier {
    @Environment(FeedViewModel.self) private var vm
    @Binding var isPresented: Bool

    func body(content: Content) -> some View {
        content.alert(FreshPassCopy.title, isPresented: $isPresented) {
            // Forgetting decisions can't be undone, so the confirming button reads as destructive.
            Button(FreshPassCopy.confirm, role: .destructive) {
                Task { await vm.startFreshPass() }
            }
            .accessibilityIdentifier("freshPass.confirm")
            Button("Cancel", role: .cancel) {}
                .accessibilityIdentifier("freshPass.cancel")
        } message: {
            Text(FreshPassCopy.message)
        }
    }
}
