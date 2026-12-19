import SwiftUI

struct MoveDestinationView: View {
    let item: FileItem
    @EnvironmentObject private var store: FileStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            MoveFolderList(directory: store.rootDirectory, rootDirectory: store.rootDirectory, movingItem: item) { destination in
                store.move(item: item, to: destination)
                dismiss()
            }
            .navigationTitle("نقل إلى…")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("إلغاء") { dismiss() }
                }
            }
        }
    }
}

private struct MoveFolderList: View {
    let directory: URL
    let rootDirectory: URL
    let movingItem: FileItem
    let onMove: (URL) -> Void

    private var displayName: String {
        directory.standardizedFileURL == rootDirectory.standardizedFileURL ? "ملفاتي" : directory.lastPathComponent
    }

    private var isCurrentParent: Bool {
        directory.standardizedFileURL == movingItem.url.deletingLastPathComponent().standardizedFileURL
    }

    private var subdirectories: [URL] {
        let fm = FileManager.default
        let urls = (try? fm.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        )) ?? []
        let movingPath = movingItem.url.standardizedFileURL.path
        return urls.filter { url in
            let isDir = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            if !isDir { return false }
            if movingItem.isDirectory {
                let path = url.standardizedFileURL.path
                if path == movingPath || path.hasPrefix(movingPath + "/") { return false }
            }
            return true
        }.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    var body: some View {
        List {
            Section {
                Button {
                    onMove(directory)
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "folder.fill.badge.plus")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundColor(.accentColor)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(isCurrentParent ? "ده مكان الملف الحالي" : "النقل إلى «\(displayName)»")
                                .font(.subheadline.weight(.semibold))
                                .foregroundColor(isCurrentParent ? .secondary : .primary)
                            if !isCurrentParent {
                                Text(directory.path)
                                    .font(.caption2.monospaced())
                                    .foregroundColor(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                        }
                    }
                    .padding(.vertical, 2)
                }
                .disabled(isCurrentParent)
            }

            Section("المجلدات الفرعية") {
                if subdirectories.isEmpty {
                    Text("لا توجد مجلدات فرعية هنا.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                } else {
                    ForEach(subdirectories, id: \.self) { sub in
                        NavigationLink(value: sub) {
                            HStack(spacing: 10) {
                                FileKindIcon(kind: .folder, size: 32)
                                Text(sub.lastPathComponent)
                                    .font(.subheadline.weight(.semibold))
                                    .lineLimit(1)
                            }
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationDestination(for: URL.self) { destination in
            MoveFolderList(directory: destination, rootDirectory: rootDirectory, movingItem: movingItem, onMove: onMove)
        }
    }
}
