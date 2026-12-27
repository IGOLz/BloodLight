import Foundation

@main
struct SearchChecks {
    final class DelayedFiles: FileLookup {
        var requests: [Files.Callback] = []
        func cancel() {}
        func search(_ text: String, completion: @escaping Files.Callback) { requests.append(completion) }
    }

    @MainActor
    static func checkCancellation() async throws {
        let delay = DelayedFiles()
        let search = Search(files: delay)
        var shown = [Item]()
        search.changed = { items, _ in shown = items }
        func request(_ query: String) async throws -> Files.Callback {
            search.update(query)
            for _ in 0..<100 {
                if let callback = delay.requests.popLast() { return callback }
                try await Task.sleep(for: .milliseconds(5))
            }
            fatalError("Missing request")
        }
        let obsolete = try await request("re")
        let current = try await request("report")
        let expected = Item(.file, URL(fileURLWithPath: "/Demo/report-new.pdf"))
        current(SearchIndex([expected]), true)
        try await Task.sleep(for: .milliseconds(10))
        precondition(shown == [expected])
        obsolete(SearchIndex([Item(.file, URL(fileURLWithPath: "/Demo/report-old.pdf"))]), true)
        try await Task.sleep(for: .milliseconds(10))
        precondition(shown == [expected], "Stale response replaced the new one")
        search.update("")
        current(SearchIndex([expected]), true)
        try await Task.sleep(for: .milliseconds(10))
        precondition(shown.isEmpty)
    }

    static func main() async throws {
        try await checkCancellation()
        let demo = SearchIndex([
            Item(.folder, URL(fileURLWithPath: "/Demo/cafe")),
            Item(.app, URL(fileURLWithPath: "/Demo/Café.app")),
            Item(.file, URL(fileURLWithPath: "/Demo/CAFE.pdf")),
            Item(.app, URL(fileURLWithPath: "/Demo/Visual Studio Code.app"))
        ])
        precondition(demo.find("cafe", limit: 3).map(\.kind) == [.app, .file, .folder])
        precondition(demo.find("VSC", limit: 1).first?.name == "Visual Studio Code")
        precondition(demo.find("Café", limit: 1).first?.kind == .app)
        precondition(demo.find("", limit: 8).isEmpty)
        precondition(demo.find("zz", limit: 8).isEmpty)
        precondition(demo.find("cafe", limit: 0).isEmpty)
        let more = SearchIndex([demo.items[2], Item(.file, URL(fileURLWithPath: "/More/CAFE.pdf"))])
        let combined = demo.find(Array("cafe".utf8), limit: 4, supplement: more)
        precondition(combined.map(\.kind) == [.app, .file, .file, .folder])
        precondition(Set(combined.map(\.url)).count == 4)
        let clock = ContinuousClock()
        let start = clock.now
        let live = SearchIndex.applications()
        print("Installed apps: \(live.items.count), build: \(start.duration(to: clock.now))")
        precondition(live.find("finder", limit: 1).first?.name == "Finder")
        if FileManager.default.fileExists(atPath: "/Applications/Safari.app") {
            for term in ["safari", "sfr"] {
                precondition(live.find(term, limit: 12).contains { $0.url.lastPathComponent == "Safari.app" })
            }
        }
        benchmark(live)
        let synthetic = SearchIndex((0..<10000).map {
            Item(.app, URL(fileURLWithPath: "/Demo/\($0).app"),
                 name: ["Visual Studio", "Calculator", "Pages", "Safari", "Xcode"][$0 % 5] + " \($0)")
        })
        benchmark(synthetic)
        if CommandLine.arguments.count > 1 {
            let startWarm = clock.now
            let warm = Files.warm()
            print("Warm index: \(warm.items.count) files, \(startWarm.duration(to: clock.now))")
            if !warm.items.isEmpty { benchmark(warm, synthetic: false) }
            let service = Files()
            for text in CommandLine.arguments.dropFirst() {
                let time = clock.now
                let stream = AsyncStream<SearchIndex> { continuation in
                    service.search(text) { index, done in
                        continuation.yield(index)
                        if done { continuation.finish() }
                    }
                }
                for await files in stream {
                    let hits = files.find(text, limit: 24)
                    let normalized = SearchIndex.normalize(text)
                    precondition(hits.allSatisfy { SearchIndex.normalize($0.name).contains(normalized) })
                    precondition(Set(hits.map(\.url)).count == hits.count)
                    if text == "Rank.blood" && !files.items.isEmpty {
                        precondition(hits.contains { $0.name == "Rank.blood" })
                    }
                    print("Spotlight: \(files.items.count) candidates, \(hits.count) hits, \(time.duration(to: clock.now))")
                }
            }
            withExtendedLifetime(service) {}

        }
    }

    static func benchmark(_ index: SearchIndex, synthetic: Bool = true) {
        let queries = ["a", "sa", "saf", "safari", "x", "xc", "cod", "vsc", "cal", "🤔", "zzzzzz"]
        var times = [UInt64]()
        var matches = 0
        for i in 0..<2200 {
            let start = DispatchTime.now().uptimeNanoseconds
            matches += index.find(queries[i % queries.count], limit: 12).count
            if i >= 110 { times.append(DispatchTime.now().uptimeNanoseconds - start) }
        }
        times.sort()
        if synthetic { precondition(matches > 0) }
        print("\(index.items.count) names, p50 \(times[times.count/2]/1000) µs, p95 \(times[times.count*95/100]/1000) µs")
    }
}
