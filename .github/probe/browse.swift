import Foundation
import Network

/// Looks for companions the way the app does, for eight seconds, and says what it sees.
let browser = NWBrowser(for: .bonjourWithTXTRecord(type: "_revision._tcp", domain: nil), using: .tcp)
browser.stateUpdateHandler = { print("state: \($0)") }
browser.browseResultsChangedHandler = { results, _ in print("results: \(results.map { "\($0.endpoint) on \($0.interfaces) saying \($0.metadata)" })") }
browser.start(queue: .main)
DispatchQueue.main.asyncAfter(deadline: .now() + 8) { exit(0) }
setvbuf(stdout, nil, _IONBF, 0)
dispatchMain()
