import CoreTransferable
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Developer mode's "Save as defaults" (JUN-128): every value of the free limits, feature availability,
/// Top Categories and compression panels, as tuned, exported as `ShippedDefaults.json` through the share
/// sheet or the clipboard. `make import-defaults` checks it and makes it the next build's defaults.
/// Nothing leaves the phone except through the share sheet or the clipboard the user picks.
struct SaveDefaultsPanel: View {
    @Environment(FeedViewModel.self) private var vm
    @State private var didCopy = false

    var body: some View {
        SettingsSection("Save as defaults") {
            ShareLink(item: ShippedDefaultsFile(data: vm.admin.shippedDefaultsExport()),
                      preview: SharePreview(ShippedDefaultsFile.name)) {
                SettingsLabel(icon: "square.and.arrow.up", title: "Share ShippedDefaults.json",
                              detail: "Every value above, changed or not. Import it with make import-defaults.")
                    .settingsRowPadding()
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("settings.saveDefaults.share")
            Button {
                UIPasteboard.general.string = String(bytes: vm.admin.shippedDefaultsExport(), encoding: .utf8)
                didCopy = true
                Haptics.confirm()
            } label: {
                SettingsLabel(icon: "doc.on.doc", title: "Copy to clipboard",
                              detail: didCopy ? "Copied." : "Paste on a Mac with Universal Clipboard.")
                    .settingsRowPadding()
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("settings.saveDefaults.copy")
        }
    }
}

/// The export as a file named `ShippedDefaults.json`, written only when the share sheet asks for it.
private struct ShippedDefaultsFile: Transferable {
    static let name = "\(ShippedDefaults.fileName).json"
    let data: Data

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .json) { file in
            let folder = FileManager.default.temporaryDirectory.appending(path: "shipped-defaults", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let url = folder.appending(path: name)
            try file.data.write(to: url, options: .atomic)
            return SentTransferredFile(url)
        }
    }
}

#if DEBUG
#Preview {
    ScrollView {
        SaveDefaultsPanel()
            .padding()
    }
    .paperBackground()
    .environment(FeedViewModel.mock())
}

#Preview("Large text") {
    ScrollView {
        SaveDefaultsPanel()
            .padding()
    }
    .paperBackground()
    .environment(FeedViewModel.mock())
    .dynamicTypeSize(.xxLarge)
}
#endif
