import SwiftUI

struct FileBrowserView: View {
    @EnvironmentObject private var store: FileStore
    @FocusState private var searchFocused: Bool

    var body: some View {
        ZStack {
            Color(uiColor: .systemGroupedBackground).ignoresSafeArea()

            VStack(spacing: 0) {
                topBar
                searchBar
                if store.visibleItems.isEmpty {
                    emptyState
                } else {
                    fileList
                }
            }

            if let message = store.busyMessage {
                busyOverlay(message)
            }

            if let toast = store.toastMessage {
                toastView(toast)
            }
        }
        .sheet(item: $store.previewTarget, onDismiss: { store.refresh() }) { target in
            PreviewSheet(url: target.url)
        }
        .sheet(item: $store.infoItem) { item in
            InfoSheetView(item: item)
        }
        .sheet(item: $store.moveTarget) { item in
            MoveDestinationView(item: item).environmentObject(store)
        }
        .sheet(item: $store.shareTarget) { target in
            ActivityView(items: [target.url])
        }
        .sheet(isPresented: $store.showLocationsSheet) {
            LocationsSheetView().environmentObject(store)
        }
        .alert("إعادة تسمية", isPresented: Binding(
            get: { store.renameTarget != nil },
            set: { if !$0 { store.renameTarget = nil } }
        )) {
            TextField("الاسم الجديد", text: $store.renameText)
            Button("حفظ") { store.commitRename() }
            Button("إلغاء", role: .cancel) { store.renameTarget = nil }
        }
        .alert("حذف «\(store.deleteTarget?.name ?? "")»؟", isPresented: Binding(
            get: { store.deleteTarget != nil },
            set: { if !$0 { store.deleteTarget = nil } }
        )) {
            Button("حذف", role: .destructive) { store.confirmDelete() }
            Button("إلغاء", role: .cancel) { store.deleteTarget = nil }
        } message: {
            Text("سيتم حذف العنصر نهائيًا ولا يمكن التراجع عن الحذف.")
        }
    }

    // MARK: - Top bar

    private var topBar: some View {
        HStack(spacing: 10) {
            if store.canGoBack {
                Button {
                    store.goBack()
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(.primary)
                        .frame(width: 38, height: 38)
                        .background(Color(uiColor: .secondarySystemGroupedBackground), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("رجوع")
            } else {
                Button {
                    store.showLocationsSheet = true
                } label: {
                    ZStack(alignment: .bottomTrailing) {
                        Image(systemName: "folder.fill")
                            .font(.system(size: 21, weight: .semibold))
                            .foregroundColor(.accentColor)
                            .frame(width: 38, height: 38)
                            .background(Color.accentColor.opacity(0.12), in: Circle())
                        Image(systemName: "chevron.down")
                            .font(.system(size: 8, weight: .heavy))
                            .foregroundColor(.white)
                            .padding(3)
                            .background(Color.accentColor, in: Circle())
                            .offset(x: 1, y: 1)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("المواقع")
            }

            VStack(alignment: .leading, spacing: 1) {
                Text(store.currentTitle)
                    .font(.title3.weight(.heavy))
                    .lineLimit(1)
                Text(store.isAtRoot ? store.currentSubtitle : "\(store.items.count) عنصر)")
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 0)

            Menu {
                Button {
                    pickFiles()
                } label: {
                    Label("استيراد ملفات", systemImage: "square.and.arrow.down")
                }
                Button {
                    pickFolder()
                } label: {
                    Label("استيراد مجلد", systemImage: "folder.badge.plus")
                }
                Button {
                    store.openInFilesApp()
                } label: {
                    Label("فتح «ملفاتي» في تطبيق الملفات", systemImage: "folder")
                }
                Divider()
                Button {
                    store.createFolder()
                } label: {
                    Label("إنشاء مجلد جديد", systemImage: "folder.fill.badge.plus")
                }
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundColor(.white)
                    .frame(width: 38, height: 38)
                    .background(Color.accentColor, in: Circle())
            }

            Menu {
                ForEach(FileStore.SortKey.allCases) { key in
                    Button {
                        store.setSort(key)
                    } label: {
                        HStack {
                            Text(key.title)
                            Spacer()
                            if store.sortKey == key {
                                Image(systemName: store.ascending ? "chevron.up" : "chevron.down")
                            }
                        }
                    }
                }
            } label: {
                Image(systemName: "arrow.up.arrow.down")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(.primary)
                    .frame(width: 38, height: 38)
                    .background(Color(uiColor: .secondarySystemGroupedBackground), in: Circle())
            }
            .accessibilityLabel("ترتيب")
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
        .padding(.bottom, 6)
    }

    // MARK: - Search

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundColor(.secondary)
            TextField("ابحث في المجلد الحالي", text: $store.searchText)
                .font(.subheadline)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .focused($searchFocused)
            if !store.searchText.isEmpty {
                Button {
                    store.searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    // MARK: - File list

    private var fileList: some View {
        ScrollView {
            LazyVStack(spacing: 8) {
                ForEach(store.visibleItems) { item in
                    fileRow(item)
                        .onTapGesture {
                            if item.isDirectory {
                                store.openDirectory(item.url)
                            } else {
                                store.presentPreview(for: item.url)
                            }
                        }
                        .contextMenu {
                            menuItems(for: item)
                        }
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 4)
            .padding(.bottom, 26)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private func fileRow(_ item: FileItem) -> some View {
        HStack(spacing: 12) {
            FileKindIcon(kind: item.kind, size: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.primary)
                    .lineLimit(1)
                Text(item.subtitle + (item.isDirectory ? " • \(item.modifiedText)" : ""))
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            Menu {
                menuItems(for: item)
            } label: {
                Image(systemName: "ellipsis")
                    .font(.footnote.weight(.bold))
                    .foregroundColor(.secondary)
                    .frame(width: 30, height: 36)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if item.isDirectory {
                Image(systemName: "chevron.left")
                    .font(.caption.weight(.bold))
                    .foregroundColor(.secondary)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private func menuItems(for item: FileItem) -> some View {
        if !item.isDirectory {
            Button {
                store.presentPreview(for: item.url)
            } label: {
                Label("معاينة", systemImage: "eye")
            }
            Button {
                store.presentShare(for: item.url)
            } label: {
                Label("مشاركة", systemImage: "square.and.arrow.up")
            }
            Divider()
        }
        Button {
            store.beginRename(item)
        } label: {
            Label("إعادة تسمية", systemImage: "pencil")
        }
        Button {
            store.duplicate(item)
        } label: {
            Label("إنشاء نسخة", systemImage: "doc.on.doc")
        }
        Button {
            store.moveTarget = item
        } label: {
            Label("نقل إلى…", systemImage: "folder")
        }
        Button {
            store.createZip(for: [item])
        } label: {
            Label("ضغط إلى ZIP", systemImage: "archivebox")
        }
        Button {
            store.infoItem = item
        } label: {
            Label("معلومات", systemImage: "info.circle")
        }
        Divider()
        Button(role: .destructive) {
            store.requestDelete(item)
        } label: {
            Label("حذف", systemImage: "trash")
        }
    }

    // MARK: - Empty state

    private var emptyState: some View {
        VStack(spacing: 14) {
            Spacer()
            ZStack {
                Circle()
                    .fill(Color.accentColor.opacity(0.12))
                    .frame(width: 96, height: 96)
                Image(systemName: store.searchText.isEmpty ? "folder.badge.plus" : "magnifyingglass")
                    .font(.system(size: 40, weight: .semibold))
                    .foregroundColor(.accentColor)
            }
            if store.searchText.isEmpty {
                Text("المجلد فاضي")
                    .font(.headline.weight(.bold))
                Text("استورد ملفاتك من تطبيق «الملفات» (ZIP / RAR / أي ملف)، أو افتح مجلد «ملفاتي» جوه تطبيق الملفات وانقل إليه ملفاتك بسهولة.")
                    .font(.footnote)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 28)
                HStack(spacing: 10) {
                    Button {
                        pickFiles()
                    } label: {
                        Label("استيراد ملفات", systemImage: "square.and.arrow.down")
                            .font(.footnote.weight(.bold))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 11)
                            .background(Color.accentColor, in: Capsule())
                            .foregroundColor(.white)
                    }
                    .buttonStyle(.plain)
                    Button {
                        store.openInFilesApp()
                    } label: {
                        Label("فتح في الملفات", systemImage: "folder")
                            .font(.footnote.weight(.bold))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 11)
                            .background(Color.primary.opacity(0.08), in: Capsule())
                            .foregroundColor(.primary)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, 4)
                Button {
                    store.showLocationsSheet = true
                } label: {
                    Label("إضافة مجلد من الملفات (Downloads…) أو مجلد جديد", systemImage: "folder.badge.plus")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(.accentColor)
                        .padding(.top, 2)
                }
                .buttonStyle(.plain)
            } else {
                Text("مفيش نتائج لـ «\(store.searchText)»")
                    .font(.headline.weight(.bold))
                Text("جرّب كلمة بحث تانية أو امسح البحث.")
                    .font(.footnote)
                    .foregroundColor(.secondary)
            }
            Spacer()
            Spacer()
        }
        .padding(.horizontal, 20)
    }

    // MARK: - Overlays

    private func busyOverlay(_ message: String) -> some View {
        ZStack {
            Color.black.opacity(0.35).ignoresSafeArea()
            VStack(spacing: 14) {
                if let progress = store.busyProgress {
                    ProgressView(value: min(max(progress, 0), 1))
                        .progressViewStyle(.linear)
                        .frame(width: 200)
                    Text("\(Int(min(max(progress, 0), 1) * 100))%")
                        .font(.caption.monospacedDigit())
                        .foregroundColor(.secondary)
                } else {
                    ProgressView()
                }
                Text(message)
                    .font(.footnote.weight(.semibold))
                    .multilineTextAlignment(.center)
            }
            .padding(22)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .padding(.horizontal, 40)
        }
        .transition(.opacity)
    }

    private func toastView(_ message: String) -> some View {
        VStack {
            Spacer()
            Text(message)
                .font(.footnote.weight(.semibold))
                .foregroundColor(.white)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 16)
                .padding(.vertical, 11)
                .background(Color.black.opacity(0.84), in: Capsule())
                .padding(.horizontal, 24)
                .padding(.bottom, 28)
        }
        .transition(.opacity)
    }

    private func pickFiles() {
        DocumentPicker.present(mode: .files, allowsMultiple: true) { urls in
            store.importFiles(urls)
        }
    }

    private func pickFolder() {
        DocumentPicker.present(mode: .folder, allowsMultiple: true) { urls in
            store.importFiles(urls)
        }
    }
}
