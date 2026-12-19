import PDFKit
import SwiftUI

struct PDFViewerView: View {
    let url: URL
    @State private var pageLabel = ""

    var body: some View {
        Group {
            if let document = PDFDocument(url: url), document.pageCount > 0 {
                PDFKitView(document: document, pageLabel: $pageLabel)
                    .overlay(alignment: .bottom) {
                        if !pageLabel.isEmpty {
                            Text(pageLabel)
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(.ultraThinMaterial, in: Capsule())
                                .padding(.bottom, 12)
                        }
                    }
            } else {
                QuickLookView(url: url)
            }
        }
    }
}

private struct PDFKitView: UIViewRepresentable {
    let document: PDFDocument
    @Binding var pageLabel: String

    func makeCoordinator() -> Coordinator {
        Coordinator(pageLabel: $pageLabel)
    }

    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.document = document
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.displayDirection = .vertical
        view.backgroundColor = .systemBackground
        view.maxScaleFactor = 6
        view.minScaleFactor = 0.25
        context.coordinator.pdfView = view
        NotificationCenter.default.addObserver(
            context.coordinator,
            selector: #selector(Coordinator.pageChanged(_:)),
            name: .PDFViewPageChanged,
            object: view
        )
        context.coordinator.update()
        return view
    }

    func updateUIView(_ uiView: PDFView, context: Context) {}

    static func dismantleUIView(_ uiView: PDFView, coordinator: Coordinator) {
        NotificationCenter.default.removeObserver(coordinator)
    }

    final class Coordinator: NSObject {
        weak var pdfView: PDFView?
        let pageLabel: Binding<String>

        init(pageLabel: Binding<String>) {
            self.pageLabel = pageLabel
        }

        @objc func pageChanged(_ notification: Notification) {
            update()
        }

        func update() {
            guard let pdfView = pdfView, let document = pdfView.document else { return }
            let total = document.pageCount
            guard total > 0 else {
                pageLabel.wrappedValue = ""
                return
            }
            let page = pdfView.currentPage ?? document.page(at: 0)
            guard let current = page else {
                pageLabel.wrappedValue = "1 / \(total)"
                return
            }
            let index = min(max(document.index(for: current) + 1, 1), total)
            pageLabel.wrappedValue = "صفحة \(index) من \(total)"
        }
    }
}
