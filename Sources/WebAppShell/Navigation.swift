import AppKit
import Shared
import WebKit

// MARK: - Links, redirects, downloads

extension BrowserWindowController: WKNavigationDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url else { return decisionHandler(.cancel) }

        switch url.scheme?.lowercased() {
        case "http", "https", "about", "blob", "data": break
        case "file": return decisionHandler(.cancel)
        default:
            openInOtherApp(url)
            return decisionHandler(.cancel)
        }
        if action.shouldPerformDownload { return decisionHandler(.download) }
        // Frames load freely. A missing target frame means a new window, handled in createWebViewWith.
        guard action.targetFrame?.isMainFrame == true else { return decisionHandler(.allow) }

        let isLinkClick = action.navigationType == .linkActivated && !isFollowingLink
        let isFirstPage = awaitsFirstPage && Site.isWeb(url)
        if isLinkClick || isFirstPage, opensInBrowser(url) {
            decisionHandler(.cancel)
            NSWorkspace.shared.open(url)
            if isFirstPage { close() }
            return
        }
        if isFirstPage { awaitsFirstPage = false }

        if isLinkClick, action.modifierFlags.contains(.command) {
            decisionHandler(.cancel)
            let controller = app.openWindow(kind: .secondary)
            controller.showWindow(nil)
            controller.load(url)
            return
        }
        if isLinkClick { isFollowingLink = true }
        decisionHandler(.allow)
    }

    private func opensInBrowser(_ url: URL) -> Bool {
        guard Preferences.opensExternalLinksInBrowser, Site.isWeb(url) else { return false }
        if Site.isOutboundRedirect(url) { return true }
        // The page on screen can be another site's, such as a sign-in page. Its own links stay here too.
        return !Site.isSame(url, app.homeURL) && !Site.isSame(url, webView.url) && !Site.isSignIn(url)
    }

    private func openInOtherApp(_ url: URL) {
        guard let scheme = url.scheme?.lowercased(), scheme != "javascript",
              let handler = NSWorkspace.shared.urlForApplication(toOpen: url) else { return }
        if ["mailto", "tel", "sms", "facetime"].contains(scheme) {
            NSWorkspace.shared.open(url)
            return
        }
        let name = FileManager.default.displayName(atPath: handler.path)
        present(message: "Open “\(name)”?", detail: "This page wants to open a link in another app.",
                buttons: ["Open", "Cancel"]) { choice, _ in
            if choice == 0 { NSWorkspace.shared.open(url) }
        }
    }

    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse,
                 decisionHandler: @escaping @MainActor @Sendable (WKNavigationResponsePolicy) -> Void) {
        let disposition = (response.response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Disposition")
        let isAttachment = disposition?.lowercased().hasPrefix("attachment") == true
        decisionHandler(isAttachment || !response.canShowMIMEType ? .download : .allow)
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        startedDownload(download)
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        startedDownload(download)
    }

    private func startedDownload(_ download: WKDownload) {
        app.downloads.track(download)
        isFollowingLink = false
        // A window opened only to start a download would stay blank.
        if kind == .popup, webView.backForwardList.currentItem == nil { close() }
    }

    // MARK: Progress

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        isFollowingLink = false
        hideError()
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        isFollowingLink = false
        showError(error as NSError)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        isFollowingLink = false
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        isFollowingLink = false
        webView.reload()
    }

    // MARK: HTTP sign-in

    func webView(_ webView: WKWebView, didReceive challenge: URLAuthenticationChallenge,
                 completionHandler: @escaping @MainActor @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        let space = challenge.protectionSpace
        guard [NSURLAuthenticationMethodHTTPBasic, NSURLAuthenticationMethodHTTPDigest, NSURLAuthenticationMethodNTLM]
            .contains(space.authenticationMethod) else { return completionHandler(.performDefaultHandling, nil) }

        let user = NSTextField(frame: NSRect(x: 0, y: 32, width: 260, height: 24))
        user.placeholderString = "User name"
        user.stringValue = challenge.proposedCredential?.user ?? ""
        let password = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        password.placeholderString = "Password"
        user.nextKeyView = password
        let fields = NSView(frame: NSRect(x: 0, y: 0, width: 260, height: 56))
        fields.addSubview(user)
        fields.addSubview(password)

        let failed = challenge.previousFailureCount > 0
        let secure = space.receivesCredentialSecurely ? "" : " Your password will be sent unencrypted."
        present(message: "Sign in to \(space.host)",
                detail: (failed ? "That user name or password was incorrect." : "This website requires a password.") + secure,
                buttons: ["Sign In", "Cancel"], accessory: fields, focus: user) { choice, _ in
            guard choice == 0 else { return completionHandler(.cancelAuthenticationChallenge, nil) }
            completionHandler(.useCredential, URLCredential(
                user: user.stringValue, password: password.stringValue, persistence: .forSession))
        }
    }
}

// MARK: - New windows, dialogs, permissions

extension BrowserWindowController: WKUIDelegate {
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        let url = action.request.url.flatMap { $0.absoluteString.isEmpty || $0.scheme == "about" ? nil : $0 }
        // Pages give sign-in and share popups a size. Without one, it's an ordinary link.
        let isSized = windowFeatures.width != nil || windowFeatures.height != nil
        if let url, Site.isWeb(url), !isSized, opensInBrowser(url) {
            NSWorkspace.shared.open(url)
            return nil
        }

        // WebKit requires the configuration it passes in. It links the new window to its opener, which
        // sign-in popups use to report back.
        let controller = app.openWindow(kind: .popup, configuration: configuration)
        controller.awaitsFirstPage = url == nil && !isSized
        if let popup = controller.window, let window {
            let size = NSSize(width: max(windowFeatures.width?.doubleValue ?? window.frame.width, 320),
                              height: max(windowFeatures.height?.doubleValue ?? window.frame.height - 28, 240))
            popup.setContentSize(size)
            // Center sized popups. Offset full-size windows so they don't hide the one they came from.
            let offset: CGFloat = isSized ? 0 : 28
            let origin = NSPoint(x: window.frame.midX - popup.frame.width / 2 + offset,
                                 y: window.frame.midY - popup.frame.height / 2 - offset)
            popup.setFrame(popup.constrainFrameRect(NSRect(origin: origin, size: popup.frame.size), to: window.screen),
                           display: false)
        }
        controller.showWindow(nil)
        return controller.webView
    }

    func webViewDidClose(_ webView: WKWebView) {
        if kind != .main { close() }
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping @MainActor @Sendable () -> Void) {
        present(message: title(for: frame), detail: message, buttons: ["OK"]) { _, _ in completionHandler() }
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping @MainActor @Sendable (Bool) -> Void) {
        present(message: title(for: frame), detail: message, buttons: ["OK", "Cancel"]) { choice, _ in
            completionHandler(choice == 0)
        }
    }

    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?,
                 initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping @MainActor @Sendable (String?) -> Void) {
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.stringValue = defaultText ?? ""
        present(message: title(for: frame), detail: prompt, buttons: ["OK", "Cancel"], accessory: field, focus: field) {
            choice, _ in completionHandler(choice == 0 ? field.stringValue : nil)
        }
    }

    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters,
                 initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping @MainActor @Sendable ([URL]?) -> Void) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = parameters.allowsMultipleSelection
        panel.canChooseDirectories = parameters.allowsDirectories
        panel.canChooseFiles = true
        guard let window else { return completionHandler(nil) }
        panel.beginSheetModal(for: window) { completionHandler($0 == .OK ? panel.urls : nil) }
    }

    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
                 initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType,
                 decisionHandler: @escaping @MainActor @Sendable (WKPermissionDecision) -> Void) {
        decisionHandler(.prompt)
    }

    #if compiler(>=6.4)
    @available(macOS 27.0, *)
    func webView(_ webView: WKWebView, requestGeolocationPermissionFor origin: WKSecurityOrigin,
                 initiatedByFrame frame: WKFrameInfo,
                 decisionHandler: @escaping @MainActor @Sendable (WKPermissionDecision) -> Void) {
        decisionHandler(.prompt)
    }
    #endif

    /// Names the website behind a dialog when it isn't the app's own.
    private func title(for frame: WKFrameInfo) -> String {
        let host = frame.securityOrigin.host
        let isHome = Site.registrableDomain(host) == Site.registrableDomain(app.homeURL.host() ?? "")
        return isHome || host.isEmpty ? app.config.name : host
    }

    private func present(message: String, detail: String, buttons: [String], accessory: NSView? = nil,
                         focus: NSView? = nil, completion: @escaping (Int, NSAlert) -> Void) {
        let alert = NSAlert()
        alert.messageText = message
        alert.informativeText = detail
        buttons.forEach { alert.addButton(withTitle: $0) }
        alert.accessoryView = accessory
        alert.window.initialFirstResponder = focus
        let finish = { (response: NSApplication.ModalResponse) in
            completion(response.rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue, alert)
        }
        if let window, window.isVisible, window.attachedSheet == nil {
            alert.beginSheetModal(for: window, completionHandler: finish)
        } else {
            finish(alert.runModal())
        }
    }
}
