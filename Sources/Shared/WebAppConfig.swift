import Foundation

/// Settings written into a generated app's Info.plist and read back by the shell at launch.
public struct WebAppConfig: Codable, Equatable {
    public static let infoPlistKey = "WebAppConfig"

    public var url: String
    public var name: String
    /// Open links to other websites in the default browser instead of inside the app.
    public var opensExternalLinksInBrowser: Bool
    public var showsToolbar: Bool

    public init(url: String, name: String, opensExternalLinksInBrowser: Bool, showsToolbar: Bool) {
        self.url = url
        self.name = name
        self.opensExternalLinksInBrowser = opensExternalLinksInBrowser
        self.showsToolbar = showsToolbar
    }

    public init?(infoDictionary: [String: Any]?) {
        guard let value = infoDictionary?[Self.infoPlistKey],
              let data = try? PropertyListSerialization.data(fromPropertyList: value, format: .binary, options: 0),
              let config = try? PropertyListDecoder().decode(Self.self, from: data)
        else { return nil }
        self = config
    }

    public func plistValue() throws -> Any {
        let data = try PropertyListEncoder().encode(self)
        return try PropertyListSerialization.propertyList(from: data, format: nil)
    }
}

/// WebKit leaves the "Version/x Safari/y" part out of an embedded web view's user agent, and many
/// sites then serve a degraded page. The engine is Safari's, so identify it the way Safari does.
public enum UserAgent {
    public static let safariSuffix: String = {
        let safari = Bundle(path: "/Applications/Safari.app")
        let version = safari?.infoDictionary?["CFBundleShortVersionString"] as? String
        return "Version/\(version ?? "18.0") Safari/605.1.15"
    }()

    public static let full =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) \(safariSuffix)"
}
