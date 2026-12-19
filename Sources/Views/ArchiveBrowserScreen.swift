import SwiftUI
import UIKit

final class ArchiveBrowserModel: ObservableObject {
    let archiveURL: URL
    let format: ArchiveFormat?

    @Published var entries: [ArchiveEntry] = []
    @Published var loading = true
    @Published var loadError: String?
    @Published var needsPassword = false
    @Published var wrongPassword = false
    @Published var isExtracting = false
    @Published var progress: Double = 0
    @Published var operationMessage = ""
    @Published var errorMessage: String?

    init(archiveURL: URL) {
        self.archiveURL = archiveURL
        self.format = ArchiveService.format(for: archiveURL)
        load()
    }

    func load(password: String? = nil) {
        loading = true
        loadError = nil
        wrongPassword = false
        let url = archiveURL
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let list = try ArchiveService.listEntries(of: url, password: password)
                DispatchQueue.main.async {
                    self.entries = list
                    self.loading = false
                    self.needsPassword = false
                }
            } catch let error as ArchiveError {
                DispatchQueue.main.async {
                    self.loading = false
                    switch error {
                    case .passwordRequired:
                        self.needsPassword = true
                        self.wrongPassword = false
                    case .wrongPassword:
                        self.needsPassword = true
                        self.wrongPassword = true
                    default:
                        self.loadError = error.localizedDescription
                    }
                }
            } catch {
                DispatchQueue.main.async {
                    self.loading = false
                    self.loadError = error.localizedDescription
                }
            }
        }
    }

    func extractAll(password: String?, completion: @escaping (Result<URL, Error>) -> Void) {
        guard !isExtracting else { return }
        isExtracting = true
        progress = 0
        operationMessage = "جاري فك الضغط…"
        let url = archiveURL
        let parent = url.deletingLastPathComponent()
        let base = ArchiveService.outputBaseName(for: url)
        DispatchQueue.global(qos: .userInitiated).async {
            var destination: URL?
            do {
                let dest = ArchiveService.uniqueURL(in: parent, name: base)
                destination = dest
                try ArchiveService.extractAll(url, to: dest, password: password) { fraction in
                    DispatchQueue.main.async {
                        self.progress = fraction
                    }
                }
                DispatchQueue.main.async {
                    self.isExtracting = false
                    completion(.success(dest))
                }
            } catch {
                if let dest = destination {
                    try? FileManager.default.removeItem(at: dest)
                }
                DispatchQueue.main.async {
                    self.isExtracting = false
                    completion(.failure(error))
                }
            }
        }
    }

    func extractSelected(_ selected: [ArchiveEntry], password: String?, completion: @escaping (Result<(URL, Int), Error>) -> Void) {
        let files = selected.filter { !$0.isDirectory }
        guard !files.isEmpty, !isExtracting else { return }
        isExtracting = true
        progress = 0
        operationMessage = "جاري استخراج الملفات المحددة…"
        let url = archiveURL
        let parent = url.deletingLastPathComponent()
        let base = ArchiveService.outputBaseName(for: url)
        DispatchQueue.global(qos: .userInitiated).async {
            var destination: URL?
            do {
                let dest = ArchiveService.uniqueURL(in: parent, name: base + " - مستخرج")
                destination = dest
                try FileManager.default.createDirectory(at: dest, withIntermediateDirectories: true)
                let total = max(1, files.count)
                for (index, entry) in files.enumerated() {
                    let data = try ArchiveService.extractEntryData(entry, from: url, password: password)
                    if let target = ZipArchive.safeTarget(base: dest, relativePath: entry.path) {
                        try? FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                        do {
                            try data.write(to: target, options: .atomic)
                        } catch {
                            throw ArchiveError.failed("تعذّر حفظ الملف «\(entry.name)».")
                        }
                    }
                    DispatchQueue.main.async {
                        self.progress = Double(index + 1) / Double(total)
                    }
                }
                DispatchQueue.main.async {
                    self.isExtracting = false
                    completion(.success((dest, files.count)))
                }
            } catch {
                if let dest = destination {
                    try? FileManager.default.removeItem(at: dest)
                }
                DispatchQueue.main.async {
                    self.isExtracting = false
                    completion(.failure(error))
                }
            }
        }
    }

    func extractSingle(_ entry: ArchiveEntry, password: String?, completion: @escaping (Result<URL, Error>) -> Void) {
        guard !isExtracting else { return }
        isExtracting = true
        progress = 0
        operationMessage = "جاري استخراج «\(entry.name)»…"
        let url = archiveURL
        let parent = url.deletingLastPathComponent()
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let data = try ArchiveService.extractEntryData(entry, from: url, password: password)
                let target = ArchiveService.uniqueURL(in: parent, name: entry.name.isEmpty ? "ملف" : entry.name)
                do {
                    try data.write(to: target, options: .atomic)
                } catch {
                    throw ArchiveError.failed("تعذّر حفظ الملف المستخرج.")
                }
                DispatchQueue.main.async {
                    self.isExtracting = false
                    completion(.success(target))
                }
            } catch {
                DispatchQueue.main.async {
                    self.isExtracting = false
                    completion(.failure(error))
                }
            }
        }
    }

    func extractToTemp(_ entry: ArchiveEntry, password: String?, completion: @escaping (Result<URL, Error>) -> Void) {
        guard !isExtracting else { return }
        isExtracting = true
        progress = 0
        operationMessage = "جاري تجهيز المعاينة…"
        let url = archiveURL
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let data = try ArchiveService.extractEntryData(entry, from: url, password: password)
                let dir = FileManager.default.temporaryDirectory
                    .appendingPathComponent("MalfatiPreview", isDirectory: true)
                    .appendingPathComponent(UUID().uuidString, isDirectory: true)
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                let safeName = entry.name.isEmpty ? "ملف" : entry.name
                let fileURL = dir.appendingPathComponent(safeName)
                try data.write(to: fileURL, options: .atomic)
                DispatchQueue.main.async {
                    self.isExtracting = false
                    completion(.success(fileURL))
                }
            } catch {
                DispatchQueue.main.async {
                    self.isExtracting = false
                    completion(.failure(error))
                }
            }
        }
    }
}

private struct ArchiveDisplayRow: Identifiable {
    let id: String
    let name: String
    let path: String
    let isDirectory: Bool
    let entry: ArchiveEntry?
    let size: Int64?
    let encrypted: Bool
}

struct ArchiveBrowserScreen: View {
    let archiveURL: URL

    @StateObject private var model: ArchiveBrowserModel
    @State private var currentFolder = ""
    @State private var password = ""
    @State private var isSelecting = false
    @State private var selectedIDs: Set<String> = []
    @State private var entryPreview: PreviewTarget?
    @State private var resultAlert: ExtractResultAlert?
    @Environment(\.dismiss) private var dismiss

    private struct ExtractResultAlert: Identifiable {
        let id = UUID()
        let title: String
        let message: String
        let canOpenFolder: Bool
    }

    init(archiveURL: URL) {
        self.archiveURL = archiveURL
        _model = StateObject(wrappedValue: ArchiveBrowserModel(archiveURL: archiveURL))
    }

    private var passwordValue: String? {
        let trimmed = password
        return trimmed.isEmpty ? nil : trimmed
    }

    var body: some View {
        ZStack {
            Color(uiColor: .systemGroupedBackground).ignoresSafeArea()
            content
            if model.isExtracting {
                extractingOverlay
            }
        }
        .navigationTitle(archiveURL.lastPathComponent)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $entryPreview) { target in
            NavigationStack {
                ViewerScreen(url: target.url)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("تم") { entryPreview = nil }
                        }
                    }
            }
        }
        .alert(item: $resultAlert) { alert in
            if alert.canOpenFolder {
                return Alert(
                    title: Text(alert.title),
                    message: Text(alert.message),
                    primaryButton: .default(Text("فتح المجلد")) { dismiss() },
                    secondaryButton: .cancel(Text("تمام"))
                )
            }
            return Alert(
                title: Text(alert.title),
                message: Text(alert.message),
                dismissButton: .default(Text("تمام"))
            )
        }
        .alert("خطأ", isPresented: Binding(
            get: { model.errorMessage != nil },
            set: { if !$0 { model.errorMessage = nil } }
        )) {
            Button("تمام", role: .cancel) { model.errorMessage = nil }
        } message: {
            Text(model.errorMessage ?? "")
        }
    }

    // MARK: - Content states

    @ViewBuilder
    private var content: some View {
        if model.loading {
            VStack(spacing: 12) {
                ProgressView()
                Text("جاري قراءة الأرشيف…")
                    .font(.footnote)
                    .foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let error = model.loadError {
            VStack(spacing: 14) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 40, weight: .semibold))
                    .foregroundColor(.orange)
                Text("تعذّر فتح الأرشيف")
                    .font(.headline.weight(.bold))
                Text(error)
                    .font(.footnote)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 28)
                Button {
                    model.load(password: passwordValue)
                } label: {
                    Text("إعادة المحاولة")
                        .font(.footnote.weight(.bold))
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)
                        .background(Color.accentColor.opacity(0.14), in: Capsule())
                }
                .buttonStyle(.plain)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if model.needsPassword && model.entries.isEmpty {
            passwordState
        } else {
            archiveContent
        }
    }

    private var passwordState: some View {
        VStack(spacing: 18) {
            Image(systemName: "lock.fill")
                .font(.system(size: 44, weight: .semibold))
                .foregroundColor(.orange)
            Text("الأرشيف محمي بكلمة سر")
                .font(.headline.weight(.bold))
            VStack(spacing: 6) {
                SecureField("كلمة المرور", text: $password)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .submitLabel(.go)
                    .onSubmit {
                        if !password.isEmpty { model.load(password: password) }
                    }
                if model.wrongPassword {
                    Text("كلمة المرور غير صحيحة، جرّب تاني.")
                        .font(.caption)
                        .foregroundColor(.red)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.horizontal, 28)
            Button {
                model.load(password: password)
            } label: {
                Text("فتح الأرشيف")
                    .font(.subheadline.weight(.bold))
                    .frame(maxWidth: 240)
                    .padding(.vertical, 12)
                    .background(password.isEmpty ? Color.gray.opacity(0.4) : Color.accentColor, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .foregroundColor(.white)
            }
            .buttonStyle(.plain)
            .disabled(password.isEmpty)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, 20)
    }

    private var archiveContent: some View {
        VStack(spacing: 0) {
            header
            Divider().opacity(0.4)
            ScrollView {
                LazyVStack(spacing: 8) {
                    let rows = visibleRows
                    if rows.isEmpty {
                        VStack(spacing: 8) {
                            Image(systemName: "folder")
                                .font(.system(size: 34, weight: .medium))
                                .foregroundColor(.secondary)
                            Text(currentFolder.isEmpty ? "الأرشيف فاضي" : "المجلد فاضي")
                                .font(.footnote.weight(.semibold))
                                .foregroundColor(.secondary)
                        }
                        .padding(.top, 50)
                    } else {
                        ForEach(rows) { row in
                            archiveRow(row)
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.top, 12)
                .padding(.bottom, 24)
            }
            if isSelecting {
                selectionBar
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                if let format = model.format {
                    Text(format.displayName)
                        .font(.caption2.weight(.heavy))
                        .foregroundColor(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color(red: 0.78, green: 0.48, blue: 0.16), in: Capsule())
                }
                Text("\(fileCount) ملف • \(folderCount) مجلد")
                    .font(.caption)
                    .foregroundColor(.secondary)
                Spacer()
                if hasEncryptedEntries {
                    Label("فيه ملفات مشفرة", systemImage: "lock.fill")
                        .font(.caption2.weight(.semibold))
                        .foregroundColor(.orange)
                }
            }

            HStack(spacing: 10) {
                Button {
                    extractAll()
                } label: {
                    Label("استخراج الكل", systemImage: "square.and.arrow.down.on.square")
                        .font(.footnote.weight(.bold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .foregroundColor(.white)
                }
                .buttonStyle(.plain)

                Button {
                    isSelecting.toggle()
                    if !isSelecting { selectedIDs.removeAll() }
                } label: {
                    Label(isSelecting ? "إلغاء" : "تحديد", systemImage: isSelecting ? "xmark.circle" : "checkmark.circle")
                        .font(.footnote.weight(.bold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .foregroundColor(.primary)
                }
                .buttonStyle(.plain)
            }

            if !currentFolder.isEmpty {
                Button {
                    goUpFolder()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.bold))
                        Text(currentFolder)
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer(minLength: 0)
                        Text("رجوع")
                            .font(.caption2)
                            .foregroundColor(.accentColor)
                    }
                    .foregroundColor(.primary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 10)
        .padding(.bottom, 10)
        .background(Color(uiColor: .systemGroupedBackground))
    }

    private var selectionBar: some View {
        HStack(spacing: 12) {
            Text("تم تحديد \(selectedFileCount) ملف")
                .font(.footnote.weight(.semibold))
            Spacer()
            Button {
                extractSelectedEntries()
            } label: {
                Label("استخراج المحدد", systemImage: "square.and.arrow.down")
                    .font(.footnote.weight(.bold))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(selectedFileCount == 0 ? Color.gray.opacity(0.45) : Color.accentColor, in: Capsule())
                    .foregroundColor(.white)
            }
            .buttonStyle(.plain)
            .disabled(selectedFileCount == 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial)
        .overlay(alignment: .top) { Divider().opacity(0.4) }
    }

    private var extractingOverlay: some View {
        ZStack {
            Color.black.opacity(0.35).ignoresSafeArea()
            VStack(spacing: 14) {
                ProgressView(value: min(max(model.progress, 0), 1))
                    .progressViewStyle(.linear)
                    .frame(width: 220)
                    .tint(.accentColor)
                Text(model.operationMessage)
                    .font(.footnote.weight(.semibold))
                    .multilineTextAlignment(.center)
                Text("\(Int((min(max(model.progress, 0), 1)) * 100))%")
                    .font(.caption.monospacedDigit())
                    .foregroundColor(.secondary)
            }
            .padding(22)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .padding(.horizontal, 30)
        }
    }

    // MARK: - Derived data

    private var fileCount: Int {
        model.entries.filter { !$0.isDirectory }.count
    }

    private var folderCount: Int {
        let dirs = model.entries.filter { $0.isDirectory && !$0.path.isEmpty }.map { $0.path }
        return Set(dirs).count
    }

    private var hasEncryptedEntries: Bool {
        model.entries.contains { $0.encrypted }
    }

    private var selectedFileCount: Int {
        guard !selectedIDs.isEmpty else { return 0 }
        return model.entries.filter { selectedIDs.contains($0.id) && !$0.isDirectory }.count
    }

    private var visibleRows: [ArchiveDisplayRow] {
        let prefix = currentFolder
        var folderNames = Set<String>()
        var fileRows: [ArchiveDisplayRow] = []

        func registerFolder(_ name: String) {
            if !name.isEmpty { folderNames.insert(name) }
        }

        for entry in model.entries {
            let path = entry.path
            if !path.hasPrefix(prefix) { continue }
            let relative = String(path.dropFirst(prefix.count))
            if relative.isEmpty { continue }
            if entry.isDirectory {
                if !relative.contains("/") {
                    registerFolder(relative)
                } else if let first = relative.split(separator: "/", maxSplits: 1).first {
                    registerFolder(String(first))
                }
            } else if let slash = relative.firstIndex(of: "/") {
                registerFolder(String(relative[..<slash]))
            } else {
                fileRows.append(ArchiveDisplayRow(
                    id: entry.id,
                    name: entry.name.isEmpty ? relative : entry.name,
                    path: path,
                    isDirectory: false,
                    entry: entry,
                    size: entry.size,
                    encrypted: entry.encrypted
                ))
            }
        }

        let folderRows: [ArchiveDisplayRow] = folderNames.sorted { $0.localizedStandardCompare($1) == .orderedAscending }.map { name in
            ArchiveDisplayRow(
                id: "folder|\(prefix)\(name)",
                name: name,
                path: prefix + name + "/",
                isDirectory: true,
                entry: nil,
                size: nil,
                encrypted: false
            )
        }
        fileRows.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        return folderRows + fileRows
    }

    // MARK: - Row views

    private func archiveRow(_ row: ArchiveDisplayRow) -> some View {
        let isSelected = row.entry.map { selectedIDs.contains($0.id) } ?? false
        let kind: FileKind = row.isDirectory ? .folder : FileKind.kind(for: URL(fileURLWithPath: row.name), isDirectory: false)
        return HStack(spacing: 10) {
            if isSelecting && !row.isDirectory {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundColor(isSelected ? .accentColor : .secondary)
            }
            FileKindIcon(kind: kind, size: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(row.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.primary)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    if row.isDirectory {
                        Text("مجلد")
                    } else if let size = row.size {
                        Text(ByteCountFormatter.string(fromByteCount: size, countStyle: .file))
                    } else {
                        Text(kind.title)
                    }
                    if row.encrypted {
                        Label("مشفّر", systemImage: "lock.fill")
                            .foregroundColor(.orange)
                    }
                }
                .font(.caption2)
                .foregroundColor(.secondary)
            }
            Spacer(minLength: 0)
            if row.isDirectory {
                Image(systemName: "chevron.left")
                    .font(.caption.weight(.bold))
                    .foregroundColor(.secondary)
            } else if !isSelecting, let entry = row.entry {
                Menu {
                    Button {
                        previewEntry(entry)
                    } label: {
                        Label("معاينة", systemImage: "eye")
                    }
                    Button {
                        extractSingle(entry)
                    } label: {
                        Label("استخراج هذا الملف", systemImage: "square.and.arrow.down")
                    }
                    Button {
                        previewEntry(entry)
                    } label: {
                        Label("مشاركة بعد الاستخراج", systemImage: "square.and.arrow.up")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.footnote.weight(.bold))
                        .foregroundColor(.secondary)
                        .frame(width: 30, height: 34)
                        .contentShape(Rectangle())
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture {
            handleTap(row)
        }
    }

    // MARK: - Actions

    private func handleTap(_ row: ArchiveDisplayRow) {
        if row.isDirectory {
            currentFolder = row.path
            return
        }
        guard let entry = row.entry else { return }
        if isSelecting {
            if selectedIDs.contains(entry.id) {
                selectedIDs.remove(entry.id)
            } else {
                selectedIDs.insert(entry.id)
            }
        } else {
            previewEntry(entry)
        }
    }

    private func goUpFolder() {
        var trimmed = currentFolder
        while trimmed.hasSuffix("/") { trimmed.removeLast() }
        if let slash = trimmed.range(of: "/", options: .backwards) {
            currentFolder = String(trimmed[..<slash.lowerBound]) + "/"
        } else {
            currentFolder = ""
        }
    }

    private func previewEntry(_ entry: ArchiveEntry) {
        model.extractToTemp(entry, password: passwordValue) { result in
            switch result {
            case .success(let url):
                entryPreview = PreviewTarget(url: url)
            case .failure(let error):
                handleOperationError(error)
            }
        }
    }

    private func extractSingle(_ entry: ArchiveEntry) {
        model.extractSingle(entry, password: passwordValue) { result in
            switch result {
            case .success(let url):
                resultAlert = ExtractResultAlert(
                    title: "تم الاستخراج",
                    message: "تم استخراج «\(url.lastPathComponent)» بجوار الأرشيف.",
                    canOpenFolder: false
                )
            case .failure(let error):
                handleOperationError(error)
            }
        }
    }

    private func extractAll() {
        model.extractAll(password: passwordValue) { result in
            switch result {
            case .success(let destination):
                resultAlert = ExtractResultAlert(
                    title: "تم فك الضغط",
                    message: "تم استخراج \(fileCount) ملف إلى مجلد «\(destination.lastPathComponent)» بجوار الأرشيف.",
                    canOpenFolder: true
                )
            case .failure(let error):
                handleOperationError(error)
            }
        }
    }

    private func extractSelectedEntries() {
        let selected = model.entries.filter { selectedIDs.contains($0.id) && !$0.isDirectory }
        guard !selected.isEmpty else { return }
        model.extractSelected(selected, password: passwordValue) { result in
            switch result {
            case .success(let (destination, count)):
                selectedIDs.removeAll()
                isSelecting = false
                resultAlert = ExtractResultAlert(
                    title: "تم الاستخراج",
                    message: "تم استخراج \(count) ملف إلى مجلد «\(destination.lastPathComponent)» بجوار الأرشيف.",
                    canOpenFolder: true
                )
            case .failure(let error):
                handleOperationError(error)
            }
        }
    }

    private func handleOperationError(_ error: Error) {
        if let archiveError = error as? ArchiveError {
            switch archiveError {
            case .passwordRequired:
                model.entries = []
                model.needsPassword = true
                model.wrongPassword = false
                return
            case .wrongPassword:
                model.entries = []
                model.needsPassword = true
                model.wrongPassword = true
                return
            default:
                break
            }
        }
        model.errorMessage = error.localizedDescription
    }
}
