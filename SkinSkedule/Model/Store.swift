import Foundation
import Combine

/// Everything the app keeps, as small files: one per product, category and day, plus one per picture.
/// The files live in the app's iCloud folder when iCloud is on (so the iPhone and the Mac share them),
/// and in a folder on the device when it isn't. Nothing else is stored anywhere.
@MainActor
final class Store: ObservableObject {
    nonisolated static let containerID = "iCloud.com.lightwave.skinskedule"

    @Published private(set) var products: [UUID: Product] = [:]
    @Published private(set) var categories: [UUID: ProductCategory] = [:]
    @Published private(set) var days: [String: DayLog] = [:]
    @Published private(set) var settings = AppSettings()
    @Published private(set) var usingICloud = false
    @Published private(set) var loaded = false
    /// Goes up whenever files changed on disk, so pictures on screen load again.
    @Published private(set) var fileTick = 0

    private let files = StoreFiles()
    private var query: NSMetadataQuery?
    private var observers: [NSObjectProtocol] = []
    private var queryObservers: [NSObjectProtocol] = []
    private var reloadTask: Task<Void, Never>?
    private var reactionWork: [String: Task<Void, Never>] = [:]
    /// Counts every change made here, so a folder read that started before a change is thrown away and redone.
    private var mutations = 0

    init() {
        observers.append(NotificationCenter.default.addObserver(
            forName: .NSUbiquityIdentityDidChange, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.start() }
            })
        start()
    }

    // MARK: Start-up

    /// Finds the folder (iCloud or on the device), reads everything, and starts watching for changes from other devices.
    func start() {
        stopWatching()
        Task { [weak self] in
            guard let files = self?.files else { return }
            let (cloud, snapshot) = await files.open()
            guard let self else { return }
            self.apply(snapshot)
            self.usingICloud = cloud
            self.loaded = true
            if cloud { self.startWatching() }
        }
    }

    private func apply(_ s: StoreFiles.Snapshot) {
        products = s.products
        categories = s.categories
        var merged = s.days
        // A reaction note still being typed isn't in its file yet: keep what's on screen.
        for day in reactionWork.keys {
            if let typing = days[day] {
                var log = merged[day] ?? DayLog(day: day)
                log.reaction = typing.reaction
                merged[day] = log.isEmpty ? nil : log
            } else if var log = merged[day] {
                log.reaction = ""
                merged[day] = log.isEmpty ? nil : log
            }
        }
        days = merged
        settings = s.settings
        fileTick &+= 1
    }

    private func startWatching() {
        let q = NSMetadataQuery()
        q.searchScopes = [NSMetadataQueryUbiquitousDocumentsScope]
        q.predicate = NSPredicate(format: "%K LIKE '*'", NSMetadataItemFSNameKey)
        for name in [Notification.Name.NSMetadataQueryDidFinishGathering, .NSMetadataQueryDidUpdate] {
            queryObservers.append(NotificationCenter.default.addObserver(forName: name, object: q, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.scheduleReload() }
            })
        }
        q.start()
        query = q
    }

    private func stopWatching() {
        query?.stop()
        query = nil
        for observer in queryObservers { NotificationCenter.default.removeObserver(observer) }
        queryObservers = []
        reloadTask?.cancel()
    }

    /// Reads the files again a moment after they change (changes arrive in bursts).
    private func scheduleReload() {
        reloadTask?.cancel()
        reloadTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 600_000_000)
            guard !Task.isCancelled, let self else { return }
            let before = self.mutations
            let snapshot = await self.files.snapshot()
            guard !Task.isCancelled else { return }
            // Something changed here while the folder was being read: read again instead.
            if self.mutations != before { self.scheduleReload(); return }
            self.apply(snapshot)
        }
    }

    // MARK: Products

    var sortedProducts: [Product] {
        products.values.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    var sortedCategories: [ProductCategory] {
        categories.values.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    func categoryName(_ id: UUID?) -> String? {
        guard let id, let c = categories[id] else { return nil }
        return c.name
    }

    /// Saves a product. `newPhoto` replaces its picture; `removePhoto` takes the picture away.
    func save(_ product: Product, newPhoto: Data? = nil, removePhoto: Bool = false) {
        mutations += 1
        var p = product
        let oldFile = products[p.id]?.photoFile
        if let newPhoto {
            let name = UUID().uuidString + ".img"
            p.photoFile = name
            files.write(newPhoto, folder: .photos, name: name)
            if let oldFile { files.delete(folder: .photos, name: oldFile) }
        } else if removePhoto {
            p.photoFile = nil
            if let oldFile { files.delete(folder: .photos, name: oldFile) }
        }
        products[p.id] = p
        files.write(p, folder: .products, name: p.id.uuidString + ".json")
        fileTick &+= 1
    }

    /// Deletes a product, its picture, and its marks on every day.
    func delete(_ product: Product) {
        mutations += 1
        products[product.id] = nil
        files.delete(folder: .products, name: product.id.uuidString + ".json")
        if let f = product.photoFile { files.delete(folder: .photos, name: f) }
        for (key, log) in days where log.productIDs.contains(product.id) {
            var changed = log
            changed.productIDs.removeAll { $0 == product.id }
            store(changed, key: key)
        }
    }

    // MARK: Categories

    @discardableResult
    func addCategory(named name: String) -> ProductCategory? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let existing = categories.values.first(where: { $0.name.caseInsensitiveCompare(trimmed) == .orderedSame }) {
            return existing
        }
        mutations += 1
        let c = ProductCategory(name: trimmed)
        categories[c.id] = c
        files.write(c, folder: .categories, name: c.id.uuidString + ".json")
        return c
    }

    func rename(_ category: ProductCategory, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, var c = categories[category.id] else { return }
        mutations += 1
        c.name = trimmed
        categories[c.id] = c
        files.write(c, folder: .categories, name: c.id.uuidString + ".json")
    }

    /// Deletes a category. Its products stay, with no category.
    func delete(_ category: ProductCategory) {
        mutations += 1
        categories[category.id] = nil
        files.delete(folder: .categories, name: category.id.uuidString + ".json")
        for var p in products.values where p.categoryID == category.id {
            p.categoryID = nil
            products[p.id] = p
            files.write(p, folder: .products, name: p.id.uuidString + ".json")
        }
    }

    // MARK: Days

    func used(on day: String) -> [Product] {
        (days[day]?.productIDs ?? []).compactMap { products[$0] }
    }

    func isUsed(_ id: UUID, on day: String) -> Bool {
        days[day]?.productIDs.contains(id) ?? false
    }

    func toggle(_ id: UUID, on day: String) {
        var log = days[day] ?? DayLog(day: day)
        if let i = log.productIDs.firstIndex(of: id) {
            log.productIDs.remove(at: i)
        } else {
            log.productIDs.append(id)
        }
        store(log, key: day)
    }

    /// Keeps the reaction note for a day. The file is written a moment after she stops typing.
    func setReaction(_ text: String, on day: String) {
        var log = days[day] ?? DayLog(day: day)
        guard log.reaction != text else { return }
        mutations += 1
        log.reaction = text
        days[day] = log.isEmpty ? nil : log
        reactionWork[day]?.cancel()
        reactionWork[day] = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 800_000_000)
            guard !Task.isCancelled, let self else { return }
            self.reactionWork[day] = nil
            self.writeDay(self.days[day], key: day)
        }
    }

    /// Writes any reaction note that is still waiting (called when the app goes to the background).
    func flush() {
        let waiting = reactionWork
        reactionWork = [:]
        for (day, task) in waiting {
            task.cancel()
            writeDay(days[day], key: day)
        }
    }

    private func store(_ log: DayLog, key: String) {
        mutations += 1
        days[key] = log.isEmpty ? nil : log
        writeDay(days[key], key: key)
    }

    private func writeDay(_ log: DayLog?, key: String) {
        if let log {
            files.write(log, folder: .days, name: key + ".json")
        } else {
            files.delete(folder: .days, name: key + ".json")
        }
    }

    /// The days a product was used, oldest first.
    func usageDays(of id: UUID) -> [String] {
        days.values.filter { $0.productIDs.contains(id) }.map(\.day).sorted()
    }

    // MARK: Settings

    func setWarnDays(_ value: Int?) {
        guard settings.warnDays != value else { return }
        mutations += 1
        settings.warnDays = value
        files.write(settings, folder: .root, name: "settings.json")
    }

    // MARK: Pictures

    func photoData(_ name: String) async -> Data? {
        let files = self.files
        return await withCheckedContinuation { cont in
            files.queue.async { cont.resume(returning: files.read(folder: .photos, name: name)) }
        }
    }
}

/// The file work, always on one background queue so reads and writes never overlap.
final class StoreFiles: @unchecked Sendable {
    enum Folder: String, CaseIterable {
        case root = ""
        case products, categories, days, photos
    }

    struct Snapshot: Sendable {
        var products: [UUID: Product] = [:]
        var categories: [UUID: ProductCategory] = [:]
        var days: [String: DayLog] = [:]
        var settings = AppSettings()
    }

    let queue = DispatchQueue(label: "com.lightwave.skinskedule.files", qos: .userInitiated)
    private var root: URL?
    private var cloud = false

    private let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.sortedKeys]
        return e
    }()

    private let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()

    private var localRoot: URL {
        let base = (try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true))
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("SkinSkedule", isDirectory: true)
    }

    /// Picks the iCloud folder when iCloud is on, else the folder on the device. Returns true for iCloud.
    /// Files made on the device before iCloud was on are moved over, never overwriting what iCloud already has.
    /// Call on `queue`.
    func openRoot() -> Bool {
        let fm = FileManager.default
        let local = localRoot
        if let container = fm.url(forUbiquityContainerIdentifier: Store.containerID) {
            let cloudRoot = container.appendingPathComponent("Documents", isDirectory: true)
                .appendingPathComponent("SkinSkedule", isDirectory: true)
            makeFolders(at: cloudRoot)
            moveLocalFiles(from: local, to: cloudRoot)
            root = cloudRoot
            cloud = true
        } else {
            makeFolders(at: local)
            root = local
            cloud = false
        }
        return cloud
    }

    private func makeFolders(at base: URL) {
        for folder in Folder.allCases {
            try? FileManager.default.createDirectory(at: url(base, folder), withIntermediateDirectories: true)
        }
    }

    private func moveLocalFiles(from local: URL, to cloudRoot: URL) {
        let fm = FileManager.default
        for folder in Folder.allCases {
            let source = url(local, folder)
            guard let names = try? fm.contentsOfDirectory(atPath: source.path) else { continue }
            for name in names {
                let from = source.appendingPathComponent(name)
                var isDir: ObjCBool = false
                guard fm.fileExists(atPath: from.path, isDirectory: &isDir), !isDir.boolValue else { continue }
                let to = url(cloudRoot, folder).appendingPathComponent(name)
                if fm.fileExists(atPath: to.path) { continue }
                try? fm.setUbiquitous(true, itemAt: from, destinationURL: to)
            }
        }
    }

    private func url(_ base: URL, _ folder: Folder) -> URL {
        folder == .root ? base : base.appendingPathComponent(folder.rawValue, isDirectory: true)
    }

    private func fileURL(_ folder: Folder, _ name: String) -> URL? {
        guard let root else { return nil }
        return url(root, folder).appendingPathComponent(name)
    }

    /// Opens the folder and reads everything, off the main thread.
    func open() async -> (cloud: Bool, snapshot: Snapshot) {
        await withCheckedContinuation { continuation in
            queue.async { [self] in
                let cloud = openRoot()
                continuation.resume(returning: (cloud, readAll()))
            }
        }
    }

    /// Reads everything again, off the main thread.
    func snapshot() async -> Snapshot {
        await withCheckedContinuation { continuation in
            queue.async { [self] in continuation.resume(returning: readAll()) }
        }
    }

    // MARK: Reading (call on `queue`)

    func readAll() -> Snapshot {
        var s = Snapshot()
        for name in names(in: .products) {
            if let p: Product = readJSON(.products, name) { s.products[p.id] = p }
        }
        for name in names(in: .categories) {
            if let c: ProductCategory = readJSON(.categories, name) { s.categories[c.id] = c }
        }
        for name in names(in: .days) {
            if let d: DayLog = readJSON(.days, name), !d.isEmpty { s.days[d.day] = d }
        }
        if let settings: AppSettings = readJSON(.root, "settings.json") { s.settings = settings }
        return s
    }

    /// The JSON files in a folder. A file iCloud hasn't brought down yet is asked for and left out this time;
    /// the folder watcher reads again once it arrives.
    private func names(in folder: Folder) -> [String] {
        guard let root else { return [] }
        let dir = url(root, folder)
        guard let all = try? FileManager.default.contentsOfDirectory(atPath: dir.path) else { return [] }
        var result: [String] = []
        for raw in all {
            var name = raw
            if raw.hasPrefix("."), raw.hasSuffix(".icloud") {
                // Older placeholder for a file that is still in iCloud only.
                name = String(raw.dropFirst().dropLast(".icloud".count))
                try? FileManager.default.startDownloadingUbiquitousItem(at: dir.appendingPathComponent(name))
                continue
            }
            guard name.hasSuffix(".json"), !name.hasPrefix(".") else { continue }
            result.append(name)
        }
        return result
    }

    private func readJSON<T: Decodable>(_ folder: Folder, _ name: String) -> T? {
        guard let data = read(folder: folder, name: name) else { return nil }
        return try? decoder.decode(T.self, from: data)
    }

    /// Reads one file. Returns nil, and asks iCloud for it, when it isn't on this device yet.
    func read(folder: Folder, name: String) -> Data? {
        guard let url = fileURL(folder, name) else { return nil }
        if cloud {
            if !FileManager.default.fileExists(atPath: url.path) {
                try? FileManager.default.startDownloadingUbiquitousItem(at: url)
                return nil
            }
            if let values = try? url.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey]),
               let status = values.ubiquitousItemDownloadingStatus, status == .notDownloaded {
                try? FileManager.default.startDownloadingUbiquitousItem(at: url)
                return nil
            }
            settleConflicts(at: url)
        }
        var result: Data?
        var error: NSError?
        NSFileCoordinator(filePresenter: nil).coordinate(readingItemAt: url, options: [], error: &error) { u in
            result = try? Data(contentsOf: u)
        }
        return result
    }

    /// When the phone and the Mac both changed one file, keep the newer copy.
    private func settleConflicts(at url: URL) {
        guard let conflicts = NSFileVersion.unresolvedConflictVersionsOfItem(at: url), !conflicts.isEmpty else { return }
        let current = NSFileVersion.currentVersionOfItem(at: url)
        let currentDate = current?.modificationDate ?? .distantPast
        if let newest = conflicts.max(by: { ($0.modificationDate ?? .distantPast) < ($1.modificationDate ?? .distantPast) }),
           (newest.modificationDate ?? .distantPast) > currentDate {
            _ = try? newest.replaceItem(at: url, options: [])
        }
        for version in conflicts { version.isResolved = true }
        try? NSFileVersion.removeOtherVersionsOfItem(at: url)
    }

    // MARK: Writing (safe from any thread; the work runs on `queue`)

    func write<T: Encodable>(_ value: T, folder: Folder, name: String) {
        guard let data = try? encoder.encode(value) else { return }
        write(data, folder: folder, name: name)
    }

    func write(_ data: Data, folder: Folder, name: String) {
        queue.async { [self] in
            guard let url = fileURL(folder, name) else { return }
            var error: NSError?
            NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: url, options: .forReplacing, error: &error) { u in
                try? data.write(to: u, options: .atomic)
            }
        }
    }

    func delete(folder: Folder, name: String) {
        queue.async { [self] in
            guard let url = fileURL(folder, name) else { return }
            var error: NSError?
            NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: url, options: .forDeleting, error: &error) { u in
                try? FileManager.default.removeItem(at: u)
            }
        }
    }
}
