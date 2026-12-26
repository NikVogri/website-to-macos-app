import XCTest
@testable import Shared

final class SiteTests: XCTestCase {
    func testRegistrableDomain() {
        XCTAssertEqual(Site.registrableDomain("mail.google.com"), "google.com")
        XCTAssertEqual(Site.registrableDomain("www.bbc.co.uk"), "bbc.co.uk")
        XCTAssertEqual(Site.registrableDomain("me.github.io"), "me.github.io")
        XCTAssertEqual(Site.registrableDomain("t.co"), "t.co")
        XCTAssertEqual(Site.registrableDomain("192.168.1.10"), "192.168.1.10")
        XCTAssertEqual(Site.registrableDomain("localhost"), "localhost")
    }

    func testSameSite() {
        func same(_ a: String, _ b: String) -> Bool { Site.isSame(URL(string: a), URL(string: b)) }
        XCTAssertTrue(same("https://news.example.com/a", "https://example.com"))
        XCTAssertFalse(same("https://a.github.io", "https://b.github.io"))
        XCTAssertFalse(same("https://example.com.evil.net", "https://example.com"))
        XCTAssertFalse(Site.isSame(nil, nil))
    }

    func testSignIn() {
        XCTAssertTrue(Site.isSignIn(URL(string: "https://accounts.google.com/v3/signin")!))
        XCTAssertTrue(Site.isSignIn(URL(string: "https://acme.okta.com/app/x")!))
        XCTAssertTrue(Site.isSignIn(URL(string: "https://github.com/login/oauth/authorize?x=1")!))
        XCTAssertFalse(Site.isSignIn(URL(string: "https://github.com/apple/swift")!))
        XCTAssertFalse(Site.isSignIn(URL(string: "https://example.com/authors")!))
    }

    func testOutboundRedirect() {
        XCTAssertTrue(Site.isOutboundRedirect(URL(string: "https://www.google.com/url?q=https://a.com")!))
        XCTAssertFalse(Site.isOutboundRedirect(URL(string: "https://www.google.com/search?q=a")!))
    }

    func testInput() {
        XCTAssertEqual(Site.url(fromInput: " example.com/a ")?.absoluteString, "https://example.com/a")
        XCTAssertEqual(Site.url(fromInput: "localhost:3000")?.absoluteString, "http://localhost:3000")
        XCTAssertEqual(Site.url(fromInput: "192.168.1.1")?.absoluteString, "http://192.168.1.1")
        XCTAssertEqual(Site.url(fromInput: "http://example.com")?.absoluteString, "http://example.com")
        for bad in ["", "hello", "two words", "ftp://example.com", "javascript:alert(1)", "file:///etc/passwd"] {
            XCTAssertNil(Site.url(fromInput: bad), bad)
        }
    }

    func testConfigRoundTrip() throws {
        let config = WebAppConfig(url: "https://a.com", name: "A", opensExternalLinksInBrowser: true, showsToolbar: false)
        let info = [WebAppConfig.infoPlistKey: try config.plistValue()]
        XCTAssertEqual(WebAppConfig(infoDictionary: info), config)
    }
}
