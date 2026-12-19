import SwiftUI

struct InfoSheetView: View {
    let item: FileItem
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 14) {
                        FileKindIcon(kind: item.kind, size: 58)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(item.name)
                                .font(.headline.weight(.bold))
                                .lineLimit(3)
                            Text(item.kind.title)
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                }

                Section("معلومات") {
                    infoRow("النوع", item.kind.title)
                    if !item.isDirectory {
                        infoRow("الحجم", "\(item.sizeText) (\(item.size) بايت)")
                    }
                    infoRow("تاريخ الإنشاء", item.created.map { FileItem.dateFormatter.string(from: $0) } ?? "—")
                    infoRow("آخر تعديل", item.modifiedText)
                    infoRow("المسار", item.url.path, mono: true)
                }

                if !item.isDirectory {
                    Section {
                        ShareLink(item: item.url) {
                            Label("مشاركة الملف", systemImage: "square.and.arrow.up")
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("معلومات")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("تم") { dismiss() }
                }
            }
        }
    }

    private func infoRow(_ label: String, _ value: String, mono: Bool = false) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(label)
                .font(.caption)
                .foregroundColor(.secondary)
            Spacer(minLength: 10)
            Text(value)
                .font(mono ? .caption2.monospaced() : .caption)
                .multilineTextAlignment(.trailing)
                .textSelection(.enabled)
        }
    }
}
