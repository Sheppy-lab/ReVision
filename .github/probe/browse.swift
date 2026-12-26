import Foundation
import Network

/// Looks for companions for five seconds each way: like the app, which asks for the TXT record too, and without it.
setvbuf(stdout, nil, _IONBF, 0)
nonisolated(unsafe) var browsers: [NWBrowser] = []
for (index, descriptor) in [NWBrowser.Descriptor.bonjourWithTXTRecord(type: "_revision._tcp", domain: nil), .bonjour(type: "_revision._tcp", domain: nil)].enumerated() {
    DispatchQueue.main.asyncAfter(deadline: .now() + Double(index) * 5) {
        let way = index == 0 ? "with TXT" : "without"
        let browser = NWBrowser(for: descriptor, using: .tcp)
        browser.stateUpdateHandler = { print("\(way): state \($0)") }
        browser.browseResultsChangedHandler = { results, _ in
            print("\(way): results \(results.map { "\($0.endpoint) on \($0.interfaces) saying \($0.metadata)" })")
        }
        browser.start(queue: .main)
        browsers.append(browser)
    }
}
DispatchQueue.main.asyncAfter(deadline: .now() + 11) { exit(0) }
dispatchMain()
