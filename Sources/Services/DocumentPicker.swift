import UIKit
import UniformTypeIdentifiers

/// UIKit-backed document picker (files are copied via `asCopy`, folders are
/// returned security-scoped). More reliable than nesting SwiftUI fileImporters.
final class DocumentPicker: NSObject, UIDocumentPickerDelegate {
    enum Mode {
        case files
        case folder
    }

    private var completion: (([URL]) -> Void)?
    private static var activePicker: DocumentPicker?

    static func present(mode: Mode, allowsMultiple: Bool, completion: @escaping ([URL]) -> Void) {
        guard let top = topViewController() else { return }
        let picker: UIDocumentPickerViewController
        switch mode {
        case .files:
            picker = UIDocumentPickerViewController(forOpeningContentTypes: [UTType.data], asCopy: true)
        case .folder:
            picker = UIDocumentPickerViewController(forOpeningContentTypes: [UTType.folder], asCopy: false)
        }
        picker.allowsMultipleSelection = allowsMultiple
        picker.shouldShowFileExtensions = true
        let delegate = DocumentPicker()
        delegate.completion = completion
        picker.delegate = delegate
        activePicker = delegate
        top.present(picker, animated: true)
    }

    static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let windows = scenes.flatMap { $0.windows }
        let window = windows.first(where: { $0.isKeyWindow }) ?? windows.first
        var controller = window?.rootViewController
        while let presented = controller?.presentedViewController {
            controller = presented
        }
        return controller
    }

    private func cleanup() {
        completion = nil
        if DocumentPicker.activePicker === self {
            DocumentPicker.activePicker = nil
        }
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        let handler = completion
        cleanup()
        // Wait for the system picker dismissal to finish before presenting UI.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            handler?(urls)
        }
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        cleanup()
    }
}
