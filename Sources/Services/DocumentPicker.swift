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
    private var mode: Mode = .files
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
        delegate.mode = mode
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
        let resolved = mode == .files ? DocumentPicker.unwrapCopiedFiles(urls) : urls
        cleanup()
        // Wait for the system picker dismissal to finish before presenting UI.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            handler?(resolved)
        }
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        cleanup()
    }

    /// With `asCopy: true` some picker configurations hand back a temporary
    /// folder wrapping the single copied file; unwrap it so the file keeps its name.
    private static func unwrapCopiedFiles(_ urls: [URL]) -> [URL] {
        let fm = FileManager.default
        var result: [URL] = []
        for url in urls {
            var isDirectory: ObjCBool = false
            if fm.fileExists(atPath: url.path, isDirectory: &isDirectory), isDirectory.boolValue {
                let children = (try? fm.contentsOfDirectory(
                    at: url,
                    includingPropertiesForKeys: [.isDirectoryKey],
                    options: [.skipsHiddenFiles]
                )) ?? []
                if children.count == 1, let only = children.first {
                    var childIsDirectory: ObjCBool = false
                    if fm.fileExists(atPath: only.path, isDirectory: &childIsDirectory), !childIsDirectory.boolValue {
                        result.append(only)
                        continue
                    }
                }
            }
            result.append(url)
        }
        return result
    }
}
