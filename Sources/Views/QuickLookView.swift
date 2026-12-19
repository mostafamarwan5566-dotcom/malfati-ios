import QuickLook
import SwiftUI
import UIKit

struct QuickLookView: UIViewControllerRepresentable {
    let url: URL

    func makeCoordinator() -> Coordinator {
        Coordinator(url: url)
    }

    func makeUIViewController(context: Context) -> UIViewController {
        let host = UIViewController()
        host.view.backgroundColor = .systemBackground
        let preview = QLPreviewController()
        preview.dataSource = context.coordinator
        host.addChild(preview)
        preview.view.translatesAutoresizingMaskIntoConstraints = false
        host.view.addSubview(preview.view)
        NSLayoutConstraint.activate([
            preview.view.leadingAnchor.constraint(equalTo: host.view.leadingAnchor),
            preview.view.trailingAnchor.constraint(equalTo: host.view.trailingAnchor),
            preview.view.topAnchor.constraint(equalTo: host.view.topAnchor),
            preview.view.bottomAnchor.constraint(equalTo: host.view.bottomAnchor),
        ])
        preview.didMove(toParent: host)
        return host
    }

    func updateUIViewController(_ uiViewController: UIViewController, context: Context) {}

    final class Coordinator: NSObject, QLPreviewControllerDataSource {
        let url: URL

        init(url: URL) {
            self.url = url
        }

        func numberOfPreviewItems(in controller: QLPreviewController) -> Int {
            1
        }

        func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem {
            url as NSURL
        }
    }
}
