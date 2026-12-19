import Foundation
import UIKit

struct PreviewTarget: Identifiable {
    let id = UUID()
    let url: URL
}

struct FileItem: Identifiable {
    let url: URL
    let name: String
    let isDirectory: Bool
    let size: Int64
    let modified: Date?
    let created: Date?
    let kind: FileKind

    var id: URL { url }

    var sizeText: String {
        ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
    }

    var modifiedText: String {
        guard let modified = modified else { return "—" }
        return FileItem.dateFormatter.string(from: modified)
    }

    var subtitle: String {
        if isDirectory {
            return "مجلد"
        }
        return "\(kind.title) • \(sizeText)"
    }

    static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }()

    static func load(url: URL) -> FileItem? {
        let fm = FileManager.default
        guard let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey, .creationDateKey]) else {
            // Still attempt a basic item if metadata read fails (e.g. permission).
            return nil
        }
        let isDirectory = values.isDirectory ?? false
        var size: Int64 = 0
        if isDirectory {
            size = 0
        } else {
            if let fileSize = values.fileSize {
                size = Int64(fileSize)
            } else if let attrs = try? fm.attributesOfItem(atPath: url.path), let number = attrs[.size] as? NSNumber {
                size = number.int64Value
            }
        }
        return FileItem(
            url: url,
            name: url.lastPathComponent,
            isDirectory: isDirectory,
            size: size,
            modified: values.contentModificationDate,
            created: values.creationDate,
            kind: FileKind.kind(for: url, isDirectory: isDirectory)
        )
    }
}
