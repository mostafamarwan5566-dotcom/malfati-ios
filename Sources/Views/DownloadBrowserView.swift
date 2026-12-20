import Combine
import SwiftUI
import UIKit
import WebKit

final class DownloadBrowserController: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate {
    let destinationDirectory: URL
    let webView: WKWebView

    @Published var addressText = "https://www.google.com"
    @Published var currentURLText = ""
    @Published var pageTitle = ""
    @Published var isLoading = false
    @Published var progress: Double = 0
    @Published var canGoBack = false
    @Published var canGoForward = false
    @Published var downloadName: String?
    @Published var downloadProgress: Double = 0
    @Published var statusMessage: String?
    @Published var isDownloading = false

    private let onDownloadFinished: () -> Void
    private var observations: [NSKeyValueObservation] = []
    private var downloadTimer: Timer?
    private var activeDownload: WKDownload?
    private var activeDownloadFilename: String?
    private var didLoadInitial = false
    private var statusClearWork: DispatchWorkItem?

    init(destinationDirectory: URL, onDownloadFinished: @escaping () -> Void) {
        self.destinationDirectory = destinationDirectory
        self.onDownloadFinished = onDownloadFinished
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.allowsInlineMediaPlayback = true
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        config.preferences.javaScriptCanOpenWindowsAutomatically = true
        config.applicationNameForUserAgent = "Version/18.0 Mobile/15E148 Safari/604.1"
        webView = WKWebView(frame: .zero, configuration: config)
        super.init()
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.allowsLinkPreview = true
        observations = [
            webView.observe(\.title, options: [.new]) { [weak self] web, _ in
                let value = web.title ?? ""
                DispatchQueue.main.async { self?.pageTitle = value }
            },
            webView.observe(\.url, options: [.new]) { [weak self] web, _ in
                let value = web.url ?? URL(string: "about:blank")
                DispatchQueue.main.async {
                    let text = value?.absoluteString ?? ""
                    if text != "about:blank" {
                        self?.currentURLText = text
                    }
                }
            },
            webView.observe(\.estimatedProgress, options: [.new]) { [weak self] web, _ in
                let value = web.estimatedProgress
                DispatchQueue.main.async { self?.progress = value }
            },
            webView.observe(\.isLoading, options: [.new]) { [weak self] web, _ in
                let value = web.isLoading
                DispatchQueue.main.async { self?.isLoading = value }
            },
            webView.observe(\.canGoBack, options: [.new]) { [weak self] web, _ in
                let value = web.canGoBack
                DispatchQueue.main.async { self?.canGoBack = value }
            },
            webView.observe(\.canGoForward, options: [.new]) { [weak self] web, _ in
                let value = web.canGoForward
                DispatchQueue.main.async { self?.canGoForward = value }
            },
        ]
    }

    func loadInitialIfNeeded() {
        guard !didLoadInitial else { return }
        didLoadInitial = true
        load(address: addressText)
    }

    func load(address raw: String) {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, let url = resolveURL(text) else { return }
        addressText = url.absoluteString
        webView.load(URLRequest(url: url))
    }

    private func resolveURL(_ text: String) -> URL? {
        let lower = text.lowercased()
        if lower.hasPrefix("http://") || lower.hasPrefix("https://") {
            return URL(string: text)
        }
        if !text.contains(" "), text.contains(".") || lower.hasPrefix("localhost") {
            return URL(string: "https://" + text)
        }
        var comps = URLComponents(string: "https://www.google.com/search")
        comps?.queryItems = [URLQueryItem(name: "q", value: text)]
        return comps?.url
    }

    func goBack() {
        if webView.canGoBack { webView.goBack() }
    }

    func goForward() {
        if webView.canGoForward { webView.goForward() }
    }

    func reloadOrStop() {
        if webView.isLoading {
            webView.stopLoading()
        } else if let url = webView.url, url.absoluteString != "about:blank" {
            webView.reload()
        } else {
            load(address: addressText)
        }
    }

    func teardown() {
        downloadTimer?.invalidate()
        downloadTimer = nil
        statusClearWork?.cancel()
        observations.removeAll()
        webView.stopLoading()
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
    }

    // MARK: - WKNavigationDelegate

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if navigationAction.shouldPerformDownload {
            decisionHandler(.download)
            return
        }
        guard let url = navigationAction.request.url, let scheme = url.scheme?.lowercased() else {
            decisionHandler(.allow)
            return
        }
        if ["http", "https", "about", "data", "blob"].contains(scheme) {
            if navigationAction.targetFrame == nil {
                webView.load(URLRequest(url: url))
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
            return
        }
        if navigationAction.navigationType == .linkActivated {
            UIApplication.shared.open(url)
        }
        decisionHandler(.cancel)
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse, decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        if let http = navigationResponse.response as? HTTPURLResponse,
           let disposition = http.value(forHTTPHeaderField: "Content-Disposition"),
           disposition.lowercased().contains("attachment") {
            decisionHandler(.download)
            return
        }
        if !navigationResponse.canShowMIMEType && navigationResponse.isForMainFrame {
            decisionHandler(.download)
            return
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        startTracking(download)
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        startTracking(download)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        handleFailure(error)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        handleFailure(error)
    }

    private func handleFailure(_ error: Error) {
        let ns = error as NSError
        if ns.domain == NSURLErrorDomain && ns.code == NSURLErrorCancelled { return }
        if ns.domain == "WebKitErrorDomain" && (ns.code == 102 || ns.code == 101) { return }
        DispatchQueue.main.async {
            self.statusMessage = "تعذّر فتح الصفحة: \(error.localizedDescription)"
        }
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        completionHandler()
    }

    private func startTracking(_ download: WKDownload) {
        download.delegate = self
        activeDownload = download
        DispatchQueue.main.async {
            self.isDownloading = true
            self.downloadProgress = 0
            self.downloadName = self.downloadName ?? "جاري تجهيز التنزيل…"
            self.statusMessage = "جاري التنزيل…"
        }
    }

    // MARK: - WKDownloadDelegate

    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String, completionHandler: @escaping (URL?) -> Void) {
        let raw = suggestedFilename.isEmpty ? nil : suggestedFilename
        let finalName = raw ?? response.suggestedFilename ?? "download-\(Int(Date().timeIntervalSince1970)).bin"
        let safe = Self.sanitizedFilename(finalName)
        let destination = ArchiveService.uniqueURL(in: destinationDirectory, name: safe)
        activeDownloadFilename = destination.lastPathComponent
        DispatchQueue.main.async {
            self.downloadName = destination.lastPathComponent
            self.statusMessage = "جاري التنزيل…"
        }
        completionHandler(destination)
        downloadTimer?.invalidate()
        let timer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            let fraction = download.progress.fractionCompleted
            DispatchQueue.main.async {
                if fraction.isFinite {
                    self.downloadProgress = min(max(fraction, 0), 1)
                }
            }
        }
        downloadTimer = timer
    }

    func downloadDidFinish(_ download: WKDownload) {
        downloadTimer?.invalidate()
        downloadTimer = nil
        activeDownload = nil
        let name = activeDownloadFilename ?? download.originalRequest?.url?.lastPathComponent ?? "الملف"
        activeDownloadFilename = nil
        DispatchQueue.main.async {
            self.isDownloading = false
            self.downloadProgress = 1
            self.downloadName = nil
            self.statusMessage = "تم تنزيل \(name) إلى المجلد الحالي"
            self.scheduleStatusClear()
        }
        onDownloadFinished()
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        downloadTimer?.invalidate()
        downloadTimer = nil
        activeDownload = nil
        activeDownloadFilename = nil
        DispatchQueue.main.async {
            self.isDownloading = false
            self.downloadName = nil
            self.statusMessage = "فشل التنزيل: \(error.localizedDescription)"
            self.scheduleStatusClear()
        }
    }

    private func scheduleStatusClear() {
        statusClearWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.statusMessage = nil
        }
        statusClearWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 6, execute: work)
    }

    static func sanitizedFilename(_ raw: String) -> String {
        var name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        for bad in ["/", "\\", ":", "\0"] {
            name = name.replacingOccurrences(of: bad, with: "_")
        }
        while name.hasPrefix(".") { name.removeFirst() }
        if name.isEmpty { name = "download-\(Int(Date().timeIntervalSince1970)).bin" }
        return String(name.prefix(150))
    }
}

struct DownloadBrowserView: View {
    @StateObject private var controller: DownloadBrowserController
    @Environment(\.dismiss) private var dismiss
    @FocusState private var addressFocused: Bool

    init(destinationDirectory: URL, onDownloadFinished: @escaping () -> Void) {
        _controller = StateObject(wrappedValue: DownloadBrowserController(destinationDirectory: destinationDirectory, onDownloadFinished: onDownloadFinished))
    }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            if controller.isLoading {
                ProgressView(value: min(max(controller.progress, 0), 1))
                    .progressViewStyle(.linear)
                    .tint(.accentColor)
            }
            DownloadWebHost(webView: controller.webView)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            statusBar
        }
        .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
        .onAppear {
            controller.loadInitialIfNeeded()
        }
        .onDisappear {
            controller.teardown()
        }
    }

    private var topBar: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Button {
                    dismiss()
                } label: {
                    Text("تم")
                        .font(.footnote.weight(.bold))
                        .foregroundColor(.accentColor)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.plain)

                Button { controller.goBack() } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(controller.canGoBack ? .primary : .secondary.opacity(0.4))
                        .frame(width: 32, height: 36)
                }
                .buttonStyle(.plain)
                .disabled(!controller.canGoBack)

                Button { controller.goForward() } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(controller.canGoForward ? .primary : .secondary.opacity(0.4))
                        .frame(width: 32, height: 36)
                }
                .buttonStyle(.plain)
                .disabled(!controller.canGoForward)

                Button { controller.reloadOrStop() } label: {
                    Image(systemName: controller.isLoading ? "xmark" : "arrow.clockwise")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(.primary)
                        .frame(width: 32, height: 36)
                }
                .buttonStyle(.plain)

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .padding(.top, 4)

            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.secondary)
                    TextField("اكتب رابط الملف أو الموقع…", text: $controller.addressText)
                        .font(.system(size: 14))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .submitLabel(.go)
                        .focused($addressFocused)
                        .onSubmit {
                            controller.load(address: controller.addressText)
                            addressFocused = false
                        }
                        .environment(\.layoutDirection, .leftToRight)
                    if !controller.addressText.isEmpty {
                        Button {
                            controller.addressText = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 14))
                                .foregroundColor(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 12)
                .frame(height: 42)
                .background(Color(uiColor: .secondarySystemGroupedBackground), in: Capsule())
                .overlay(Capsule().stroke(Color.primary.opacity(0.08), lineWidth: 1))

                Button {
                    controller.load(address: controller.addressText)
                    addressFocused = false
                } label: {
                    Text("انتقال")
                        .font(.footnote.weight(.bold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(Color.accentColor, in: Capsule())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 8)
        }
        .background(.regularMaterial)
    }

    @ViewBuilder
    private var statusBar: some View {
        if let message = controller.statusMessage {
            VStack(spacing: 6) {
                HStack(spacing: 8) {
                    if controller.isDownloading {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundColor(.green)
                    }
                    Text(message)
                        .font(.caption.weight(.semibold))
                        .lineLimit(2)
                    Spacer(minLength: 0)
                }
                if controller.isDownloading {
                    ProgressView(value: min(max(controller.downloadProgress, 0), 1))
                        .progressViewStyle(.linear)
                        .tint(.accentColor)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(.regularMaterial)
            .overlay(alignment: .top) { Divider().opacity(0.4) }
        }
    }
}

private struct DownloadWebHost: UIViewRepresentable {
    let webView: WKWebView

    final class ContainerView: UIView {}

    func makeUIView(context: Context) -> ContainerView {
        let container = ContainerView()
        container.backgroundColor = .clear
        return container
    }

    func updateUIView(_ container: ContainerView, context: Context) {
        if webView.superview !== container {
            for subview in container.subviews where subview !== webView {
                subview.removeFromSuperview()
            }
            webView.removeFromSuperview()
            webView.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(webView)
            NSLayoutConstraint.activate([
                webView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
                webView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
                webView.topAnchor.constraint(equalTo: container.topAnchor),
                webView.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            ])
        }
    }
}
