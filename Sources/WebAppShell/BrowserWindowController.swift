import AppKit
import Shared
import WebKit

/// One window showing web content.
@MainActor
final class BrowserWindowController: NSWindowController, NSWindowDelegate {
    enum Kind {
        /// The app's primary window. Closing it only hides it, so the page keeps running.
        case main
        case secondary
        /// Opened by a page through window.open or a link that asks for a new window.
        case popup
    }

    let kind: Kind
    let webView: WKWebView
    unowned let app: AppDelegate

    /// True from an allowed link click until its page loads. Redirects in between are reported as more
    /// link clicks, and must not be mistaken for links to other websites (they are often sign-in pages).
    var isFollowingLink = false
    /// True for a window opened empty, until a page's script sends it somewhere.
    var awaitsFirstPage = false

    private let findBar = FindBar()
    private let progressBar = NSView()
    private let errorView = ErrorView()
    private var progressWidth: NSLayoutConstraint?
    private var observations: [NSKeyValueObservation] = []

    init(kind: Kind, configuration: WKWebViewConfiguration, app: AppDelegate) {
        self.kind = kind
        self.app = app
        webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 1200, height: 800), configuration: configuration)
        let window = NSWindow(
            contentRect: webView.frame, styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered, defer: false)
        super.init(window: window)

        window.delegate = self
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        window.toolbarStyle = .unifiedCompact
        window.title = app.config.name
        window.minSize = NSSize(width: 320, height: 240)
        window.collectionBehavior.insert(kind == .popup ? .fullScreenAuxiliary : .fullScreenPrimary)
        window.center()
        if kind == .main { window.setFrameAutosaveName("MainWindow") }

        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.allowsMagnification = true
        webView.pageZoom = Preferences.pageZoom

        layOutContent()
        updateToolbar()
        observePage()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func load(_ url: URL) {
        errorView.isHidden = true
        webView.load(URLRequest(url: url))
    }

    // MARK: Layout

    private func layOutContent() {
        guard let content = window?.contentView else { return }
        findBar.isHidden = true
        findBar.onSearch = { [weak self] in self?.find($0, backwards: $1) }
        findBar.onClose = { [weak self] in self?.hideFindBar() }
        errorView.isHidden = true
        progressBar.wantsLayer = true
        progressBar.isHidden = true

        let stack = NSStackView(views: [findBar, webView])
        stack.orientation = .vertical
        stack.spacing = 0
        stack.distribution = .fill
        for view in [stack, errorView, progressBar] {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
        }
        webView.setContentHuggingPriority(.init(1), for: .vertical)
        let width = progressBar.widthAnchor.constraint(equalToConstant: 0)
        progressWidth = width
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: content.topAnchor),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            findBar.widthAnchor.constraint(equalTo: stack.widthAnchor),
            webView.widthAnchor.constraint(equalTo: stack.widthAnchor),
            errorView.topAnchor.constraint(equalTo: content.topAnchor),
            errorView.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            errorView.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            errorView.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            progressBar.topAnchor.constraint(equalTo: content.topAnchor),
            progressBar.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            progressBar.heightAnchor.constraint(equalToConstant: 2),
            width,
        ])
    }

    // MARK: Page state

    private func observePage() {
        observations = [
            webView.observe(\.title) { [weak self] _, _ in MainActor.assumeIsolated { self?.updateTitle() } },
            webView.observe(\.estimatedProgress) { [weak self] _, _ in
                MainActor.assumeIsolated { self?.updateProgress() }
            },
            webView.observe(\.isLoading) { [weak self] _, _ in MainActor.assumeIsolated { self?.updateProgress() } },
            webView.observe(\.themeColor) { [weak self] _, _ in MainActor.assumeIsolated { self?.updateColors() } },
            webView.observe(\.underPageBackgroundColor) { [weak self] _, _ in
                MainActor.assumeIsolated { self?.updateColors() }
            },
            webView.observe(\.canGoBack) { [weak self] _, _ in
                MainActor.assumeIsolated { self?.window?.toolbar?.validateVisibleItems() }
            },
            webView.observe(\.canGoForward) { [weak self] _, _ in
                MainActor.assumeIsolated { self?.window?.toolbar?.validateVisibleItems() }
            },
            NSApp.observe(\.effectiveAppearance, options: .initial) { [weak self] _, _ in
                MainActor.assumeIsolated { self?.updateColors() }
            },
        ]
    }

    private func updateTitle() {
        let title = webView.title ?? ""
        window?.title = title.isEmpty ? app.config.name : title
        guard kind == .main else { return }
        // Mail and chat sites put their unread count in the title, as in "(3) Inbox".
        if let match = title.firstMatch(of: #/^\s*[(\[](\d{1,4}\+?)[)\]]/#) {
            NSApp.dockTile.badgeLabel = String(match.1)
            hasTitleBadge = true
        } else if hasTitleBadge, !title.isEmpty {
            NSApp.dockTile.badgeLabel = nil
            hasTitleBadge = false
        }
    }
    private var hasTitleBadge = false

    private func updateProgress() {
        progressBar.isHidden = !webView.isLoading || webView.estimatedProgress >= 1
        progressBar.layer?.backgroundColor = NSColor.controlAccentColor.cgColor
        progressWidth?.constant = (window?.contentView?.bounds.width ?? 0) * webView.estimatedProgress
    }

    /// Blends the title bar into the page by giving it the page's color.
    private func updateColors() {
        guard let window, let color = webView.themeColor ?? webView.underPageBackgroundColor,
              let rgb = color.usingColorSpace(.sRGB) else { return }
        window.backgroundColor = rgb.withAlphaComponent(1)
        let luminance = 0.299 * rgb.redComponent + 0.587 * rgb.greenComponent + 0.114 * rgb.blueComponent
        // The window's appearance keeps the title readable on that color. The page must still follow
        // the system's light or dark setting, so its own appearance is set separately.
        window.appearance = NSAppearance(named: luminance < 0.55 ? .darkAqua : .aqua)
        webView.appearance = NSApp.effectiveAppearance
        errorView.appearance = NSApp.effectiveAppearance
    }

    func showError(_ error: NSError) {
        // Not failures: the load was canceled, or turned into a download.
        if error.domain == NSURLErrorDomain, error.code == NSURLErrorCancelled { return }
        if error.domain == "WebKitErrorDomain", [102, 204].contains(error.code) { return }
        let failedURL = error.userInfo[NSURLErrorFailingURLErrorKey] as? URL
        errorView.show(message: error.localizedDescription) { [weak self] in
            guard let self else { return }
            load(failedURL ?? webView.url ?? app.homeURL)
        }
    }

    func hideError() { errorView.isHidden = true }

    // MARK: Window

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard kind == .main else { return true }
        if sender.styleMask.contains(.fullScreen) {
            sender.toggleFullScreen(nil)
            return false
        }
        sender.orderOut(nil)
        return false
    }

    func windowWillClose(_ notification: Notification) {
        observations = []
        webView.stopLoading()
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        webView.removeFromSuperview()
        app.windowDidClose(self)
    }

    func windowDidBecomeKey(_ notification: Notification) {
        if window?.firstResponder === window { window?.makeFirstResponder(webView) }
    }

    // MARK: Find

    private func hideFindBar() {
        findBar.isHidden = true
        window?.makeFirstResponder(webView)
    }

    private func find(_ text: String, backwards: Bool) {
        guard !text.isEmpty else { return findBar.showResult(found: true) }
        let configuration = WKFindConfiguration()
        configuration.backwards = backwards
        configuration.wraps = true
        webView.find(text, configuration: configuration) { [weak self] result in
            self?.findBar.showResult(found: result.matchFound)
        }
    }

    @objc func showFindBar(_ sender: Any?) {
        findBar.isHidden = false
        findBar.focus()
    }

    @objc func findNext(_ sender: Any?) { find(findBar.text, backwards: false) }
    @objc func findPrevious(_ sender: Any?) { find(findBar.text, backwards: true) }

    // MARK: Page actions

    @objc func goBack(_ sender: Any?) { webView.goBack() }
    @objc func goForward(_ sender: Any?) { webView.goForward() }
    @objc func goHome(_ sender: Any?) { load(app.homeURL) }

    @objc func reloadPage(_ sender: Any?) {
        if !errorView.isHidden { errorView.retry() } else if webView.url == nil { load(app.homeURL) } else { webView.reload() }
    }

    @objc func reloadWithoutCache(_ sender: Any?) { webView.reloadFromOrigin() }

    @objc func zoomIn(_ sender: Any?) { setZoom(webView.pageZoom * 1.1) }
    @objc func zoomOut(_ sender: Any?) { setZoom(webView.pageZoom / 1.1) }
    @objc func resetZoom(_ sender: Any?) {
        webView.magnification = 1
        setZoom(1)
    }

    private func setZoom(_ zoom: Double) {
        webView.pageZoom = min(max(zoom, 0.3), 4)
        Preferences.pageZoom = webView.pageZoom
    }

    @objc func copyPageAddress(_ sender: Any?) {
        guard let url = webView.url else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(url.absoluteString, forType: .string)
    }

    @objc func openPageInBrowser(_ sender: Any?) {
        if let url = webView.url, Site.isWeb(url) { NSWorkspace.shared.open(url) }
    }

    @objc func printPage(_ sender: Any?) {
        guard let window else { return }
        let operation = webView.printOperation(with: .shared)
        // WebKit prints blank pages unless its print view is given a size.
        operation.view?.frame = webView.bounds
        operation.runModal(for: window, delegate: nil, didRun: nil, contextInfo: nil)
    }
}

// MARK: - Toolbar and menu validation

extension BrowserWindowController: NSToolbarDelegate, NSMenuItemValidation, NSToolbarItemValidation {
    private static let back = NSToolbarItem.Identifier("back")
    private static let forward = NSToolbarItem.Identifier("forward")
    private static let reload = NSToolbarItem.Identifier("reload")

    func updateToolbar() {
        guard Preferences.showsToolbar, kind != .popup else {
            window?.toolbar = nil
            return
        }
        guard window?.toolbar == nil else { return }
        let toolbar = NSToolbar(identifier: "Browser")
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        toolbar.allowsUserCustomization = false
        window?.toolbar = toolbar
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [Self.back, Self.forward, .flexibleSpace, Self.reload]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar)
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier identifier: NSToolbarItem.Identifier,
                 willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        let item = NSToolbarItem(itemIdentifier: identifier)
        let (label, symbol, action): (String, String, Selector) = switch identifier {
        case Self.back: ("Back", "chevron.backward", #selector(goBack(_:)))
        case Self.forward: ("Forward", "chevron.forward", #selector(goForward(_:)))
        default: ("Reload", "arrow.clockwise", #selector(reloadPage))
        }
        item.label = label
        item.toolTip = label
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)
        item.action = action
        item.target = self
        item.isBordered = true
        item.isNavigational = identifier != Self.reload
        return item
    }

    func validateToolbarItem(_ item: NSToolbarItem) -> Bool { isEnabled(item.action) }
    func validateMenuItem(_ item: NSMenuItem) -> Bool { isEnabled(item.action) }

    private func isEnabled(_ action: Selector?) -> Bool {
        switch action {
        case #selector(goBack(_:)): webView.canGoBack
        case #selector(goForward(_:)): webView.canGoForward
        case #selector(copyPageAddress), #selector(openPageInBrowser): webView.url != nil
        case #selector(findNext), #selector(findPrevious): !findBar.text.isEmpty
        default: true
        }
    }
}
