import CoreServices
import Foundation

struct Item: Equatable, Sendable {
    enum Kind: UInt8, Sendable { case app, file, folder }
    let kind: Kind
    let name: String
    let url: URL

    init(_ kind: Kind, _ url: URL, name: String? = nil) {
        self.kind = kind
        self.url = url
        self.name = name ?? (kind == .app ? url.deletingPathExtension() : url).lastPathComponent
    }

    var parent: String {
        (url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath
    }
}

struct SearchIndex: Sendable {
    let items: [Item]
    private var names = [UInt8]()
    private var offsets: [UInt32] = [0]
    private var kinds = [UInt8]()
    private var masks: [UInt64]

    static func normalize(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive],
                     locale: Locale(identifier: "en_US_POSIX"))
    }

    init(_ items: [Item]) {
        self.items = items
        masks = Array(repeating: 0, count: items.count)
        guard !items.isEmpty else { return }
        names.reserveCapacity(items.count * 24)
        for item in items {
            names.append(contentsOf: Self.normalize(item.name).utf8)
            offsets.append(UInt32(names.count))
            kinds.append(item.kind.rawValue)
        }
        let count = bl_prepare(names, names.count, offsets, offsets.count, &masks, items.count)
        assert(count == items.count && blood_last_trap_code() == 0)
    }

    private func rank(_ bytes: [UInt8], limit: Int) -> [UInt64] {
        guard !items.isEmpty, !bytes.isEmpty, limit > 0 else { return [] }
        let size = min(limit, items.count)
        var hits = [UInt64](repeating: 0, count: size)
        let n = bl_rank(bytes, bytes.count, names, names.count, offsets, offsets.count,
                        kinds, kinds.count, masks, masks.count, &hits, size)
        assert(blood_last_trap_code() == 0)
        hits.removeLast(size - Int(n))
        return hits
    }

    private func item(_ hit: UInt64) -> Item {
        items[Int(~UInt32(truncatingIfNeeded: hit))]
    }

    func find(_ query: String, limit: Int) -> [Item] {
        find(Array(Self.normalize(query).utf8), limit: limit)
    }

    func find(_ bytes: [UInt8], limit: Int, supplement: SearchIndex? = nil) -> [Item] {
        let local = rank(bytes, limit: limit)
        guard let supplement else { return local.map(item) }
        let live = supplement.rank(bytes, limit: limit)
        guard !live.isEmpty else { return local.map(item) }
        guard !local.isEmpty else { return live.map(supplement.item) }
        let seen = Set(local.map { item($0).url })
        let duplicates: [UInt8] = live.map { seen.contains(supplement.item($0).url) ? 1 : 0 }
        var rows = [UInt32](repeating: 0, count: limit)
        let n = bl_merge(local, local.count, live, live.count, duplicates, duplicates.count, &rows, limit)
        assert(blood_last_trap_code() == 0)
        return rows.prefix(Int(n)).map { row in
            row & 0x80000000 == 0 ? items[Int(row)] : supplement.items[Int(row & 0x7fffffff)]
        }
    }

    static func applications() -> SearchIndex {
        let fm = FileManager.default
        let directories = ["/Applications", "/System/Applications", fm.homeDirectoryForCurrentUser.path + "/Applications"]
        var results = [Item]()
        var seen = Set<String>()
        func collect(_ url: URL) {
            guard seen.insert(url.resolvingSymlinksInPath().path).inserted else { return }
            let title = fm.displayName(atPath: url.path)
            results.append(Item(.app, url, name: title.hasSuffix(".app") ? String(title.dropLast(4)) : title))
        }
        for directory in directories {
            let folder = URL(fileURLWithPath: directory, isDirectory: true)
            guard let walk = fm.enumerator(at: folder, includingPropertiesForKeys: [.isDirectoryKey],
                                           options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { continue }
            for case let url as URL in walk {
                if url.pathExtension.lowercased() == "app" {
                    walk.skipDescendants()
                    collect(url)
                } else if walk.level >= 3 {
                    walk.skipDescendants()
                }
            }
        }
        collect(URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app"))
        return SearchIndex(results.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending })
    }
}

// One bounded native query per settled input. Never touch the filesystem on
// the UI thread, including when a volume is slow or its index is rebuilding.
enum Files {
    static func search(_ text: String, cancelled: () -> Bool) -> SearchIndex {
        guard !cancelled(), !text.isEmpty, text.utf8.count <= 512,
              !text.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
        else { return SearchIndex([]) }
        let literal = text.reduce(into: "") { value, char in
            if "\\\"*?".contains(char) { value.append("\\") }
            value.append(char)
        }
        let predicate = "kMDItemFSName == \"*\(literal)*\"cd && kMDItemContentType != 'com.apple.application-bundle'"
        return gather(predicate, scope: [kMDQueryScopeComputer! as String], limit: 384, cancelled: cancelled)
    }

    static func warm() -> SearchIndex {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let folders = ["Downloads", "Desktop", "Documents", "Pictures", "Movies", "Music"]
        return gather("kMDItemContentType == '*' && kMDItemContentType != 'com.apple.application-bundle'",
                      scope: folders.map { home + "/" + $0 }, limit: 8192, cancelled: { false })
    }

    private static func gather(_ predicate: String, scope: [String], limit: Int,
                               cancelled: () -> Bool) -> SearchIndex {
        // Request type in bulk. Asking each MDItem for its type makes a
        // separate round trip per file. The result already carries its path.
        let attributes = [kMDItemContentType!] as CFArray
        guard let query = MDQueryCreate(nil, predicate as CFString, attributes, nil) else { return SearchIndex([]) }
        MDQuerySetSearchScope(query, scope as CFArray, 0)
        MDQuerySetMaxCount(query, limit)
        guard MDQueryExecute(query, CFOptionFlags(kMDQuerySynchronous.rawValue)) else { return SearchIndex([]) }
        var found = [Item]()
        let home = FileManager.default.homeDirectoryForCurrentUser.path + "/Library/"
        for i in 0..<MDQueryGetResultCount(query) {
            if cancelled() { return SearchIndex([]) }
            guard let ptr = MDQueryGetResultAtIndex(query, i) else { continue }
            let item = Unmanaged<MDItem>.fromOpaque(ptr).takeUnretainedValue()
            guard let path = MDItemCopyAttribute(item, kMDItemPath) as? String,
                  !path.hasPrefix("/System/"), !path.hasPrefix("/Library/"), !path.hasPrefix(home),
                  !path.contains("/."), !path.contains(".app/"), !path.hasSuffix(".app") else { continue }
            let type = MDQueryGetAttributeValueOfResultAtIndex(query, kMDItemContentType, i).map {
                Unmanaged<CFString>.fromOpaque($0).takeUnretainedValue() as String
            }
            let folder = type == "public.folder"
            found.append(Item(folder ? .folder : .file, URL(fileURLWithPath: path, isDirectory: folder)))
        }
        return SearchIndex(found)
    }
}

@MainActor
final class Search {
    private var apps = SearchIndex([])
    private var warm = SearchIndex([])
    private var warmDate = Date.distantPast
    private var previous = SearchIndex([])
    private var lastRefresh = Date.distantPast
    private var pending: Task<Void, Never>?
    private var term = ""
    private let workers: OperationQueue = {
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 2
        queue.qualityOfService = .userInitiated
        return queue
    }()
    private var generation = 0
    var changed: (([Item], Bool) -> Void)?

    func refresh() {
        guard Date().timeIntervalSince(lastRefresh) >= 30 else { return }
        lastRefresh = Date()
        if Date().timeIntervalSince(warmDate) > 300 {
            warmDate = Date()
            Task {
                warm = await Task.detached(priority: .utility) { Files.warm() }.value
                if !term.isEmpty { render(waiting: pending != nil) }
            }
        }
        Task {
            apps = await Task.detached(priority: .userInitiated) { SearchIndex.applications() }.value
            if !term.isEmpty { render(waiting: pending != nil) }
        }
    }

    func update(_ input: String) {
        pending?.cancel()
        pending = nil
        workers.cancelAllOperations()
        generation += 1
        let token = generation
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        term = text
        guard !text.isEmpty else {
            previous = SearchIndex([])
            changed?([], false)
            return
        }
        let includeFiles = text.utf8.count >= 2
        render(waiting: includeFiles)
        guard includeFiles else { return }
        pending = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(38)) } catch { return }
            guard let self, self.generation == token else { return }
            let operation = BlockOperation()
            operation.addExecutionBlock { [weak self, weak operation] in
                guard let operation, !operation.isCancelled else { return }
                let index = Files.search(text) { operation.isCancelled }
                guard !operation.isCancelled else { return }
                Task { @MainActor [weak self] in
                    guard let self, self.generation == token else { return }
                    self.pending = nil
                    self.previous = index
                    self.render(waiting: false)
                }
            }
            self.workers.addOperation(operation)
        }
    }

    private func render(waiting: Bool) {
        let bytes = Array(SearchIndex.normalize(term).utf8)
        let matches = apps.find(bytes, limit: 12)
        let files = warm.find(bytes, limit: 24, supplement: term.utf8.count >= 2 ? previous : nil)
        changed?(matches + files, waiting)
    }
}
