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
                        dismissThen {
                            store.presentDownloadBrowser()
                        }
                    } label: {
                        Label("فتح متصفح التنزيل (يحفظ في المجلد الحالي)", systemImage: "globe")
                            .font(.subheadline.weight(.semibold))
                    }
                    Button {
                        dismissThen {
                            DocumentPicker.present(mode: .files, allowsMultiple: true) { urls in
                                store.importFiles(urls)
                            }
                        }
                    } label: {
                        Label("استيراد ملفات من الملفات", systemImage: "square.and.arrow.down")
                            .font(.subheadline.weight(.semibold))
                    }
                } header: {
                    Text("أسهل طريقة تجيب ملفات")
                } footer: {
                    Text("• «متصفح التنزيل»: افتح أي رابط تحميل (ZIP / RAR / أي ملف) والملف هيتحفظ فورًا جوه المجلد الحالي في «ملفاتي».\n• «استيراد ملفات»: اختار أي عدد من الملفات من Downloads أو غيرها وهتتنسخ جوه «ملفاتي».\n• من أي تطبيق تاني (الملفات، واتساب، تليجرام…): اضغط مطولًا على الملف ← مشاركة ← «ملفاتي» (أو Open in ملفاتي) — الملف هيتحفظ جوه التطبيق فورًا.")
                }

                Section {
                    Button {
                        pickFolder()
                    } label: {
                        Label("إضافة مجلد من الملفات…", systemImage: "folder.badge.plus")
                            .font(.subheadline.weight(.semibold))
                    }
                } header: {
                    Text("ربط مجلد (تعديل مباشر)")
                } footer: {
                    Text("اختار مجلد زي Downloads أو أي مجلد من تطبيق الملفات عشان تتصفح وتعدّل الملفات في مكانها مباشرة.\n\nملحوظة: في النسخ المثبتة يدويًا (Sideload) ممكن iOS يمنع تأكيد اختيار المجلد. لو ده حصل، استخدم «متصفح التنزيل» أو «استيراد ملفات» أو شارك الملف إلى «ملفاتي» — كلها شغالة دايمًا.")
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
        let storeRef = store
        dismiss()
        // Present the system picker from the root controller after the sheet
        // has finished dismissing; presenting from inside the sheet can break
        // confirmation on some iOS versions.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
            DocumentPicker.present(mode: .folder, allowsMultiple: false) { urls in
                guard let url = urls.first else { return }
                if let id = storeRef.addLocation(from: url) {
                    storeRef.openLocation(id: id)
                }
            }
        }
    }

    private func dismissThen(_ action: @escaping () -> Void) {
        dismiss()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: action)
    }
}
