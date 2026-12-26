import AppKit
import Shared
import WebKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    private(set) var config: WebAppConfig!
    private(set) var homeURL: URL!
    let downloads = DownloadManager()
    private var bridge: WebBridge!
    private var mainWindow: BrowserWindowController!
    private var otherWindows: [BrowserWindowController] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard let config = WebAppConfig(infoDictionary: Bundle.main.infoDictionary),
              let url = URL(string: config.url), Site.isWeb(url)
        else {
            let alert = NSAlert()
            alert.messageText = "This app is missing its website address."
            alert.informativeText = "Create it again with Website to App."
            alert.runModal()
            NSApp.terminate(nil)
            return
        }
        self.config = config
        homeURL = url
        Preferences.register(config)
        NSWindow.allowsAutomaticWindowTabbing = false
        NSApp.mainMenu = MainMenu.make(appName: config.name)

        bridge = WebBridge(homeURL: url)
        bridge.onNotificationClick = { [weak self] webView in self?.showWindow(containing: webView) }
        Task {
            // Pages read Notification.permission synchronously, so it has to be known before loading.
            await bridge.start()
            mainWindow = BrowserWindowController(kind: .main, configuration: makeConfiguration(), app: self)
            mainWindow.showWindow(nil)
            mainWindow.load(url)
            NSApp.activate()
        }
    }

    private func makeConfiguration() -> WKWebViewConfiguration {
        let configuration = WKWebViewConfiguration()
        // The default store is saved to disk and keyed by bundle identifier, so each generated app has
        // its own cookies, cache, local storage and databases.
        configuration.websiteDataStore = .default()
        configuration.applicationNameForUserAgent = UserAgent.safariSuffix
        configuration.allowsAirPlayForMediaPlayback = true
        configuration.preferences.isElementFullscreenEnabled = true
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        // Keep chat and mail pages running while their window is closed.
        configuration.preferences.inactiveSchedulingPolicy = .none
        configuration.userContentController = bridge.userContentController
        return configuration
    }

    // MARK: Windows

    func openWindow(kind: BrowserWindowController.Kind, configuration: WKWebViewConfiguration? = nil)
        -> BrowserWindowController {
        let controller = BrowserWindowController(
            kind: kind, configuration: configuration ?? makeConfiguration(), app: self)
        otherWindows.append(controller)
        return controller
    }

    func windowDidClose(_ controller: BrowserWindowController) {
        otherWindows.removeAll { $0 === controller }
    }

    private func showWindow(containing webView: WKWebView?) {
        let controller = otherWindows.first { $0.webView === webView } ?? mainWindow
        NSApp.activate()
        controller?.showWindow(nil)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !hasVisibleWindows { mainWindow?.showWindow(nil) }
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard downloads.isActive else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = "A download is still in progress."
        alert.informativeText = "If you quit now, the download will be canceled."
        alert.addButton(withTitle: "Keep Downloading")
        alert.addButton(withTitle: "Quit")
        return alert.runModal() == .alertSecondButtonReturn ? .terminateNow : .terminateCancel
    }

    // MARK: Menu actions

    @objc func newBrowserWindow(_ sender: Any?) {
        let controller = openWindow(kind: .secondary)
        controller.showWindow(nil)
        controller.load(homeURL)
    }

    @objc func showMainWindow(_ sender: Any?) {
        mainWindow?.showWindow(nil)
    }

    @objc func toggleExternalLinks(_ sender: Any?) {
        Preferences.opensExternalLinksInBrowser.toggle()
    }

    @objc func toggleNavigationButtons(_ sender: Any?) {
        Preferences.showsToolbar.toggle()
        for controller in [mainWindow].compactMap({ $0 }) + otherWindows { controller.updateToolbar() }
    }

    @objc func clearWebsiteData(_ sender: Any?) {
        let alert = NSAlert()
        alert.messageText = "Clear all website data in \(config.name)?"
        alert.informativeText = "This removes cookies, caches and saved site data, and signs you out. You can't undo this."
        alert.addButton(withTitle: "Clear Data").hasDestructiveAction = true
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        Task {
            await WKWebsiteDataStore.default().removeData(
                ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
            otherWindows.forEach { $0.close() }
            mainWindow.showWindow(nil)
            mainWindow.load(homeURL)
        }
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(toggleExternalLinks): item.state = Preferences.opensExternalLinksInBrowser ? .on : .off
        case #selector(toggleNavigationButtons):
            item.title = Preferences.showsToolbar ? "Hide Navigation Buttons" : "Show Navigation Buttons"
        default: break
        }
        return mainWindow != nil
    }
}
