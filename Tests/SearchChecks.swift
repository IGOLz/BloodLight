import Foundation

@main
struct SearchChecks {
    static func main() {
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
        benchmark(live)
        let synthetic = SearchIndex((0..<10000).map {
            Item(.app, URL(fileURLWithPath: "/Demo/\($0).app"),
                 name: ["Visual Studio", "Calculator", "Pages", "Safari", "Xcode"][$0 % 5] + " \($0)")
        })
        benchmark(synthetic)
        if let text = CommandLine.arguments.dropFirst().first {
            let startWarm = clock.now
            let warm = Files.warm()
            print("Warm index: \(warm.items.count) files, \(startWarm.duration(to: clock.now))")
            if !warm.items.isEmpty { benchmark(warm, synthetic: false) }
            let time = clock.now
            let files = Files.search(text) { false }
            print("Spotlight: \(files.items.count) candidates, \(files.find(text, limit: 24).count) hits, \(time.duration(to: clock.now))")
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
