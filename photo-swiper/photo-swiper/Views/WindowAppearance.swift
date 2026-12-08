import SwiftUI
import UIKit

extension View {
    /// Forces the window this view is in to `scheme`, or lets the system decide when it's nil (JUN-153).
    ///
    /// Set on the window rather than with `.preferredColorScheme`, because going back to nil there doesn't
    /// reach sheets that are already up (Settings itself, when the user picks System). The window's
    /// `overrideUserInterfaceStyle` reaches everything it presents at once: sheets, full-screen covers,
    /// alerts and UIKit's own controllers.
    func windowColorScheme(_ scheme: ColorScheme?) -> some View {
        background(WindowAppearance(style: UIUserInterfaceStyle(scheme)).accessibilityHidden(true))
    }
}

private extension UIUserInterfaceStyle {
    init(_ scheme: ColorScheme?) {
        switch scheme {
        case .light: self = .light
        case .dark: self = .dark
        default: self = .unspecified
        }
    }
}

/// An empty view that hands its style to whichever window it lands in.
private struct WindowAppearance: UIViewRepresentable {
    let style: UIUserInterfaceStyle

    func makeUIView(context: Context) -> StyleView {
        let view = StyleView()
        view.isUserInteractionEnabled = false
        view.style = style
        return view
    }

    func updateUIView(_ view: StyleView, context: Context) {
        view.style = style
    }

    final class StyleView: UIView {
        var style: UIUserInterfaceStyle = .unspecified {
            didSet { apply() }
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            apply()
        }

        private func apply() {
            guard let window, window.overrideUserInterfaceStyle != style else { return }
            window.overrideUserInterfaceStyle = style
        }
    }
}
