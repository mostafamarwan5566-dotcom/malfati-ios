import SwiftUI
import UIKit

struct PreviewSheet: View {
    let url: URL
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ViewerScreen(url: url)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("تم") { dismiss() }
                    }
                }
        }
    }
}

struct ViewerScreen: View {
    let url: URL

    var body: some View {
        let kind = FileKind.kind(for: url, isDirectory: false)
        Group {
            switch kind.preview {
            case .pdf:
                PDFViewerView(url: url)
            case .image:
                ImageViewerView(url: url)
            case .video:
                VideoPlayerScreen(url: url)
            case .audio:
                AudioPlayerScreen(url: url)
            case .text:
                TextFileView(url: url, monospaced: kind.usesMonospace)
            case .web:
                WebFileView(url: url)
            case .archive:
                ArchiveBrowserScreen(archiveURL: url)
            case .quickLook:
                QuickLookView(url: url)
            }
        }
        .navigationTitle(url.lastPathComponent)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                ShareLink(item: url) {
                    Image(systemName: "square.and.arrow.up")
                }
            }
        }
    }
}

struct ActivityView: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
