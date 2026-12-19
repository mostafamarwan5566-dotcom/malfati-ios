import SwiftUI
import UIKit

struct TextFileView: View {
    let url: URL
    let monospaced: Bool

    @State private var text: String?
    @State private var isLoading = true
    @State private var copied = false

    var body: some View {
        Group {
            if let text = text {
                TextUIKitView(text: text, monospaced: monospaced)
                    .background(Color(uiColor: .systemBackground))
            } else if isLoading {
                VStack(spacing: 10) {
                    ProgressView()
                    Text("جاري قراءة الملف…")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "doc.questionmark")
                        .font(.system(size: 40, weight: .medium))
                        .foregroundColor(.secondary)
                    Text("تعذّر عرض محتوى الملف كنص.")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                    QuickLookView(url: url)
                        .frame(maxHeight: 420)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .navigationTitle(url.lastPathComponent)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    UIPasteboard.general.string = text ?? ""
                    copied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copied = false }
                } label: {
                    Image(systemName: copied ? "checkmark" : "doc.on.doc")
                }
                .disabled(text == nil)
                .accessibilityLabel("نسخ النص")
            }
        }
        .onAppear {
            if text == nil { load() }
        }
    }

    private func load() {
        let fileURL = url
        let monospacedFlag = monospaced
        _ = monospacedFlag
        DispatchQueue.global(qos: .userInitiated).async {
            let maxBytes = 1_500_000
            var data = Data()
            var truncated = false
            if let handle = try? FileHandle(forReadingFrom: fileURL) {
                defer { try? handle.close() }
                let read = (try? handle.read(upToCount: maxBytes)) ?? nil
                if let read = read {
                    data = read
                }
                if let end = try? handle.read(upToCount: 1), let end = end, !end.isEmpty {
                    truncated = true
                }
            }
            let decoded = TextFileDecoder.decode(data)
            DispatchQueue.main.async {
                isLoading = false
                if var string = decoded {
                    if truncated {
                        string += "\n\n… تم عرض أول 1.5 ميجابايت من الملف فقط."
                    }
                    text = string
                } else {
                    text = nil
                }
            }
        }
    }
}

enum TextFileDecoder {
    static func decode(_ data: Data) -> String? {
        if data.isEmpty { return "" }
        if let string = String(data: data, encoding: .utf8) { return string }
        if let string = String(data: data, encoding: .utf16) { return string }
        let arabic = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.windowsArabic.rawValue)))
        for encoding in [arabic, String.Encoding.isoLatin1, String.Encoding.windowsCP1252] {
            if let string = String(data: data, encoding: encoding) {
                return string
            }
        }
        return nil
    }
}

private struct TextUIKitView: UIViewRepresentable {
    let text: String
    let monospaced: Bool

    func makeUIView(context: Context) -> UITextView {
        let textView = UITextView()
        textView.isEditable = false
        textView.isSelectable = true
        textView.backgroundColor = .clear
        textView.alwaysBounceVertical = true
        textView.dataDetectorTypes = [.link]
        textView.textContainerInset = UIEdgeInsets(top: 16, left: 14, bottom: 32, right: 14)
        textView.textColor = .label
        textView.font = monospaced
            ? UIFont.monospacedSystemFont(ofSize: 14, weight: .regular)
            : UIFont.systemFont(ofSize: 16)
        textView.text = text
        return textView
    }

    func updateUIView(_ uiView: UITextView, context: Context) {
        if uiView.text != text {
            uiView.text = text
        }
    }
}
