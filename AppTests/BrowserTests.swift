import Foundation
import Testing

@testable import ReVision

struct BrowserTests {
    @Test func saysWhenAPageDoesNotLoad() async throws {
        let browser = Browser()
        browser.webView.load(URLRequest(url: try #require(URL(string: "http://127.0.0.1:8739/"))))  // nothing answers there
        #expect(await eventually { browser.problem != nil })
        #expect(browser.video == nil)
    }
}
