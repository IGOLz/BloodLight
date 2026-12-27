import CoreServices
import Foundation

protocol FileLookup {
    func cancel()
    func search(_ text: String, completion: @escaping Files.Callback)
}

// MDQuery callbacks, observer removal and all mutable state are confined
// to one serial queue. Stop only after removing observers: MDQueryStop can
// synchronously deliver a final notification.
final class Files: FileLookup, @unchecked Sendable {
    private let queue = DispatchQueue(label: "dev.igol.BloodLight.metadata", qos: .userInitiated)
    private var queries = [UUID: (MDQuery, NSObjectProtocol)]()
    private var found = [Item]()
    private var paths = Set<URL>()
    private var scope = [String]()
    private var refreshed = Date.distantPast
    typealias Callback = @Sendable (SearchIndex, Bool) -> Void

    private static let home = FileManager.default.homeDirectoryForCurrentUser
    private static let cloud = ["Library/Mobile Documents/com~apple~CloudDocs", "Library/CloudStorage"]

    static func warm() -> SearchIndex {
        let folders = ["Downloads", "Desktop", "Documents", "Pictures", "Movies", "Music"] + cloud
        let directories = folders.map { home.appendingPathComponent($0, isDirectory: true).path }
        var entries = rootEntries()
        let predicate = "kMDItemContentType == '*' && kMDItemContentType != 'com.apple.application-bundle'"
        if let query = makeQuery(predicate, scope: directories, limit: 8192),
           MDQueryExecute(query, CFOptionFlags(kMDQuerySynchronous.rawValue)) {
            var seen = Set(entries.map(\.url))
            entries += items(query).filter { seen.insert($0.url).inserted }
        }
        return SearchIndex(entries)
    }

    private static func rootEntries() -> [Item] {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey]
        let urls = (try? FileManager.default.contentsOfDirectory(at: home, includingPropertiesForKeys: Array(keys),
                                                                options: .skipsHiddenFiles)) ?? []
        return urls.compactMap { url in
            guard url.lastPathComponent != "Library", url.pathExtension.lowercased() != "app",
                  let attributes = try? url.resourceValues(forKeys: keys), attributes.isSymbolicLink != true
            else { return nil }
            return Item(attributes.isDirectory == true ? .folder : .file, url)
        }
    }

    private static func directories() -> [String] {
        // Exclude system trees before the result cap, not after. Keep synced
        // documents but leave the rest of the user's Library out of scope.
        var roots = rootEntries().filter { $0.kind == .folder }.map(\.url.path)
        roots += cloud.map { home.appendingPathComponent($0, isDirectory: true).path }
        roots.append("/Users/Shared")
        let volumes = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: [.volumeIsLocalKey],
                                                            options: [.skipHiddenVolumes]) ?? []
        for url in volumes where url.path.hasPrefix("/Volumes/") {
            if (try? url.resourceValues(forKeys: [.volumeIsLocalKey]).volumeIsLocal) == true {
                roots.append(url.path)
            }
        }
        return roots
    }

    private static func makeQuery(_ predicate: String, scope: [String], limit: Int) -> MDQuery? {
        // Fetch types in bulk. Reading the type on each item separately costs
        // a round trip per file. The result already carries its path.
        guard let query = MDQueryCreate(nil, predicate as CFString, [kMDItemContentType!] as CFArray, nil)
        else { return nil }
        MDQuerySetSearchScope(query, scope as CFArray, 0)
        MDQuerySetMaxCount(query, limit)
        return query
    }

    private static func items(_ query: MDQuery) -> [Item] {
        var items = [Item]()
        for i in 0..<MDQueryGetResultCount(query) {
            guard let ptr = MDQueryGetResultAtIndex(query, i) else { continue }
            let item = Unmanaged<MDItem>.fromOpaque(ptr).takeUnretainedValue()
            guard let path = MDItemCopyAttribute(item, kMDItemPath) as? String,
                  !path.contains("/."), !path.contains(".app/"), !path.hasSuffix(".app") else { continue }
            let type = MDQueryGetAttributeValueOfResultAtIndex(query, kMDItemContentType, i).map {
                Unmanaged<CFString>.fromOpaque($0).takeUnretainedValue() as String
            }
            let folder = type == "public.folder"
            items.append(Item(folder ? .folder : .file, URL(fileURLWithPath: path, isDirectory: folder)))
        }
        return items
    }

    func cancel() { queue.async { self.stop() } }

    private func stop() {
        for (query, observer) in queries.values {
            NotificationCenter.default.removeObserver(observer)
            MDQueryStop(query)
        }
        queries.removeAll()
        found.removeAll()
        paths.removeAll()
    }

    func search(_ text: String, completion: @escaping Callback) {
        queue.async { [self] in
            self.stop()
            guard !text.isEmpty, text.utf8.count <= 512,
                  !text.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
            else { completion(SearchIndex([]), true); return }
            if Date().timeIntervalSince(self.refreshed) >= 30 {
                self.scope = Self.directories()
                self.refreshed = Date()
            }
            let literal = text.unicodeScalars.reduce(into: "") { value, scalar in
                if "\\\"*?".unicodeScalars.contains(scalar) { value.append("\\") }
                value.unicodeScalars.append(scalar)
            }
            // Reserve candidates for prefixes even when a broad substring
            // search fills its entire allowance. Return the first batch early.
            for pattern in ["\(literal)*", "*\(literal)*"] {
                let predicate = "kMDItemFSName == \"\(pattern)\"cd && kMDItemContentType != 'com.apple.application-bundle'"
                guard let query = Self.makeQuery(predicate, scope: self.scope, limit: 384) else { continue }
                let id = UUID()
                MDQuerySetDispatchQueue(query, self.queue)
                let name = Notification.Name(rawValue: kMDQueryDidFinishNotification as String)
                let token = NotificationCenter.default.addObserver(forName: name, object: query, queue: nil) { [weak self] _ in
                    self?.queue.async { [weak self] in self?.finish(id, completion) }
                }
                self.queries[id] = (query, token)
                if !MDQueryExecute(query, 0) {
                    NotificationCenter.default.removeObserver(token)
                    self.queries.removeValue(forKey: id)
                }
            }
            if self.queries.isEmpty { completion(SearchIndex([]), true) }
        }
    }

    private func finish(_ id: UUID, _ completion: Callback) {
        guard let (query, observer) = queries.removeValue(forKey: id) else { return }
        NotificationCenter.default.removeObserver(observer)
        found += Self.items(query).filter { paths.insert($0.url).inserted }
        if queries.isEmpty || !found.isEmpty { completion(SearchIndex(found), queries.isEmpty) }
        if queries.isEmpty { stop() }
    }
}
