import Foundation
import Network
import ReVisionCore
import UIKit
import dnssd

/// Finds the companion on the local network and remembers the Mac this headset is paired with.
@Observable
final class MacConnection {
    nonisolated struct Mac: Codable, Hashable, Identifiable, Sendable {
        var name: String
        var address: URL
        var id: URL { address }
    }

    private(set) var paired: Mac?
    /// Macs running the companion right now.
    private(set) var nearby: [Mac] = []
    /// Whether Local Network access is turned off for ReVision, which keeps it from reaching any Mac.
    private(set) var isLookingForbidden = false
    /// Whether the paired Mac answered the last time anyone asked.
    var isReachable = false

    @ObservationIgnored private var token: String?
    @ObservationIgnored private var browser: NWBrowser?

    init() {
        token = Keychain.read("companion")
        if token != nil, let saved = UserDefaults.standard.data(forKey: "mac") {
            paired = try? JSONDecoder().decode(Mac.self, from: saved)
        }
    }

    /// The way to talk to the paired Mac, if there is one.
    var client: CompanionClient? {
        paired.map { CompanionClient(address: $0.address, token: token) }
    }

    func pair(with address: URL, code: String) async throws {
        let client = CompanionClient(address: address)
        let token = try await client.pair(code: code, device: UIDevice.current.name)
        let mac = Mac(name: try await client.hello(), address: address)
        Keychain.write(token, to: "companion")
        UserDefaults.standard.set(try JSONEncoder().encode(mac), forKey: "mac")
        self.token = token
        paired = mac
        isReachable = true
    }

    func forget() {
        Keychain.write(nil, to: "companion")
        UserDefaults.standard.removeObject(forKey: "mac")
        token = nil
        paired = nil
        isReachable = false
    }

    func checkReachability() async {
        isReachable = (try? await client?.hello()) != nil
    }

    // MARK: Looking around

    func startLooking() {
        guard browser == nil else { return }
        let browser = NWBrowser(for: .bonjourWithTXTRecord(type: "_revision._tcp", domain: nil), using: .tcp)
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            let macs = results.compactMap(Mac.init(result:)).sorted { $0.name < $1.name }
            MainActor.assumeIsolated { self?.nearby = macs }
        }
        browser.stateUpdateHandler = { [weak self] state in
            let isForbidden = if case .waiting(.dns(DNSServiceErrorType(kDNSServiceErr_PolicyDenied))) = state { true } else { false }
            MainActor.assumeIsolated { self?.isLookingForbidden = isForbidden }
        }
        browser.start(queue: .main)
        self.browser = browser
    }

    func stopLooking() {
        browser?.cancel()
        browser = nil
        nearby = []
        isLookingForbidden = false
    }

    /// Reads an address someone typed, such as "my-mac.local" or "192.168.1.20:8733".
    static func address(from text: String) -> URL? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, var parts = URLComponents(string: "http://\(text)"), parts.host?.isEmpty == false else { return nil }
        parts.port = parts.port ?? 8733
        return parts.url
    }
}

nonisolated extension MacConnection.Mac {
    /// The companion announces its own address, which spares us resolving it.
    fileprivate init?(result: NWBrowser.Result) {
        guard case .service(let name, _, _, _) = result.endpoint, case .bonjour(let record) = result.metadata,
            let host = record["host"], let port = record["port"], let address = URL(string: "http://\(host):\(port)")
        else { return nil }
        self.init(name: name, address: address)
    }
}
