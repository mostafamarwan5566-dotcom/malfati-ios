import AVFoundation
import CoreGraphics
import Foundation
import ImageIO
import UIKit
import UniformTypeIdentifiers

enum ConversionTarget: String, CaseIterable, Identifiable {
    case jpeg
    case png
    case heic
    case pdf
    case mp4
    case m4a
    case zip
    case txt

    var id: String { rawValue }

    var outputExtension: String {
        switch self {
        case .jpeg: return "jpg"
        case .png: return "png"
        case .heic: return "heic"
        case .pdf: return "pdf"
        case .mp4: return "mp4"
        case .m4a: return "m4a"
        case .zip: return "zip"
        case .txt: return "txt"
        }
    }

    var busyMessage: String {
        switch self {
        case .jpeg: return "جاري التحويل إلى JPEG…"
        case .png: return "جاري التحويل إلى PNG…"
        case .heic: return "جاري التحويل إلى HEIC…"
        case .pdf: return "جاري إنشاء PDF…"
        case .mp4: return "جاري التحويل إلى MP4…"
        case .m4a: return "جاري استخراج الصوت M4A…"
        case .zip: return "جاري إنشاء أرشيف ZIP…"
        case .txt: return "جاري التحويل إلى نص…"
        }
    }
}

struct ConversionOption: Identifiable, Hashable {
    let target: ConversionTarget
    let title: String

    var id: String { target.rawValue }
}

enum ConversionError: LocalizedError {
    case unsupported
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .unsupported: return "صيغة الملف دي غير مدعومة للتحويل."
        case .failed(let message): return message
        }
    }
}

enum ConversionService {
    private static let imageExtensions: Set<String> = [
        "jpg", "jpeg", "png", "heic", "heif", "gif", "webp", "bmp", "tiff", "tif", "ico", "jp2",
    ]
    private static let videoExtensions: Set<String> = ["mov", "m4v", "mp4", "avi", "mkv", "3gp"]

    static func options(for item: FileItem) -> [ConversionOption] {
        if item.isDirectory {
            return [ConversionOption(target: .zip, title: "ضغط المجلد إلى ZIP")]
        }
        let url = item.url
        let ext = url.pathExtension.lowercased()
        var result: [ConversionOption] = []
        if imageExtensions.contains(ext) {
            if ext != "jpg" && ext != "jpeg" {
                result.append(ConversionOption(target: .jpeg, title: "تحويل إلى صورة JPEG"))
            }
            if ext != "png" {
                result.append(ConversionOption(target: .png, title: "تحويل إلى صورة PNG"))
            }
            if ext != "heic" && ext != "heif" {
                result.append(ConversionOption(target: .heic, title: "تحويل إلى صورة HEIC"))
            }
            result.append(ConversionOption(target: .pdf, title: "تحويل الصورة إلى ملف PDF"))
        }
        if videoExtensions.contains(ext) {
            if ext != "mp4" {
                result.append(ConversionOption(target: .mp4, title: "تحويل إلى فيديو MP4"))
            }
            result.append(ConversionOption(target: .m4a, title: "استخراج الصوت M4A"))
        } else if ["mp3", "wav", "m4a", "aac", "flac", "aiff", "caf"].contains(ext), ext != "m4a" {
            result.append(ConversionOption(target: .m4a, title: "تحويل الصوت إلى M4A"))
        }
        if ArchiveService.isArchive(url), ext != "zip" {
            result.append(ConversionOption(target: .zip, title: "تحويل الأرشيف إلى ZIP"))
        }
        if ["html", "htm"].contains(ext) {
            result.append(ConversionOption(target: .txt, title: "استخراج النص كملف TXT"))
        }
        return result
    }

    static func convert(
        url: URL,
        to target: ConversionTarget,
        destinationDirectory: URL,
        progress: ((Double) -> Void)? = nil
    ) throws -> URL {
        let base = url.deletingPathExtension().lastPathComponent
        let safeBase = base.isEmpty ? "ملف" : base
        let name = safeBase + "." + target.outputExtension
        let destination = ArchiveService.uniqueURL(in: destinationDirectory, name: name)
        progress?(0.05)
        do {
            switch target {
            case .jpeg, .png, .heic, .pdf:
                try convertImage(url: url, to: target, destination: destination, progress: progress)
            case .mp4, .m4a:
                try convertMedia(url: url, to: target, destination: destination, progress: progress)
            case .zip:
                try convertToZip(url: url, destination: destination, progress: progress)
            case .txt:
                try convertToText(url: url, destination: destination, progress: progress)
            }
            progress?(1)
            return destination
        } catch {
            try? FileManager.default.removeItem(at: destination)
            throw error
        }
    }

    // MARK: - Images

    private static func normalizedImage(_ image: UIImage) -> UIImage {
        if image.imageOrientation == .up { return image }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: image.size, format: format)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: image.size))
        }
    }

    private static func convertImage(url: URL, to target: ConversionTarget, destination: URL, progress: ((Double) -> Void)?) throws {
        guard let raw = UIImage(contentsOfFile: url.path) else {
            throw ConversionError.failed("تعذّر قراءة الصورة.")
        }
        let image = normalizedImage(raw)
        progress?(0.35)
        switch target {
        case .jpeg:
            guard let data = image.jpegData(compressionQuality: 0.92) else {
                throw ConversionError.failed("تعذّر تحويل الصورة إلى JPEG.")
            }
            try data.write(to: destination, options: .atomic)
        case .png:
            guard let data = image.pngData() else {
                throw ConversionError.failed("تعذّر تحويل الصورة إلى PNG.")
            }
            try data.write(to: destination, options: .atomic)
        case .heic:
            guard let cgImage = image.cgImage,
                  let dest = CGImageDestinationCreateWithURL(destination as CFURL, UTType.heic.identifier as CFString, 1, nil) else {
                throw ConversionError.failed("تعذّر تحويل الصورة إلى HEIC.")
            }
            let options: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: 0.9]
            CGImageDestinationAddImage(dest, cgImage, options as CFDictionary)
            guard CGImageDestinationFinalize(dest) else {
                throw ConversionError.failed("تعذّر حفظ صورة HEIC.")
            }
        case .pdf:
            let pageRect = CGRect(x: 0, y: 0, width: 595, height: 842)
            let renderer = UIGraphicsPDFRenderer(bounds: pageRect)
            let data = renderer.pdfData { context in
                context.beginPage()
                let margin: CGFloat = 28
                let available = pageRect.insetBy(dx: margin, dy: margin)
                let scale = min(available.width / max(image.size.width, 1), available.height / max(image.size.height, 1))
                let drawSize = CGSize(width: image.size.width * scale, height: image.size.height * scale)
                let origin = CGPoint(
                    x: available.midX - drawSize.width / 2,
                    y: available.midY - drawSize.height / 2
                )
                image.draw(in: CGRect(origin: origin, size: drawSize))
            }
            progress?(0.8)
            try data.write(to: destination, options: .atomic)
        default:
            throw ConversionError.unsupported
        }
    }

    // MARK: - Media

    private static func convertMedia(url: URL, to target: ConversionTarget, destination: URL, progress: ((Double) -> Void)?) throws {
        let asset = AVURLAsset(url: url)
        let preset: String
        let fileType: AVFileType
        switch target {
        case .mp4:
            preset = AVAssetExportPresetPassthrough
            fileType = .mp4
        case .m4a:
            preset = AVAssetExportPresetAppleM4A
            fileType = .m4a
        default:
            throw ConversionError.unsupported
        }
        guard let session = AVAssetExportSession(asset: asset, presetName: preset) else {
            throw ConversionError.failed("تعذّر تجهيز عملية التحويل.")
        }
        guard session.supportedFileTypes.contains(fileType) else {
            throw ConversionError.failed(target == .mp4 ? "الفيديو ده مش ممكن تحويله إلى MP4." : "الملف ده مفيهوش صوت ممكن استخراجه.")
        }
        session.outputURL = destination
        session.outputFileType = fileType
        session.shouldOptimizeForNetworkUse = true

        let semaphore = DispatchSemaphore(value: 0)
        let timer = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .utility))
        timer.schedule(deadline: .now() + 0.2, repeating: 0.2)
        timer.setEventHandler {
            progress?(0.1 + Double(session.progress) * 0.85)
        }
        timer.resume()
        session.exportAsynchronously {
            semaphore.signal()
        }
        semaphore.wait()
        timer.cancel()
        switch session.status {
        case .completed:
            return
        case .cancelled:
            throw ConversionError.failed("تم إلغاء التحويل.")
        default:
            throw ConversionError.failed(session.error?.localizedDescription ?? "تعذّر تحويل الملف.")
        }
    }

    // MARK: - Archives

    private static func convertToZip(url: URL, destination: URL, progress: ((Double) -> Void)?) throws {
        var isDir: ObjCBool = false
        FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir)
        if isDir.boolValue {
            try ZipWriter.zip(items: [url], to: destination, password: nil) { fraction in
                progress?(fraction)
            }
            return
        }
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("MalfatiConvert-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        try ArchiveService.extractAll(url, to: tempDir, password: nil) { fraction in
            progress?(fraction * 0.6)
        }
        let contents = (try? FileManager.default.contentsOfDirectory(
            at: tempDir,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        )) ?? []
        guard !contents.isEmpty else {
            throw ConversionError.failed("الأرشيف فاضي.")
        }
        try ZipWriter.zip(items: contents, to: destination, password: nil) { fraction in
            progress?(0.6 + fraction * 0.4)
        }
    }

    private static func convertToText(url: URL, destination: URL, progress: ((Double) -> Void)?) throws {
        let data = try Data(contentsOf: url)
        var text = String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .isoLatin1)
            ?? String(decoding: data, as: UTF8.self)
        if let regex = try? NSRegularExpression(pattern: "<script[^>]*>[\\s\\S]*?</script>|<style[^>]*>[\\s\\S]*?</style>|<[^>]+>", options: [.caseInsensitive]) {
            let range = NSRange(text.startIndex..<text.endIndex, in: text)
            text = regex.stringByReplacingMatches(in: text, options: [], range: range, withTemplate: " ")
        }
        let replacements: [(String, String)] = [
            ("&nbsp;", " "), ("&amp;", "&"), ("&lt;", "<"), ("&gt;", ">"),
            ("&quot;", "\""), ("&#39;", "'"), ("&apos;", "'"),
        ]
        for (needle, value) in replacements {
            text = text.replacingOccurrences(of: needle, with: value)
        }
        text = text.replacingOccurrences(of: "[ \\t]+", with: " ", options: .regularExpression)
        text = text.replacingOccurrences(of: "\\n\\s*\\n+", with: "\n\n", options: .regularExpression)
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        progress?(0.8)
        guard let out = text.data(using: .utf8) else {
            throw ConversionError.failed("تعذّر تجهيز النص.")
        }
        try out.write(to: destination, options: .atomic)
    }
}
