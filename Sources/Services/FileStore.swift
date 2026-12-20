import Combine
import Foundation
import UIKit

struct SavedLocation: Codable, Identifiable, Equatable {
    let id: UUID
    var name: String
    var bookmark: Data
}

struct ResolvedLocation: Identifiable {
    let id: UUID
    let name: String
    let url: URL
}

struct SharePayload: Identifiable {
    let id = UUID()
    let items: [URL]
}

struct MultiMoveTarget: Identifiable {
    let id = UUID()
    let items: [FileItem]
}

struct TrashItem: Codable, Identifiable {
    let id: UUID
    var name: String
    var originalDirectory: String
    var deletedAt: Date
    var size: Int64
    var isDirectory: Bool
    var storedName: String
}

final class FileStore: ObservableObject {
    enum SortKey: String, CaseIterable, Identifiable {
        case name
        case date
        case size
        case kind

        var id: String { rawValue }

        var title: String {
            switch self {
            case .name: return "الاسم"
            case .date: return "التاريخ"
            case .size: return "الحجم"
            case .kind: return "النوع"
            }
        }
    }

    @Published var directoryStack: [URL] = []
    @Published private(set) var items: [FileItem] = []
    @Published var sortKey: SortKey = .name
    @Published var ascending = true
    @Published var searchText = ""

    @Published var toastMessage: String?
    @Published var busyMessage: String?
    @Published var busyProgress: Double?

    @Published var previewTarget: PreviewTarget?
    @Published var infoItem: FileItem?
    @Published var shareTarget: SharePayload?
    @Published var renameTarget: FileItem?
    @Published var renameText: String = ""
    @Published var deleteTargets: [FileItem] = []
    @Published var moveTarget: FileItem?
    @Published var moveSelectionTarget: MultiMoveTarget?
    @Published var showLocationsSheet = false
    @Published var showTrashSheet = false
    @Published var showDownloadBrowser = false
    @Published private(set) var savedLocations: [SavedLocation] = []
    @Published private(set) var locationsRevision = 0
    @Published var locationAlertMessage: String?
    @Published private(set) var trashItems: [TrashItem] = []

    @Published var isSelecting = false
    @Published var selectedURLs: Set<URL> = []

    @Published var zipPromptItems: [FileItem]?
    @Published var zipPromptPassword: String = ""
    @Published var conversionTarget: FileItem?

    let rootDirectory: URL
    private var toastWorkItem: DispatchWorkItem?
    private var resolvedLocations: [UUID: URL] = [:]
    private var activeScopedURLs: [URL] = []
    private(set) var currentLocationID: UUID?
    private var currentLocationName = "ملفاتي"
    private let locationsDefaultsKey = "malfati.savedLocations.v1"
    private let supportDirectory: URL
    private let trashDirectory: URL
    private var trashIndexURL: URL { supportDirectory.appendingPathComponent("trash.json") }

    init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        rootDirectory = docs
        try? FileManager.default.createDirectory(at: docs, withIntermediateDirectories: true)
        supportDirectory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Malfati", isDirectory: true)
        trashDirectory = supportDirectory.appendingPathComponent("Trash", isDirectory: true)
        try? FileManager.default.createDirectory(at: trashDirectory, withIntermediateDirectories: true)
        directoryStack = [docs]
        cleanupTempPreviews()
        loadSavedLocations()
        loadTrash()
        refresh()
    }

    deinit {
        for url in activeScopedURLs {
            url.stopAccessingSecurityScopedResource()
        }
    }

    var currentDirectory: URL {
        directoryStack.last ?? currentRootDirectory
    }

    var currentRootDirectory: URL {
        if let id = currentLocationID, let url = resolvedLocations[id] {
            return url
        }
        return rootDirectory
    }

    var canGoBack: Bool {
        directoryStack.count > 1
    }

    var isAtRoot: Bool {
        directoryStack.count <= 1
    }

    var isExternalLocation: Bool {
        currentLocationID != nil
    }

    var currentTitle: String {
        if directoryStack.count <= 1 {
            return currentLocationName
        }
        return currentDirectory.lastPathComponent
    }

    var currentSubtitle: String {
        if isExternalLocation {
            return "مجلد من تطبيق الملفات — تعديل مباشر"
        }
        return "الملفات المحفوظة على الآيفون"
    }

    var externalLocations: [ResolvedLocation] {
        savedLocations.compactMap { saved in
            guard let url = resolvedLocations[saved.id] else { return nil }
            return ResolvedLocation(id: saved.id, name: saved.name, url: url)
        }
    }

    var visibleItems: [FileItem] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return items }
        return items.filter { item in
            item.name.localizedStandardContains(query) || item.kind.title.localizedStandardContains(query)
        }
    }

    // MARK: - Loading

    func refresh() {
        let dir = currentDirectory
        let keys: [URLResourceKey] = [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey, .creationDateKey]
        let urls = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])) ?? []
        var loaded = urls.compactMap { FileItem.load(url: $0) }
        sort(&loaded)
        items = loaded
        if !selectedURLs.isEmpty {
            selectedURLs = selectedURLs.intersection(Set(loaded.map { $0.url }))
        }
    }

    // MARK: - Selection

    var selectedItems: [FileItem] {
        items.filter { selectedURLs.contains($0.url) }
    }

    func beginSelection(with item: FileItem? = nil) {
        isSelecting = true
        selectedURLs = []
        if let item = item {
            selectedURLs = [item.url]
        }
    }

    func endSelection() {
        isSelecting = false
        selectedURLs = []
    }

    func isSelected(_ item: FileItem) -> Bool {
        selectedURLs.contains(item.url)
    }

    func toggleSelection(_ item: FileItem) {
        if selectedURLs.contains(item.url) {
            selectedURLs.remove(item.url)
        } else {
            selectedURLs.insert(item.url)
        }
    }

    func selectAllVisible() {
        selectedURLs = Set(visibleItems.map { $0.url })
    }

    func shareSelected() {
        let urls = selectedItems.map { $0.url }
        guard !urls.isEmpty else { return }
        shareTarget = SharePayload(items: urls)
    }

    func moveSelected() {
        let list = selectedItems
        guard !list.isEmpty else { return }
        moveSelectionTarget = MultiMoveTarget(items: list)
    }

    func requestZipSelected() {
        let list = selectedItems
        guard !list.isEmpty else { return }
        requestZip(for: list)
    }

    func requestDeleteSelected() {
        let list = selectedItems
        guard !list.isEmpty else { return }
        deleteTargets = list
    }

    func setSort(_ key: SortKey) {
        if sortKey == key {
            ascending.toggle()
        } else {
            sortKey = key
            ascending = true
        }
        var copy = items
        sort(&copy)
        items = copy
    }

    private func sort(_ list: inout [FileItem]) {
        let ascending = self.ascending
        let key = self.sortKey
        list.sort { a, b in
            if a.isDirectory != b.isDirectory {
                return a.isDirectory
            }
            let result: ComparisonResult
            switch key {
            case .name:
                result = a.name.localizedStandardCompare(b.name)
            case .date:
                let da = a.modified ?? .distantPast
                let db = b.modified ?? .distantPast
                result = da == db ? .orderedSame : (da < db ? .orderedAscending : .orderedDescending)
            case .size:
                result = a.size == b.size ? .orderedSame : (a.size < b.size ? .orderedAscending : .orderedDescending)
            case .kind:
                result = a.kind.title.localizedStandardCompare(b.kind.title)
            }
            if result == .orderedSame {
                return a.name.localizedStandardCompare(b.name) == .orderedAscending
            }
            return ascending ? result == .orderedAscending : result == .orderedDescending
        }
    }

    // MARK: - Navigation

    func openDirectory(_ url: URL) {
        searchText = ""
        endSelection()
        directoryStack.append(url)
        refresh()
    }

    func goBack() {
        guard canGoBack else { return }
        searchText = ""
        endSelection()
        directoryStack.removeLast()
        refresh()
    }

    func goToRoot() {
        searchText = ""
        endSelection()
        directoryStack = [currentRootDirectory]
        refresh()
    }

    // MARK: - Locations (Downloads / folders from Files app)

    private func loadSavedLocations() {
        guard let data = UserDefaults.standard.data(forKey: locationsDefaultsKey),
              let decoded = try? JSONDecoder().decode([SavedLocation].self, from: data) else {
            return
        }
        var kept: [SavedLocation] = []
        resolvedLocations.removeAll()
        for var saved in decoded {
            var stale = false
            guard let url = try? URL(resolvingBookmarkData: saved.bookmark, options: [], relativeTo: nil, bookmarkDataIsStale: &stale) else {
                continue
            }
            // For folders provided by the local Files provider,
            // startAccessingSecurityScopedResource() can legitimately return
            // false even though the folder is accessible. Keep the location.
            if url.startAccessingSecurityScopedResource() {
                activeScopedURLs.append(url)
            }
            if stale, let refreshed = try? url.bookmarkData(options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil) {
                saved.bookmark = refreshed
            }
            kept.append(saved)
            resolvedLocations[saved.id] = url
        }
        savedLocations = kept
        if kept.count != decoded.count {
            persistLocations()
        }
    }

    private func persistLocations() {
        if let data = try? JSONEncoder().encode(savedLocations) {
            UserDefaults.standard.set(data, forKey: locationsDefaultsKey)
        }
        locationsRevision += 1
    }

    @discardableResult
    func addLocation(from url: URL) -> UUID? {
        if let existing = externalLocations.first(where: { $0.url.standardizedFileURL.path == url.standardizedFileURL.path }) {
            return existing.id
        }
        let scoped = url.startAccessingSecurityScopedResource()
        do {
            let bookmark = try url.bookmarkData(options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil)
            let name = url.lastPathComponent.isEmpty ? "مجلد" : url.lastPathComponent
            let saved = SavedLocation(id: UUID(), name: name, bookmark: bookmark)
            savedLocations.append(saved)
            resolvedLocations[saved.id] = url
            if scoped { activeScopedURLs.append(url) }
            persistLocations()
            return saved.id
        } catch {
            if scoped { url.stopAccessingSecurityScopedResource() }
            locationAlertMessage = "تعذّر حفظ إذن المجلد «\(url.lastPathComponent)»: \(error.localizedDescription)"
            return nil
        }
    }

    func removeLocation(id: UUID) {
        guard let index = savedLocations.firstIndex(where: { $0.id == id }) else { return }
        if let url = resolvedLocations[id], activeScopedURLs.contains(url) {
            url.stopAccessingSecurityScopedResource()
            activeScopedURLs.removeAll { $0 == url }
        }
        resolvedLocations.removeValue(forKey: id)
        savedLocations.remove(at: index)
        persistLocations()
        if currentLocationID == id {
            currentLocationID = nil
            currentLocationName = "ملفاتي"
            directoryStack = [rootDirectory]
            searchText = ""
            refresh()
        }
    }

    func openLocation(id: UUID?) {
        searchText = ""
        endSelection()
        if let id = id, let url = resolvedLocations[id] {
            currentLocationID = id
            currentLocationName = savedLocations.first(where: { $0.id == id })?.name ?? url.lastPathComponent
            directoryStack = [url]
        } else {
            currentLocationID = nil
            currentLocationName = "ملفاتي"
            directoryStack = [rootDirectory]
        }
        showLocationsSheet = false
        refresh()
    }

    // MARK: - Preview / share / info

    func presentPreview(for url: URL) {
        previewTarget = PreviewTarget(url: url)
    }

    func presentShare(for url: URL) {
        shareTarget = SharePayload(items: [url])
    }

    // MARK: - Trash

    private func directorySize(_ url: URL) -> Int64 {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) else { return 0 }
        if !isDir.boolValue {
            return Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
        var total: Int64 = 0
        if let enumerator = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey], options: [.skipsHiddenFiles]) {
            for case let child as URL in enumerator {
                let values = try? child.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
                if values?.isRegularFile == true {
                    total += Int64(values?.fileSize ?? 0)
                }
            }
        }
        return total
    }

    private func loadTrash() {
        guard let data = try? Data(contentsOf: trashIndexURL),
              let decoded = try? JSONDecoder().decode([TrashItem].self, from: data) else {
            trashItems = []
            return
        }
        let fm = FileManager.default
        let cutoff = Date().addingTimeInterval(-30 * 24 * 60 * 60)
        var kept: [TrashItem] = []
        for var item in decoded {
            let stored = trashDirectory.appendingPathComponent(item.storedName)
            if item.deletedAt < cutoff || !fm.fileExists(atPath: stored.path) {
                if item.deletedAt < cutoff { try? fm.removeItem(at: stored) }
                continue
            }
            kept.append(item)
        }
        trashItems = kept.sorted { $0.deletedAt > $1.deletedAt }
        if kept.count != decoded.count {
            persistTrash()
        }
    }

    private func persistTrash() {
        if let data = try? JSONEncoder().encode(trashItems) {
            try? data.write(to: trashIndexURL, options: .atomic)
        }
    }

    private func moveToTrash(_ item: FileItem) -> Bool {
        let fm = FileManager.default
        guard fm.fileExists(atPath: item.url.path) else { return false }
        try? fm.createDirectory(at: trashDirectory, withIntermediateDirectories: true)
        let storedName = "\(UUID().uuidString)-\(item.name)"
        let dest = trashDirectory.appendingPathComponent(storedName)
        do {
            try fm.moveItem(at: item.url, to: dest)
        } catch {
            do {
                try fm.copyItem(at: item.url, to: dest)
                try fm.removeItem(at: item.url)
            } catch {
                return false
            }
        }
        let record = TrashItem(
            id: UUID(),
            name: item.name,
            originalDirectory: item.url.deletingLastPathComponent().path,
            deletedAt: Date(),
            size: directorySize(dest),
            isDirectory: item.isDirectory,
            storedName: storedName
        )
        trashItems.insert(record, at: 0)
        return true
    }

    func restoreTrashItem(_ item: TrashItem) {
        let fm = FileManager.default
        let source = trashDirectory.appendingPathComponent(item.storedName)
        guard fm.fileExists(atPath: source.path) else {
            trashItems.removeAll { $0.id == item.id }
            persistTrash()
            showToast("العنصر مش موجود في سلة المحذوفات.")
            return
        }
        var directory = URL(fileURLWithPath: item.originalDirectory, isDirectory: true)
        var isDir: ObjCBool = false
        if !(fm.fileExists(atPath: directory.path, isDirectory: &isDir) && isDir.boolValue) {
            directory = currentDirectory
        }
        let target = ArchiveService.uniqueURL(in: directory, name: item.name)
        do {
            try fm.moveItem(at: source, to: target)
            trashItems.removeAll { $0.id == item.id }
            persistTrash()
            refresh()
            showToast("تم استعادة «\(item.name)»")
        } catch {
            showToast("تعذّر الاستعادة: \(error.localizedDescription)")
        }
    }

    func deleteTrashItemPermanently(_ item: TrashItem) {
        let stored = trashDirectory.appendingPathComponent(item.storedName)
        try? FileManager.default.removeItem(at: stored)
        trashItems.removeAll { $0.id == item.id }
        persistTrash()
        showToast("تم الحذف نهائيًا")
    }

    func emptyTrash() {
        for item in trashItems {
            try? FileManager.default.removeItem(at: trashDirectory.appendingPathComponent(item.storedName))
        }
        trashItems = []
        persistTrash()
        showToast("تم إفراغ سلة المحذوفات")
    }

    func presentDownloadBrowser() {
        showDownloadBrowser = true
    }

    // MARK: - Folder creation

    func createFolder() {
        let url = ArchiveService.uniqueURL(in: currentDirectory, name: "مجلد جديد")
        do {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            refresh()
            showToast("تم إنشاء مجلد جديد")
        } catch {
            showToast("تعذّر إنشاء المجلد.")
        }
    }

    // MARK: - Importing

    func importFiles(_ urls: [URL], openFirst: Bool = false) {
        guard !urls.isEmpty else { return }
        let destDir = currentDirectory
        busyMessage = "جاري استيراد الملفات…"
        busyProgress = 0
        DispatchQueue.global(qos: .userInitiated).async {
            let fm = FileManager.default
            var imported = 0
            var firstError: String?
            var firstDestination: URL?
            for (index, source) in urls.enumerated() {
                let scoped = source.startAccessingSecurityScopedResource()
                let name = source.lastPathComponent.isEmpty ? "ملف" : source.lastPathComponent
                let dest = ArchiveService.uniqueURL(in: destDir, name: name)
                do {
                    try fm.copyItem(at: source, to: dest)
                    imported += 1
                    if firstDestination == nil { firstDestination = dest }
                } catch {
                    if firstError == nil { firstError = error.localizedDescription }
                }
                if scoped { source.stopAccessingSecurityScopedResource() }
                DispatchQueue.main.async {
                    self.busyProgress = Double(index + 1) / Double(urls.count)
                }
            }
            DispatchQueue.main.async {
                self.busyMessage = nil
                self.busyProgress = nil
                self.refresh()
                if let error = firstError, imported == 0 {
                    self.showToast("تعذّر الاستيراد: \(error)")
                } else if let error = firstError {
                    self.showToast("تم استيراد \(imported) ملف، وتعذّر ملف: \(error)")
                } else {
                    self.showToast("تم استيراد \(imported) ملف")
                }
                if openFirst, let dest = firstDestination {
                    self.previewTarget = PreviewTarget(url: dest)
                }
            }
        }
    }

    func handleOpenURL(_ url: URL) {
        guard url.isFileURL else { return }
        let std = url.standardizedFileURL.path
        let root = rootDirectory.standardizedFileURL.path
        if std == root || std.hasPrefix(root + "/") {
            refresh()
        } else {
            importFiles([url], openFirst: true)
        }
    }

    // MARK: - Rename

    func beginRename(_ item: FileItem) {
        renameText = item.name
        renameTarget = item
    }

    func commitRename() {
        guard let item = renameTarget else { return }
        let newName = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
        renameTarget = nil
        guard !newName.isEmpty, newName != item.name else { return }
        if newName.contains("/") || newName.contains(":") || newName == "." || newName == ".." {
            showToast("الاسم غير صالح.")
            return
        }
        let dest = item.url.deletingLastPathComponent().appendingPathComponent(newName)
        if FileManager.default.fileExists(atPath: dest.path) {
            showToast("الاسم «\(newName)» مستخدم بالفعل.")
            return
        }
        do {
            try FileManager.default.moveItem(at: item.url, to: dest)
            refresh()
            showToast("تم تغيير الاسم")
        } catch {
            showToast("تعذّر تغيير الاسم: \(error.localizedDescription)")
        }
    }

    // MARK: - Delete

    func requestDelete(_ item: FileItem) {
        deleteTargets = [item]
    }

    func confirmDelete() {
        let targets = deleteTargets
        deleteTargets = []
        guard !targets.isEmpty else { return }
        var moved = 0
        for item in targets where moveToTrash(item) {
            moved += 1
        }
        persistTrash()
        let deletedURLs = Set(targets.map { $0.url })
        selectedURLs.subtract(deletedURLs)
        if isSelecting && selectedItems.isEmpty {
            isSelecting = false
        }
        refresh()
        if moved == targets.count {
            if targets.count == 1 {
                showToast("تم نقل «\(targets[0].name)» إلى سلة المحذوفات")
            } else {
                showToast("تم نقل \(moved) عناصر إلى سلة المحذوفات")
            }
        } else if moved > 0 {
            showToast("تم نقل \(moved) من \(targets.count) عناصر إلى السلة")
        } else {
            showToast("تعذّر نقل العناصر إلى سلة المحذوفات.")
        }
    }

    // MARK: - Duplicate

    func duplicate(_ item: FileItem) {
        let fm = FileManager.default
        let dir = item.url.deletingLastPathComponent()
        let ns = item.name as NSString
        let base = ns.deletingPathExtension
        let ext = ns.pathExtension
        var candidate = base + " نسخة" + (ext.isEmpty ? "" : "." + ext)
        var counter = 1
        while fm.fileExists(atPath: dir.appendingPathComponent(candidate).path) {
            counter += 1
            candidate = "\(base) نسخة \(counter)" + (ext.isEmpty ? "" : "." + ext)
        }
        let dest = dir.appendingPathComponent(candidate)
        do {
            try fm.copyItem(at: item.url, to: dest)
            refresh()
            showToast("تم إنشاء نسخة")
        } catch {
            showToast("تعذّر النسخ: \(error.localizedDescription)")
        }
    }

    // MARK: - Move

    func move(item: FileItem, to destinationDir: URL) {
        move(items: [item], to: destinationDir)
    }

    func move(items: [FileItem], to destinationDir: URL) {
        let fm = FileManager.default
        let destStd = destinationDir.standardizedFileURL.path
        var moved = 0
        var firstError: String?
        for item in items {
            let srcStd = item.url.standardizedFileURL.path
            if destStd == item.url.deletingLastPathComponent().standardizedFileURL.path { continue }
            if item.isDirectory && (destStd == srcStd || destStd.hasPrefix(srcStd + "/")) {
                firstError = "لا يمكن نقل المجلد «\(item.name)» داخل نفسه."
                continue
            }
            let target = ArchiveService.uniqueURL(in: destinationDir, name: item.name)
            do {
                try fm.moveItem(at: item.url, to: target)
                moved += 1
            } catch {
                if firstError == nil { firstError = error.localizedDescription }
            }
        }
        if moved > 0 {
            let movedURLs = Set(items.map { $0.url })
            selectedURLs.subtract(movedURLs)
            if isSelecting && selectedItems.isEmpty {
                isSelecting = false
            }
            refresh()
        }
        if let error = firstError, moved == 0 {
            showToast("تعذّر النقل: \(error)")
        } else if let error = firstError {
            showToast("تم نقل \(moved) عنصر، وتعذّر بعض العناصر: \(error)")
        } else if moved > 0 {
            let name = destinationDir.standardizedFileURL == rootDirectory.standardizedFileURL ? "ملفاتي" : destinationDir.lastPathComponent
            showToast(moved == 1 ? "تم النقل إلى «\(name)»" : "تم نقل \(moved) عناصر إلى «\(name)»")
        }
    }

    // MARK: - Zip creation

    func requestZip(for selected: [FileItem]) {
        guard !selected.isEmpty else { return }
        zipPromptPassword = ""
        zipPromptItems = selected
    }

    func cancelZipPrompt() {
        zipPromptItems = nil
        zipPromptPassword = ""
    }

    func confirmZipPrompt() {
        let items = zipPromptItems ?? []
        let password = zipPromptPassword
        zipPromptItems = nil
        zipPromptPassword = ""
        guard !items.isEmpty else { return }
        createZip(for: items, password: password.isEmpty ? nil : password)
    }

    func createZip(for selected: [FileItem], password: String? = nil) {
        guard !selected.isEmpty else { return }
        let dir = currentDirectory
        let zipName: String
        if selected.count == 1 {
            let item = selected[0]
            let base = item.isDirectory ? item.name : (item.name as NSString).deletingPathExtension
            zipName = (base.isEmpty ? "أرشيف" : base) + ".zip"
        } else {
            zipName = "ملفات.zip"
        }
        let zipURL = ArchiveService.uniqueURL(in: dir, name: zipName)
        let urls = selected.map { $0.url }
        busyMessage = password == nil ? "جاري ضغط الملفات…" : "جاري ضغط الملفات بكلمة سر…"
        busyProgress = 0
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                try ZipWriter.zip(items: urls, to: zipURL, password: password) { fraction in
                    DispatchQueue.main.async {
                        self.busyProgress = fraction
                    }
                }
                DispatchQueue.main.async {
                    self.busyMessage = nil
                    self.busyProgress = nil
                    self.endSelection()
                    self.refresh()
                    self.showToast(password == nil ? "تم إنشاء \(zipURL.lastPathComponent)" : "تم إنشاء \(zipURL.lastPathComponent) بكلمة سر")
                }
            } catch {
                try? FileManager.default.removeItem(at: zipURL)
                DispatchQueue.main.async {
                    self.busyMessage = nil
                    self.busyProgress = nil
                    self.showToast("تعذّر الضغط: \(error.localizedDescription)")
                }
            }
        }
    }

    // MARK: - Conversion

    func convert(item: FileItem, to target: ConversionTarget) {
        conversionTarget = nil
        guard ConversionService.options(for: item).contains(where: { $0.target == target }) else { return }
        busyMessage = target.busyMessage
        busyProgress = nil
        let dir = item.url.deletingLastPathComponent()
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let output = try ConversionService.convert(url: item.url, to: target, destinationDirectory: dir) { fraction in
                    DispatchQueue.main.async {
                        self.busyProgress = fraction
                    }
                }
                DispatchQueue.main.async {
                    self.busyMessage = nil
                    self.busyProgress = nil
                    self.refresh()
                    self.showToast("تم إنشاء \(output.lastPathComponent)")
                }
            } catch {
                DispatchQueue.main.async {
                    self.busyMessage = nil
                    self.busyProgress = nil
                    self.showToast("تعذّر التحويل: \(error.localizedDescription)")
                }
            }
        }
    }

    // MARK: - Misc

    func cleanupTempPreviews() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("MalfatiPreview", isDirectory: true)
        try? FileManager.default.removeItem(at: dir)
    }

    func showToast(_ text: String) {
        toastMessage = text
        toastWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            self?.toastMessage = nil
        }
        toastWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.2, execute: item)
    }
}
