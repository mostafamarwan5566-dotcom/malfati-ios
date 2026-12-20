import SwiftUI

struct TrashView: View {
    @EnvironmentObject private var store: FileStore
    @Environment(\.dismiss) private var dismiss
    @State private var confirmEmpty = false
    @State private var pendingPermanentDelete: TrashItem?

    var body: some View {
        NavigationStack {
            ZStack {
                Color(uiColor: .systemGroupedBackground).ignoresSafeArea()
                if store.trashItems.isEmpty {
                    emptyState
                } else {
                    ScrollView {
                        LazyVStack(spacing: 8) {
                            ForEach(store.trashItems) { item in
                                trashRow(item)
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.top, 10)
                        .padding(.bottom, 24)
                    }
                }
            }
            .navigationTitle("سلة المحذوفات")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("تم") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    if !store.trashItems.isEmpty {
                        Button("إفراغ") { confirmEmpty = true }
                            .foregroundColor(.red)
                    }
                }
            }
            .confirmationDialog("إفراغ سلة المحذوفات؟", isPresented: $confirmEmpty, titleVisibility: .visible) {
                Button("حذف الكل نهائيًا", role: .destructive) {
                    store.emptyTrash()
                }
                Button("إلغاء", role: .cancel) {}
            } message: {
                Text("العناصر دي هتتحذف نهائيًا ومش هينفع ترجعها.")
            }
            .alert("حذف نهائي؟", isPresented: Binding(
                get: { pendingPermanentDelete != nil },
                set: { if !$0 { pendingPermanentDelete = nil } }
            )) {
                Button("حذف نهائي", role: .destructive) {
                    if let item = pendingPermanentDelete {
                        store.deleteTrashItemPermanently(item)
                    }
                    pendingPermanentDelete = nil
                }
                Button("إلغاء", role: .cancel) { pendingPermanentDelete = nil }
            } message: {
                Text("«\(pendingPermanentDelete?.name ?? "")» هيتحذف نهائيًا ومش هينفع ترجعه.")
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(Color.accentColor.opacity(0.12))
                    .frame(width: 96, height: 96)
                Image(systemName: "trash")
                    .font(.system(size: 38, weight: .semibold))
                    .foregroundColor(.accentColor)
            }
            Text("سلة المحذوفات فاضية")
                .font(.headline.weight(.bold))
            Text("الملفات اللي بتحذفها بتتنقل هنا لمدة 30 يوم وتقدر تستعيدها في أي وقت.")
                .font(.footnote)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 34)
        }
    }

    private func trashRow(_ item: TrashItem) -> some View {
        let url = URL(fileURLWithPath: item.name)
        let kind = FileKind.kind(for: url, isDirectory: item.isDirectory)
        let originalName = URL(fileURLWithPath: item.originalDirectory).lastPathComponent
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                FileKindIcon(kind: kind, size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.name)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    Text(item.isDirectory ? "مجلد" : ByteCountFormatter.string(fromByteCount: item.size, countStyle: .file))
                        .font(.caption2)
                        .foregroundColor(.secondary)
                    Text("من «\(originalName.isEmpty ? "ملفاتي" : originalName)» • \(FileItem.dateFormatter.string(from: item.deletedAt))")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 10) {
                Button {
                    store.restoreTrashItem(item)
                } label: {
                    Label("استعادة", systemImage: "arrow.uturn.backward")
                        .font(.footnote.weight(.bold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(Color.accentColor.opacity(0.14), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                        .foregroundColor(.accentColor)
                }
                .buttonStyle(.plain)

                Button {
                    pendingPermanentDelete = item
                } label: {
                    Label("حذف نهائي", systemImage: "trash")
                        .font(.footnote.weight(.bold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(Color.red.opacity(0.10), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                        .foregroundColor(.red)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(12)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}
