import SwiftUI

enum PreviewKind {
    case pdf
    case image
    case video
    case audio
    case text
    case web
    case archive
    case quickLook
}

struct FileKind {
    let title: String
    let symbol: String
    let color: Color
    let preview: PreviewKind
    var usesMonospace: Bool = false

    static let folder = FileKind(
        title: "مجلد",
        symbol: "folder.fill",
        color: Color(red: 0.26, green: 0.56, blue: 0.98),
        preview: .quickLook
    )

    private static let imageExtensions: Set<String> = [
        "jpg", "jpeg", "png", "gif", "webp", "heic", "heif", "bmp", "tiff", "tif", "ico", "jp2",
    ]
    private static let videoExtensions: Set<String> = [
        "mp4", "mov", "m4v", "avi", "mkv", "webm", "3gp", "3g2", "ts", "m2ts", "flv", "wmv",
    ]
    private static let audioExtensions: Set<String> = [
        "mp3", "wav", "m4a", "aac", "flac", "ogg", "oga", "opus", "aiff", "aif", "caf", "amr", "wma",
    ]
    private static let webExtensions: Set<String> = ["html", "htm", "xhtml", "svg"]
    private static let codeExtensions: Set<String> = [
        "js", "mjs", "cjs", "ts", "jsx", "tsx", "swift", "py", "rb", "php", "java", "kt", "kts",
        "c", "h", "cpp", "cc", "cxx", "hpp", "cs", "go", "rs", "sh", "bash", "zsh", "sql", "json",
        "xml", "yaml", "yml", "toml", "ini", "cfg", "conf", "css", "scss", "less", "plist", "vue",
        "svelte", "dart", "lua", "r", "m", "mm", "gradle", "bat", "ps1", "pl", "asm",
    ]
    private static let textExtensions: Set<String> = [
        "txt", "text", "md", "markdown", "log", "csv", "tsv", "nfo", "srt", "vtt", "rtf", "list",
    ]
    private static let documentExtensions: Set<String> = [
        "doc", "docx", "docm", "dotx", "pages", "odt", "rtf", "rtfd", "wpd", "tex",
    ]
    private static let spreadsheetExtensions: Set<String> = [
        "xls", "xlsx", "xlsm", "xlsb", "xltx", "numbers", "ods",
    ]
    private static let presentationExtensions: Set<String> = [
        "ppt", "pptx", "pptm", "ppsx", "potx", "key", "odp",
    ]
    private static let ebookExtensions: Set<String> = ["epub", "mobi", "azw", "azw3", "fb2", "djvu"]
    private static let fontExtensions: Set<String> = ["ttf", "otf", "woff", "woff2", "ttc"]

    static func isArchiveExtension(_ ext: String, fileName: String? = nil) -> Bool {
        let lower = ext.lowercased()
        if ["zip", "rar", "7z", "tar", "gz", "gzip", "bz2", "bzip2", "xz", "jar", "cbz", "apk", "tgz", "tbz2", "tbz", "txz"].contains(lower) {
            return true
        }
        if let name = fileName?.lowercased() {
            if name.hasSuffix(".tar.gz") || name.hasSuffix(".tar.bz2") || name.hasSuffix(".tar.xz") {
                return true
            }
        }
        return false
    }

    static func kind(for url: URL, isDirectory: Bool) -> FileKind {
        if isDirectory {
            return .folder
        }
        let ext = url.pathExtension.lowercased()
        let lowerName = url.lastPathComponent.lowercased()

        if isArchiveExtension(ext, fileName: lowerName) {
            return FileKind(
                title: "أرشيف",
                symbol: "archivebox.fill",
                color: Color(red: 0.78, green: 0.48, blue: 0.16),
                preview: .archive
            )
        }
        if ext == "pdf" {
            return FileKind(
                title: "ملف PDF",
                symbol: "doc.richtext.fill",
                color: Color(red: 0.93, green: 0.26, blue: 0.24),
                preview: .pdf
            )
        }
        if imageExtensions.contains(ext) {
            return FileKind(
                title: "صورة",
                symbol: "photo.fill",
                color: Color(red: 0.20, green: 0.72, blue: 0.44),
                preview: .image
            )
        }
        if videoExtensions.contains(ext) {
            return FileKind(
                title: "فيديو",
                symbol: "video.fill",
                color: Color(red: 0.44, green: 0.36, blue: 0.94),
                preview: .video
            )
        }
        if audioExtensions.contains(ext) {
            return FileKind(
                title: "ملف صوتي",
                symbol: "music.note",
                color: Color(red: 0.95, green: 0.28, blue: 0.46),
                preview: .audio
            )
        }
        if webExtensions.contains(ext) {
            return FileKind(
                title: ext == "svg" ? "صورة SVG" : "صفحة ويب",
                symbol: ext == "svg" ? "photo.fill" : "globe",
                color: Color(red: 0.15, green: 0.62, blue: 0.94),
                preview: .web
            )
        }
        if codeExtensions.contains(ext) {
            return FileKind(
                title: "ملف كود",
                symbol: "chevron.left.forwardslash.chevron.right",
                color: Color(red: 0.95, green: 0.56, blue: 0.16),
                preview: .text,
                usesMonospace: true
            )
        }
        if textExtensions.contains(ext) {
            return FileKind(
                title: "ملف نصي",
                symbol: "doc.text.fill",
                color: Color(red: 0.40, green: 0.50, blue: 0.66),
                preview: .text
            )
        }
        if documentExtensions.contains(ext) {
            return FileKind(
                title: "مستند",
                symbol: "doc.fill",
                color: Color(red: 0.22, green: 0.52, blue: 0.96),
                preview: .quickLook
            )
        }
        if spreadsheetExtensions.contains(ext) {
            return FileKind(
                title: "جدول",
                symbol: "tablecells.fill",
                color: Color(red: 0.16, green: 0.68, blue: 0.42),
                preview: .quickLook
            )
        }
        if presentationExtensions.contains(ext) {
            return FileKind(
                title: "عرض تقديمي",
                symbol: "play.rectangle.fill",
                color: Color(red: 0.94, green: 0.48, blue: 0.18),
                preview: .quickLook
            )
        }
        if ebookExtensions.contains(ext) {
            return FileKind(
                title: "كتاب إلكتروني",
                symbol: "book.fill",
                color: Color(red: 0.88, green: 0.44, blue: 0.20),
                preview: .quickLook
            )
        }
        if fontExtensions.contains(ext) {
            return FileKind(
                title: "خط",
                symbol: "textformat",
                color: Color(red: 0.52, green: 0.36, blue: 0.90),
                preview: .quickLook
            )
        }
        return FileKind(
            title: "ملف",
            symbol: "doc.fill",
            color: Color(red: 0.50, green: 0.54, blue: 0.62),
            preview: .quickLook
        )
    }
}
