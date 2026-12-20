import SwiftUI

struct LocationsSheetView: View {
    @EnvironmentObject private var store: FileStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    locationRow(
                        title: "ملفاتي",
                        subtitle: "مساحة التطبيق — ظاهرة كمان في تطبيق الملفات",
                        selected: store.currentLocationID == nil
                    ) {
                        store.openLocation(id: nil)
                    }
                } header: {
                    Text("مواقع التطبيق")
                }

                Section {
                    if store.externalLocations.isEmpty {
                        VStack(alignment: .leading, spacing: 5) {
                            Text("مفيش مجلدات مضافة لسه")
                                .font(.footnote.weight(.semibold))
                            Text("ضيف مجلد Downloads أو أي مجلد من تطبيق الملفات (On My iPhone أو iCloud Drive) وهتقدر تتصفح ملفاته وتفك ضغط وتعدّل وتنقل من هنا مباشرة.")
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.vertical, 2)
                    } else {
                        ForEach(store.externalLocations) { location in
                            Button {
                                store.openLocation(id: location.id)
                            } label: {
                                HStack(spacing: 12) {
                                    FileKindIcon(kind: .folder, size: 36)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(location.name)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundColor(.primary)
                                            .lineLimit(1)
                                        Text("مجلد من تطبيق الملفات")
                                            .font(.caption2)
                                            .foregroundColor(.secondary)
                                    }
                                    Spacer(minLength: 0)
                                    if store.currentLocationID == location.id {
                                        Image(systemName: "checkmark.circle.fill")
                                            .foregroundColor(.accentColor)
                                    }
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    store.removeLocation(id: location.id)
                                } label: {
                                    Label("إزالة", systemImage: "trash")
                                }
                            }
                        }
                    }
                } header: {
                    Text("مجلدات من تطبيق الملفات")
                } footer: {
                    Text("اضغط على المجلد لفتحه. الملفات هتفضل في مكانها الأصلي (Downloads مثلاً) وأي استخراج أو تعديل أو نقل هيحصل عليها مباشرة.")
                }

                Section {
                    Button {
                        pickFolder()
                    } label: {
                        Label("إضافة مجلد من الملفات…", systemImage: "folder.badge.plus")
                            .font(.subheadline.weight(.semibold))
                    }
                } footer: {
                    Text("اختار من تطبيق الملفات المجلد اللي فيه ملفاتك زي Downloads أو أي مجلد تاني. iOS بيطلب إذنك مرة واحدة وبعدها المجلد يفضل محفوظ. (ممكن تختار أكتر من مجلد مرة واحدة لو حبيت.)")
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("المواقع")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("تم") { dismiss() }
                }
            }
            .alert("إضافة مجلد", isPresented: Binding(
                get: { store.locationAlertMessage != nil },
                set: { if !$0 { store.locationAlertMessage = nil } }
            )) {
                Button("تمام", role: .cancel) { store.locationAlertMessage = nil }
            } message: {
                Text(store.locationAlertMessage ?? "")
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
    }

    private func locationRow(title: String, subtitle: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                FileKindIcon(kind: .folder, size: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.primary)
                    Text(subtitle)
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
                Spacer(minLength: 0)
                if selected {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(.accentColor)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func pickFolder() {
        DocumentPicker.present(mode: .folder, allowsMultiple: false) { urls in
            guard let url = urls.first else { return }
            if let id = store.addLocation(from: url) {
                // Jump straight into the picked folder (and close this sheet).
                store.openLocation(id: id)
            }
        }
    }
}
