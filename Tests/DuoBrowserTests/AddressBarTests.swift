import XCTest
@testable import DuoBrowser

final class AddressBarTests: XCTestCase {
    func testKeepsFullUrls() {
        XCTAssertEqual(DualWebViewStore.resolvedAddress("https://example.com/path"), "https://example.com/path")
        XCTAssertEqual(DualWebViewStore.resolvedAddress("http://localhost:8080"), "http://localhost:8080")
        XCTAssertEqual(DualWebViewStore.resolvedAddress("about:blank"), "about:blank")
    }

    func testTreatsHostLikeInputAsUrl() {
        XCTAssertEqual(DualWebViewStore.resolvedAddress("example.com"), "https://example.com")
        XCTAssertEqual(DualWebViewStore.resolvedAddress("localhost:3000"), "https://localhost:3000")
    }

    func testSearchesPlainWords() {
        let result = DualWebViewStore.resolvedAddress("swift programming")
        XCTAssertTrue(result.hasPrefix("https://duckduckgo.com/?q="))
        XCTAssertTrue(result.contains("swift%20programming") || result.contains("swift+programming") || result.contains("swift%20programming"))
    }

    func testSearchesSingleWord() {
        let result = DualWebViewStore.resolvedAddress("swift")
        XCTAssertTrue(result.hasPrefix("https://duckduckgo.com/?q="))
        XCTAssertTrue(result.hasSuffix("swift") || result.contains("swift"))
    }

    func testTrimsWhitespace() {
        XCTAssertEqual(DualWebViewStore.resolvedAddress("  example.com  "), "https://example.com")
    }
}
