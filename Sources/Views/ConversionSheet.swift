import SwiftUI

struct ConversionSheet: View {
    let item: FileItem
    @EnvironmentObject private var store: FileStore
    @Environment(\.dismiss) private var dismiss

    private var options: [ConversionOption] {
        ConversionService.options(for: item)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 12) {
                        FileKindIcon(kind: item.kind, size: 42)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.name)
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(2)
                            Text(item.subtitle)
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                    .padding(.vertical, 2)
                }

                Section {
                    if options.isEmpty {
                        Text("مفيش تحويلات متاحة للملف ده.")
                            .font(.footnote)
                            .foregroundColor(.secondary)
                    } else {
                        ForEach(options) { option in
                            Button {
                                dismiss()
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                                    store.convert(item: item, to: option.target)
                                }
                            } label: {
                                Label(option.title, systemImage: icon(for: option.target))
                                    .font(.subheadline.weight(.semibold))
                            }
                        }
                    }
                } header: {
                    Text("اختر الصيغة الجديدة")
                } footer: {
                    Text("الملف الجديد هيتحفظ في نفس مجلد الملف الأصلي. بعض التحويلات بتاخد وقت حسب حجم الملف.")
                }
            }
            .navigationTitle("تحويل الصيغة")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("إلغاء") { dismiss() }
                }
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
    }

    private func icon(for target: ConversionTarget) -> String {
        switch target {
        case .jpeg, .png, .heic: return "photo"
        case .pdf: return "doc.richtext"
        case .mp4: return "film"
        case .m4a: return "music.note"
        case .zip: return "archivebox"
        case .txt: return "doc.text"
        }
    }
}
