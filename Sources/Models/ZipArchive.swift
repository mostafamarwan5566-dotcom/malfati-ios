import Compression
import Foundation

struct ZipEntryItem: Identifiable, Hashable {
    let index: Int
    let name: String
    let isDirectory: Bool
    let uncompressedSize: Int64
    let compressedSize: Int64
    let method: Int
    let encrypted: Bool
    let modified: Date?

    var id: Int { index }
}

enum ZipArchiveError: LocalizedError {
    case notAZip
    case corrupt
    case passwordRequired
    case wrongPassword
    case encrypted
    case unsupportedMethod(Int)
    case zip64Unsupported
    case tooLarge
    case writeFailed
    case entryNotFound

    var errorDescription: String? {
        switch self {
        case .notAZip: return "الملف ده مش أرشيف ZIP صالح."
        case .corrupt: return "أرشيف ZIP فيه بيانات تالفة."
        case .passwordRequired: return "أرشيف ZIP محمي بكلمة سر. اكتب كلمة المرور لفتحه."
        case .wrongPassword: return "كلمة المرور غير صحيحة."
        case .encrypted: return "نوع تشفير أرشيف ZIP ده غير مدعوم."
        case .unsupportedMethod: return "أرشيف ZIP يستخدم طريقة ضغط غير مدعومة."
        case .zip64Unsupported: return "أرشيفات ZIP64 الأكبر من 4 جيجابايت غير مدعومة حاليًا."
        case .tooLarge: return "الأرشيف أكبر من الحد المدعوم."
        case .writeFailed: return "تعذّر حفظ الملف المستخرج."
        case .entryNotFound: return "الملف مش موجود جوه الأرشيف."
        }
    }
}

enum ZipArchive {
    private struct ParsedEntry {
        let name: String
        let flags: UInt16
        let method: Int
        let crc: UInt32
        let compressedSize: Int
        let uncompressedSize: Int
        let localHeaderOffset: Int
        let dosTime: UInt16
        let dosDate: UInt16
        let aesStrength: Int?
        let aesActualMethod: Int?

        var isDirectory: Bool {
            name.hasSuffix("/")
        }
        var encrypted: Bool {
            (flags & 1) != 0 || method == 99 || (flags & 0x40) != 0
        }
        var isAES: Bool {
            method == 99 && aesStrength != nil
        }
        var strongEncryptOnly: Bool {
            (flags & 0x40) != 0 && method != 99
        }
    }

    // MARK: - Public API

    static func list(_ zipURL: URL) throws -> [ZipEntryItem] {
        let data = try readZipData(zipURL)
        let parsed = try parseEntries(data)
        return parsed.enumerated().map { index, entry in
            ZipEntryItem(
                index: index,
                name: entry.name,
                isDirectory: entry.isDirectory,
                uncompressedSize: Int64(entry.uncompressedSize),
                compressedSize: Int64(entry.compressedSize),
                method: entry.method,
                encrypted: entry.encrypted,
                modified: dosDate(entry.dosDate, entry.dosTime)
            )
        }
    }

    static func extractAll(zipURL: URL, to destination: URL, password: String? = nil, progress: ((Double) -> Void)? = nil) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: destination, withIntermediateDirectories: true)
        let data = try readZipData(zipURL)
        let entries = try parseEntries(data)
        guard !entries.isEmpty else {
            progress?(1)
            return
        }
        for (index, entry) in entries.enumerated() {
            defer { progress?(Double(index + 1) / Double(entries.count)) }
            let cleaned = entry.name.replacingOccurrences(of: "\\", with: "/")
            if cleaned.hasPrefix("__MACOSX/") || cleaned == "__MACOSX" { continue }
            let parts = cleaned.split(separator: "/").map(String.init)
            if parts.isEmpty || parts.contains("..") { continue }
            if parts.last == ".DS_Store" { continue }
            guard let target = safeTarget(base: destination, relativePath: cleaned) else { continue }
            if entry.isDirectory {
                try fm.createDirectory(at: target, withIntermediateDirectories: true)
                continue
            }
            if entry.compressedSize > 1024 * 1024 * 1024 * 2 || entry.uncompressedSize > 1024 * 1024 * 1024 * 4 {
                throw ZipArchiveError.tooLarge
            }
            let fileData = try payload(for: entry, in: data, password: password)
            try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            do {
                try fileData.write(to: target, options: .atomic)
            } catch {
                throw ZipArchiveError.writeFailed
            }
        }
    }

    static func entryData(index: Int, zipURL: URL, password: String? = nil) throws -> Data {
        let data = try readZipData(zipURL)
        let entries = try parseEntries(data)
        guard index >= 0, index < entries.count else {
            throw ZipArchiveError.entryNotFound
        }
        let entry = entries[index]
        if entry.isDirectory { return Data() }
        return try payload(for: entry, in: data, password: password)
    }

    static func entryData(named path: String, zipURL: URL, password: String? = nil) throws -> Data {
        let data = try readZipData(zipURL)
        let entries = try parseEntries(data)
        guard let entry = entries.first(where: { $0.name.replacingOccurrences(of: "\\", with: "/") == path }) else {
            throw ZipArchiveError.entryNotFound
        }
        if entry.isDirectory { return Data() }
        return try payload(for: entry, in: data, password: password)
    }

    // MARK: - Internals

    private static func readZipData(_ zipURL: URL) throws -> Data {
        do {
            return try Data(contentsOf: zipURL, options: [.mappedIfSafe])
        } catch {
            throw ZipArchiveError.corrupt
        }
    }

    static func safeTarget(base: URL, relativePath: String) -> URL? {
        let cleaned = relativePath.replacingOccurrences(of: "\\", with: "/")
        if cleaned.hasPrefix("/") { return nil }
        let parts = cleaned.split(separator: "/").map(String.init).filter { !$0.isEmpty && $0 != "." }
        guard !parts.isEmpty, !parts.contains("..") else { return nil }
        // Parts are validated (no "..", no absolute path), so appending them
        // keeps the target inside `base`. Do not use `standardizedFileURL`
        // prefix checks here: on iOS, existing directories and not-yet-created
        // files can standardize to different prefixes (/var vs /private/var),
        // which silently dropped every extracted entry.
        return parts.reduce(base) { $0.appendingPathComponent($1) }
    }

    private static func parseEntries(_ data: Data) throws -> [ParsedEntry] {
        let count = data.count
        guard count >= 22 else { throw ZipArchiveError.notAZip }
        let eocdSignature: UInt32 = 0x06054b50
        var eocdOffset: Int?
        let searchStart = max(0, count - 22 - 65535)
        var i = count - 22
        while i >= searchStart {
            if data.uint32LE(at: i) == eocdSignature {
                eocdOffset = i
                break
            }
            i -= 1
        }
        guard let eocd = eocdOffset else { throw ZipArchiveError.notAZip }
        let entryCount = Int(data.uint16LE(at: eocd + 10))
        let cdOffset = Int(data.uint32LE(at: eocd + 16))
        if entryCount == 0xFFFF || cdOffset == 0xFFFFFFFF {
            throw ZipArchiveError.zip64Unsupported
        }
        guard cdOffset >= 0, cdOffset <= count, entryCount >= 0, entryCount < 200_000 else {
            throw ZipArchiveError.corrupt
        }
        var entries: [ParsedEntry] = []
        entries.reserveCapacity(entryCount)
        var cursor = cdOffset
        for _ in 0..<entryCount {
            guard cursor + 46 <= count, data.uint32LE(at: cursor) == 0x02014b50 else {
                throw ZipArchiveError.corrupt
            }
            let flags = data.uint16LE(at: cursor + 8)
            let method = Int(data.uint16LE(at: cursor + 10))
            let dosTime = data.uint16LE(at: cursor + 12)
            let dosDate = data.uint16LE(at: cursor + 14)
            let crc = data.uint32LE(at: cursor + 16)
            let compressedSize = Int(data.uint32LE(at: cursor + 20))
            let uncompressedSize = Int(data.uint32LE(at: cursor + 24))
            let nameLength = Int(data.uint16LE(at: cursor + 28))
            let extraLength = Int(data.uint16LE(at: cursor + 30))
            let commentLength = Int(data.uint16LE(at: cursor + 32))
            let localOffset = Int(data.uint32LE(at: cursor + 42))
            if compressedSize == 0xFFFFFFFF || uncompressedSize == 0xFFFFFFFF || localOffset == 0xFFFFFFFF {
                throw ZipArchiveError.zip64Unsupported
            }
            let nameStart = cursor + 46
            guard nameStart + nameLength <= count else { throw ZipArchiveError.corrupt }
            let nameData = data.subdata(in: nameStart..<(nameStart + nameLength))
            let name: String
            if flags & 0x800 != 0 {
                name = String(data: nameData, encoding: .utf8) ?? String(decoding: nameData, as: UTF8.self)
            } else if let utf8 = String(data: nameData, encoding: .utf8) {
                name = utf8
            } else {
                name = String(data: nameData, encoding: .isoLatin1) ?? String(decoding: nameData, as: UTF8.self)
            }
            var aesStrength: Int?
            var aesActualMethod: Int?
            let extraStart = nameStart + nameLength
            let extraEnd = extraStart + extraLength
            if extraLength > 0, extraEnd <= count {
                var p = extraStart
                while p + 4 <= extraEnd {
                    let fieldID = data.uint16LE(at: p)
                    let fieldSize = Int(data.uint16LE(at: p + 2))
                    let bodyStart = p + 4
                    guard bodyStart + fieldSize <= extraEnd else { break }
                    if fieldID == 0x9901, fieldSize >= 7 {
                        aesStrength = Int(data.byte(at: bodyStart + 4))
                        aesActualMethod = Int(data.uint16LE(at: bodyStart + 5))
                    }
                    p = bodyStart + fieldSize
                }
            }
            entries.append(ParsedEntry(
                name: name,
                flags: flags,
                method: method,
                crc: crc,
                compressedSize: compressedSize,
                uncompressedSize: uncompressedSize,
                localHeaderOffset: localOffset,
                dosTime: dosTime,
                dosDate: dosDate,
                aesStrength: aesStrength,
                aesActualMethod: aesActualMethod
            ))
            cursor = nameStart + nameLength + extraLength + commentLength
        }
        return entries
    }

    private static func payload(for entry: ParsedEntry, in data: Data, password: String?) throws -> Data {
        let count = data.count
        let offset = entry.localHeaderOffset
        guard offset >= 0, offset + 30 <= count, data.uint32LE(at: offset) == 0x04034b50 else {
            throw ZipArchiveError.corrupt
        }
        let nameLength = Int(data.uint16LE(at: offset + 26))
        let extraLength = Int(data.uint16LE(at: offset + 28))
        let dataStart = offset + 30 + nameLength + extraLength
        let dataEnd = dataStart + entry.compressedSize
        guard dataStart >= 0, dataEnd <= count else { throw ZipArchiveError.corrupt }
        if entry.uncompressedSize == 0 && !entry.encrypted {
            return Data()
        }
        let compressed = data.subdata(in: dataStart..<dataEnd)

        if entry.strongEncryptOnly {
            throw ZipArchiveError.encrypted
        }

        var decryptedPayload = compressed
        var actualMethod = entry.method
        if entry.isAES {
            guard let rawPassword = password, !rawPassword.isEmpty else {
                throw ZipArchiveError.passwordRequired
            }
            guard let strength = entry.aesStrength, (1...3).contains(strength) else {
                throw ZipArchiveError.encrypted
            }
            let info = ZipEncryption.AESInfo(
                strength: strength,
                actualMethod: entry.aesActualMethod ?? 0
            )
            guard let decrypted = ZipEncryption.decryptAES(compressed, password: rawPassword, info: info) else {
                throw ZipArchiveError.wrongPassword
            }
            decryptedPayload = decrypted
            actualMethod = info.actualMethod
        } else if entry.encrypted {
            guard let rawPassword = password, !rawPassword.isEmpty else {
                throw ZipArchiveError.passwordRequired
            }
            let checkByte: UInt8
            if entry.flags & 0x08 != 0 {
                checkByte = UInt8((entry.dosTime >> 8) & 0xFF)
            } else {
                checkByte = UInt8((entry.crc >> 24) & 0xFF)
            }
            guard let decrypted = ZipEncryption.decryptZipCrypto(compressed, password: rawPassword, checkByte: checkByte) else {
                throw ZipArchiveError.wrongPassword
            }
            decryptedPayload = decrypted
        }

        if entry.uncompressedSize == 0 && decryptedPayload.isEmpty {
            return Data()
        }

        let result: Data
        switch actualMethod {
        case 0:
            if decryptedPayload.count >= entry.uncompressedSize {
                result = Data(decryptedPayload.prefix(entry.uncompressedSize))
            } else {
                result = decryptedPayload
            }
        case 8:
            guard let inflated = inflateRaw(decryptedPayload, expectedSize: entry.uncompressedSize) else {
                throw entry.encrypted ? ZipArchiveError.wrongPassword : ZipArchiveError.corrupt
            }
            result = inflated
        case 99:
            throw ZipArchiveError.encrypted
        default:
            throw ZipArchiveError.unsupportedMethod(actualMethod)
        }

        if entry.encrypted && entry.crc != 0 {
            let actualCRC = ZipEncryption.crc32(result)
            if actualCRC != entry.crc {
                throw ZipArchiveError.wrongPassword
            }
        }
        return result
    }

    private static func inflateRaw(_ compressed: Data, expectedSize: Int) -> Data? {
        if expectedSize == 0 { return Data() }
        if expectedSize > 512 * 1024 * 1024 { return nil }
        var output = Data(count: expectedSize)
        let decoded: Int = output.withUnsafeMutableBytes { outPtr -> Int in
            compressed.withUnsafeBytes { inPtr -> Int in
                guard let outBase = outPtr.bindMemory(to: UInt8.self).baseAddress,
                      let inBase = inPtr.bindMemory(to: UInt8.self).baseAddress else {
                    return 0
                }
                return compression_decode_buffer(outBase, expectedSize, inBase, compressed.count, nil, COMPRESSION_ZLIB)
            }
        }
        if decoded == expectedSize {
            return output
        }
        // Some encoders produce slightly different stream endings; retry with a larger buffer.
        let larger = expectedSize + 4096
        var out2 = Data(count: larger)
        let decoded2: Int = out2.withUnsafeMutableBytes { outPtr -> Int in
            compressed.withUnsafeBytes { inPtr -> Int in
                guard let outBase = outPtr.bindMemory(to: UInt8.self).baseAddress,
                      let inBase = inPtr.bindMemory(to: UInt8.self).baseAddress else {
                    return 0
                }
                return compression_decode_buffer(outBase, larger, inBase, compressed.count, nil, COMPRESSION_ZLIB)
            }
        }
        if decoded2 >= expectedSize {
            return out2.prefix(expectedSize)
        }
        if decoded > 0 {
            return output.prefix(decoded)
        }
        return nil
    }

    private static func dosDate(_ date: UInt16, _ time: UInt16) -> Date? {
        guard date != 0 else { return nil }
        var components = DateComponents()
        components.year = 1980 + Int((date >> 9) & 0x7F)
        components.month = Int((date >> 5) & 0x0F)
        components.day = Int(date & 0x1F)
        components.hour = Int((time >> 11) & 0x1F)
        components.minute = Int((time >> 5) & 0x3F)
        components.second = Int(time & 0x1F) * 2
        return Calendar(identifier: .gregorian).date(from: components)
    }
}

private extension Data {
    func byte(at offset: Int) -> UInt8 {
        guard offset >= 0, offset < count else { return 0 }
        return self[startIndex + offset]
    }

    func uint16LE(at offset: Int) -> UInt16 {
        guard offset >= 0, offset + 2 <= count else { return 0 }
        let base = startIndex + offset
        return UInt16(self[base]) | (UInt16(self[base + 1]) << 8)
    }

    func uint32LE(at offset: Int) -> UInt32 {
        guard offset >= 0, offset + 4 <= count else { return 0 }
        let base = startIndex + offset
        return UInt32(self[base])
            | (UInt32(self[base + 1]) << 8)
            | (UInt32(self[base + 2]) << 16)
            | (UInt32(self[base + 3]) << 24)
    }
}
