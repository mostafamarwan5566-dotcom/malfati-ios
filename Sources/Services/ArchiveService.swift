import Foundation
import SWCompression

enum ArchiveFormat: String {
    case zip
    case rar
    case sevenZip
    case tar
    case gzip
    case bzip2
    case xz
    case tarGzip
    case tarBzip2
    case tarXz

    var displayName: String {
        switch self {
        case .zip: return "ZIP"
        case .rar: return "RAR"
        case .sevenZip: return "7Z"
        case .tar: return "TAR"
        case .gzip: return "GZ"
        case .bzip2: return "BZ2"
        case .xz: return "XZ"
        case .tarGzip: return "TAR.GZ"
        case .tarBzip2: return "TAR.BZ2"
        case .tarXz: return "TAR.XZ"
        }
    }
}

struct ArchiveEntry: Identifiable, Hashable {
    let id: String
    let index: Int
    let path: String
    let name: String
    let isDirectory: Bool
    let size: Int64?
    let compressedSize: Int64?
    let modified: Date?
    let encrypted: Bool

    var sizeText: String? {
        guard let size = size else { return nil }
        return ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
    }
}

enum ArchiveError: LocalizedError, Equatable {
    case unsupportedFormat
    case corrupt
    case passwordRequired
    case wrongPassword
    case encryptedUnsupported
    case entryNotFound
    case tooLarge
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .unsupportedFormat: return "صيغة الأرشيف دي غير مدعومة."
        case .corrupt: return "تعذّر قراءة الأرشيف — الملف قد يكون تالفًا."
        case .passwordRequired: return "الأرشيف محمي بكلمة سر. اكتب كلمة المرور لفتحه."
        case .wrongPassword: return "كلمة المرور غير صحيحة."
        case .encryptedUnsupported: return "نوع التشفير في الأرشيف ده غير مدعوم حاليًا."
        case .entryNotFound: return "الملف مش موجود جوه الأرشيف."
        case .tooLarge: return "الأرشيف أكبر من الحد المدعوم."
        case .failed(let message): return message
        }
    }
}

enum ArchiveService {
    // MARK: - Format detection

    static func format(for url: URL) -> ArchiveFormat? {
        let lower = url.lastPathComponent.lowercased()
        if lower.hasSuffix(".tar.gz") || lower.hasSuffix(".tgz") { return .tarGzip }
        if lower.hasSuffix(".tar.bz2") || lower.hasSuffix(".tbz2") || lower.hasSuffix(".tbz") { return .tarBzip2 }
        if lower.hasSuffix(".tar.xz") || lower.hasSuffix(".txz") { return .tarXz }
        switch url.pathExtension.lowercased() {
        case "zip", "jar", "cbz", "apk": return .zip
        case "rar": return .rar
        case "7z": return .sevenZip
        case "tar": return .tar
        case "gz", "gzip": return .gzip
        case "bz2", "bzip2": return .bzip2
        case "xz": return .xz
        default: return nil
        }
    }

    static func isArchive(_ url: URL) -> Bool {
        format(for: url) != nil
    }

    static func outputBaseName(for url: URL) -> String {
        let lower = url.lastPathComponent.lowercased()
        for suffix in [".tar.gz", ".tar.bz2", ".tar.xz"] {
            if lower.hasSuffix(suffix) {
                let name = String(url.lastPathComponent.dropLast(suffix.count))
                if !name.isEmpty { return name }
            }
        }
        let base = url.deletingPathExtension().lastPathComponent
        return base.isEmpty ? "محتوى الأرشيف" : base
    }

    private static func singleOutputName(for url: URL) -> String {
        let base = url.deletingPathExtension().lastPathComponent
        return base.isEmpty ? "ملف مستخرج" : base
    }

    // MARK: - Listing

    static func listEntries(of url: URL, password: String? = nil) throws -> [ArchiveEntry] {
        guard let format = format(for: url) else { throw ArchiveError.unsupportedFormat }
        switch format {
        case .zip:
            do {
                let items = try ZipArchive.list(url)
                if let password = password, !password.isEmpty,
                   let encrypted = items.filter({ $0.encrypted && !$0.isDirectory }).min(by: { $0.compressedSize < $1.compressedSize }) {
                    // Validate the password early against the smallest encrypted entry.
                    do {
                        _ = try ZipArchive.entryData(index: encrypted.index, zipURL: url, password: password)
                    } catch let error as ZipArchiveError {
                        switch error {
                        case .wrongPassword:
                            throw ZipArchiveError.wrongPassword
                        case .passwordRequired:
                            throw ZipArchiveError.passwordRequired
                        default:
                            break
                        }
                    }
                }
                return items.map { item in
                    let path = cleanPath(item.name)
                    return ArchiveEntry(
                        id: "zip|\(item.index)|\(path)",
                        index: item.index,
                        path: path,
                        name: lastComponent(path),
                        isDirectory: item.isDirectory,
                        size: item.uncompressedSize,
                        compressedSize: item.compressedSize,
                        modified: item.modified,
                        encrypted: item.encrypted
                    )
                }
            } catch {
                throw mapZipError(error)
            }

        case .rar:
            do {
                let raw = try MalfatiRAR.listEntries(at: url, password: password)
                return raw.enumerated().map { index, dict in
                    let name = cleanPath((dict["name"] as? String) ?? "")
                    let isDirectory = boolValue(dict["isDirectory"])
                    let size = int64Value(dict["size"])
                    let compressedSize = int64Value(dict["compressedSize"])
                    let modified: Date? = (dict["modified"] as? TimeInterval).map { Date(timeIntervalSince1970: $0) }
                        ?? (dict["modified"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) }
                    return ArchiveEntry(
                        id: "rar|\(index)|\(name)",
                        index: index,
                        path: name,
                        name: lastComponent(name),
                        isDirectory: isDirectory,
                        size: size,
                        compressedSize: compressedSize,
                        modified: modified,
                        encrypted: boolValue(dict["encrypted"])
                    )
                }
            } catch {
                let hasPassword = !(password ?? "").isEmpty
                throw mapRARError(error, passwordProvided: hasPassword)
            }

        case .sevenZip:
            guard let data = try? Data(contentsOf: url) else { throw ArchiveError.failed("تعذّر قراءة ملف الأرشيف.") }
            do {
                let infos = try SevenZipContainer.info(container: data)
                return infos.enumerated().map { index, info in
                    let path = cleanPath(info.name)
                    return ArchiveEntry(
                        id: "7z|\(index)|\(path)",
                        index: index,
                        path: path,
                        name: lastComponent(path),
                        isDirectory: info.type == .directory,
                        size: info.size.map { Int64($0) },
                        compressedSize: nil,
                        modified: info.modificationTime,
                        encrypted: false
                    )
                }
            } catch {
                throw ArchiveError.failed("تعذّر قراءة أرشيف 7z — قد يكون مشفرًا أو تالفًا.")
            }

        case .tar:
            guard let data = try? Data(contentsOf: url) else { throw ArchiveError.failed("تعذّر قراءة ملف الأرشيف.") }
            return try listTar(data: data)

        case .gzip, .bzip2, .xz:
            let name = singleOutputName(for: url)
            let fileSize = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).map { Int64($0) }
            return [ArchiveEntry(
                id: "\(format.rawValue)|0|\(name)",
                index: 0,
                path: name,
                name: name,
                isDirectory: false,
                size: nil,
                compressedSize: fileSize,
                modified: nil,
                encrypted: false
            )]

        case .tarGzip, .tarBzip2, .tarXz:
            let tarData = try decompressWhole(url)
            return try listTar(data: tarData)
        }
    }

    private static func listTar(data: Data) throws -> [ArchiveEntry] {
        do {
            let infos = try TarContainer.info(container: data)
            return infos.enumerated().map { index, info in
                let path = cleanPath(info.name)
                let isDirectory = info.type == .directory
                return ArchiveEntry(
                    id: "tar|\(index)|\(path)",
                    index: index,
                    path: path,
                    name: lastComponent(path),
                    isDirectory: isDirectory,
                    size: info.size.map { Int64($0) },
                    compressedSize: nil,
                    modified: info.modificationTime,
                    encrypted: false
                )
            }
        } catch {
            throw ArchiveError.corrupt
        }
    }

    // MARK: - Extraction

    static func extractAll(_ url: URL, to destination: URL, password: String? = nil, progress: @escaping (Double) -> Void) throws {
        guard let format = format(for: url) else { throw ArchiveError.unsupportedFormat }
        let fm = FileManager.default
        try fm.createDirectory(at: destination, withIntermediateDirectories: true)

        switch format {
        case .zip:
            do {
                try ZipArchive.extractAll(zipURL: url, to: destination, password: password, progress: progress)
            } catch {
                throw mapZipError(error)
            }

        case .rar:
            do {
                try MalfatiRAR.extractArchive(at: url, to: destination, password: password) { fraction in
                    progress(fraction)
                }
            } catch {
                let hasPassword = !(password ?? "").isEmpty
                throw mapRARError(error, passwordProvided: hasPassword)
            }
            progress(1)

        case .sevenZip:
            guard let data = try? Data(contentsOf: url) else { throw ArchiveError.failed("تعذّر قراءة ملف الأرشيف.") }
            do {
                let entries = try SevenZipContainer.open(container: data)
                let list: [(String, Bool, Data?)] = entries.map { entry in
                    let info = entry.info
                    return (cleanPath(info.name), info.type == .directory, info.type == .directory ? nil : entry.data)
                }
                try writeStreamEntries(list, to: destination, progress: progress)
            } catch let error as ArchiveError {
                throw error
            } catch {
                throw ArchiveError.failed("تعذّر فك ضغط 7z — قد يكون الأرشيف مشفرًا أو تالفًا.")
            }

        case .tar:
            guard let data = try? Data(contentsOf: url) else { throw ArchiveError.failed("تعذّر قراءة ملف الأرشيف.") }
            try extractTar(data: data, to: destination, progress: progress)

        case .gzip, .bzip2, .xz:
            let data = try decompressWhole(url)
            let target = uniqueURL(in: destination, name: singleOutputName(for: url))
            do {
                try data.write(to: target, options: .atomic)
            } catch {
                throw ArchiveError.failed("تعذّر حفظ الملف المستخرج.")
            }
            progress(1)

        case .tarGzip, .tarBzip2, .tarXz:
            let tarData = try decompressWhole(url)
            try extractTar(data: tarData, to: destination, progress: progress)
        }
    }

    static func extractEntryData(_ entry: ArchiveEntry, from url: URL, password: String? = nil) throws -> Data {
        guard let format = format(for: url) else { throw ArchiveError.unsupportedFormat }
        switch format {
        case .zip:
            do {
                return try ZipArchive.entryData(index: entry.index, zipURL: url, password: password)
            } catch {
                throw mapZipError(error)
            }

        case .rar:
            do {
                return try MalfatiRAR.extractEntry(named: entry.path, fromArchiveAt: url, password: password)
            } catch {
                let hasPassword = !(password ?? "").isEmpty
                let mapped = mapRARError(error, passwordProvided: hasPassword)
                if mapped == .wrongPassword || mapped == .passwordRequired {
                    throw mapped
                }
                // RAR archives created on Windows may store backslash separators.
                let alternate = entry.path.replacingOccurrences(of: "/", with: "\\")
                if alternate != entry.path,
                   let data = try? MalfatiRAR.extractEntry(named: alternate, fromArchiveAt: url, password: password) {
                    return data
                }
                throw mapped
            }

        case .gzip, .bzip2, .xz:
            return try decompressWhole(url)

        case .sevenZip:
            guard let data = try? Data(contentsOf: url) else { throw ArchiveError.failed("تعذّر قراءة ملف الأرشيف.") }
            do {
                let entries = try SevenZipContainer.open(container: data)
                if let match = entries.first(where: { cleanPath($0.info.name) == entry.path }) {
                    return match.data ?? Data()
                }
                if entry.index >= 0, entry.index < entries.count {
                    return entries[entry.index].data ?? Data()
                }
                throw ArchiveError.entryNotFound
            } catch let error as ArchiveError {
                throw error
            } catch {
                throw ArchiveError.failed("تعذّر قراءة الملف من أرشيف 7z.")
            }

        case .tar, .tarGzip, .tarBzip2, .tarXz:
            let tarData: Data
            if format == .tar {
                guard let data = try? Data(contentsOf: url) else { throw ArchiveError.failed("تعذّر قراءة ملف الأرشيف.") }
                tarData = data
            } else {
                tarData = try decompressWhole(url)
            }
            do {
                let entries = try TarContainer.open(container: tarData)
                if let match = entries.first(where: { cleanPath($0.info.name) == entry.path }) {
                    return match.data ?? Data()
                }
                if entry.index >= 0, entry.index < entries.count {
                    return entries[entry.index].data ?? Data()
                }
                throw ArchiveError.entryNotFound
            } catch let error as ArchiveError {
                throw error
            } catch {
                throw ArchiveError.corrupt
            }
        }
    }

    // MARK: - Helpers

    private static func extractTar(data: Data, to destination: URL, progress: @escaping (Double) -> Void) throws {
        do {
            let entries = try TarContainer.open(container: data)
            let list: [(String, Bool, Data?)] = entries.map { entry in
                let info = entry.info
                return (cleanPath(info.name), info.type == .directory, info.type == .directory ? nil : entry.data)
            }
            try writeStreamEntries(list, to: destination, progress: progress)
        } catch let error as ArchiveError {
            throw error
        } catch {
            throw ArchiveError.corrupt
        }
    }

    private static func writeStreamEntries(_ entries: [(String, Bool, Data?)], to destination: URL, progress: @escaping (Double) -> Void) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: destination, withIntermediateDirectories: true)
        guard !entries.isEmpty else {
            progress(1)
            return
        }
        for (index, item) in entries.enumerated() {
            defer { progress(Double(index + 1) / Double(entries.count)) }
            let (path, isDirectory, data) = item
            if path.hasPrefix("__MACOSX/") || path == "__MACOSX" { continue }
            guard let target = ZipArchive.safeTarget(base: destination, relativePath: path) else { continue }
            if isDirectory {
                try? fm.createDirectory(at: target, withIntermediateDirectories: true)
                continue
            }
            if target.lastPathComponent == ".DS_Store" { continue }
            try? fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            do {
                try (data ?? Data()).write(to: target, options: .atomic)
            } catch {
                throw ArchiveError.failed("تعذّر حفظ الملف «\(target.lastPathComponent)».")
            }
        }
    }

    private static func decompressWhole(_ url: URL) throws -> Data {
        guard let format = format(for: url) else { throw ArchiveError.unsupportedFormat }
        guard let data = try? Data(contentsOf: url) else {
            throw ArchiveError.failed("تعذّر قراءة ملف الأرشيف.")
        }
        let streamFormat: ArchiveFormat
        switch format {
        case .tarGzip: streamFormat = .gzip
        case .tarBzip2: streamFormat = .bzip2
        case .tarXz: streamFormat = .xz
        default: streamFormat = format
        }
        do {
            switch streamFormat {
            case .gzip:
                return try GzipArchive.unarchive(archive: data)
            case .bzip2:
                return try BZip2.decompress(data: data)
            case .xz:
                return try XZArchive.unarchive(archive: data)
            default:
                throw ArchiveError.unsupportedFormat
            }
        } catch let error as ArchiveError {
            throw error
        } catch {
            throw ArchiveError.failed("تعذّر فك الضغط — الملف قد يكون تالفًا.")
        }
    }

    private static func mapZipError(_ error: Error) -> ArchiveError {
        if let zipError = error as? ZipArchiveError {
            switch zipError {
            case .notAZip, .corrupt: return .corrupt
            case .encrypted: return .encryptedUnsupported
            case .passwordRequired: return .passwordRequired
            case .wrongPassword: return .wrongPassword
            case .entryNotFound: return .entryNotFound
            case .tooLarge, .zip64Unsupported: return .tooLarge
            case .unsupportedMethod: return .failed("طريقة الضغط المستخدمة في الـ ZIP غير مدعومة.")
            case .writeFailed: return .failed("تعذّر حفظ الملف المستخرج.")
            }
        }
        return .corrupt
    }

    private static func mapRARError(_ error: Error, passwordProvided: Bool = false) -> ArchiveError {
        if let archiveError = error as? ArchiveError {
            return archiveError
        }
        let ns = error as NSError
        if ns.domain == "URKErrorDomain" {
            switch ns.code {
            case 22: return .passwordRequired
            case 24: return .wrongPassword
            case 12, 13, 14: return passwordProvided ? .wrongPassword : .corrupt
            case 25: return .tooLarge
            default: break
            }
        }
        let text = ns.localizedDescription.lowercased()
        if text.contains("password") {
            if text.contains("incorrect") || text.contains("wrong") || text.contains("corrupt header") {
                return .wrongPassword
            }
            return .passwordRequired
        }
        return .failed(ns.localizedDescription)
    }

    private static func cleanPath(_ raw: String) -> String {
        var path = raw.replacingOccurrences(of: "\\", with: "/")
        while path.hasPrefix("./") { path.removeFirst(2) }
        while path.hasPrefix("/") { path.removeFirst() }
        while path.hasSuffix("/") { path.removeLast() }
        return path
    }

    private static func lastComponent(_ path: String) -> String {
        if let range = path.range(of: "/", options: .backwards) {
            return String(path[range.upperBound...])
        }
        return path
    }

    private static func boolValue(_ value: Any?) -> Bool {
        if let b = value as? Bool { return b }
        if let n = value as? NSNumber { return n.boolValue }
        return false
    }

    private static func int64Value(_ value: Any?) -> Int64? {
        if let n = value as? NSNumber { return n.int64Value }
        if let i = value as? Int64 { return i }
        if let i = value as? Int { return Int64(i) }
        return nil
    }

    static func uniqueURL(in directory: URL, name: String) -> URL {
        let fm = FileManager.default
        let ns = name as NSString
        let base = ns.deletingPathExtension
        let ext = ns.pathExtension
        var candidate = directory.appendingPathComponent(name)
        var index = 1
        while fm.fileExists(atPath: candidate.path) {
            let next = ext.isEmpty ? "\(base) (\(index))" : "\(base) (\(index)).\(ext)"
            candidate = directory.appendingPathComponent(next)
            index += 1
        }
        return candidate
    }
}
