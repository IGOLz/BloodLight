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
        let directories = ["/Applications", "/System/Applications", "/System/Library/CoreServices/Applications",
                           fm.homeDirectoryForCurrentUser.path + "/Applications"]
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
        // The system Safari link is hidden on recent versions of macOS.
        for path in ["/System/Library/CoreServices/Finder.app", "/Applications/Safari.app"] where fm.fileExists(atPath: path) {
            collect(URL(fileURLWithPath: path))
        }
        return SearchIndex(results.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending })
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
    private let files: any FileLookup
    init(files: any FileLookup = Files()) { self.files = files }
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
        files.cancel()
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
            self.files.search(text) { [weak self] index, finished in
                Task { @MainActor [weak self] in
                    guard let self, self.generation == token else { return }
                    if finished { self.pending = nil }
                    self.previous = index
                    self.render(waiting: !finished)
                }
            }
        }
    }

    private func render(waiting: Bool) {
        let bytes = Array(SearchIndex.normalize(term).utf8)
        let matches = apps.find(bytes, limit: 12)
        let files = warm.find(bytes, limit: 24, supplement: term.utf8.count >= 2 ? previous : nil)
        changed?(matches + files, waiting)
    }
}
