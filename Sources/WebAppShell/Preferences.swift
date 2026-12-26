import Foundation
import Shared

/// Settings chosen when the app was generated, which the person can later change from its menus.
enum Preferences {
    private static let defaults = UserDefaults.standard

    static func register(_ config: WebAppConfig) {
        defaults.register(defaults: [
            "opensExternalLinksInBrowser": config.opensExternalLinksInBrowser,
            "showsToolbar": config.showsToolbar,
            "pageZoom": 1.0,
        ])
    }

    static var opensExternalLinksInBrowser: Bool {
        get { defaults.bool(forKey: "opensExternalLinksInBrowser") }
        set { defaults.set(newValue, forKey: "opensExternalLinksInBrowser") }
    }

    static var showsToolbar: Bool {
        get { defaults.bool(forKey: "showsToolbar") }
        set { defaults.set(newValue, forKey: "showsToolbar") }
    }

    static var pageZoom: Double {
        get { defaults.double(forKey: "pageZoom") }
        set { defaults.set(newValue, forKey: "pageZoom") }
    }
}
