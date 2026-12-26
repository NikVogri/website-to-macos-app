import AppKit
import Shared
import UserNotifications
import WebKit

/// Connects web notifications and app badges, which WebKit doesn't offer to embedded web views, to macOS.
@MainActor
final class WebBridge: NSObject, WKScriptMessageHandlerWithReply, UNUserNotificationCenterDelegate {
    let userContentController = WKUserContentController()
    var onNotificationClick: ((WKWebView?) -> Void)?

    private struct Source {
        weak var webView: WKWebView?
        let frame: WKFrameInfo
        let pageID: String
    }

    private let homeURL: URL
    private var sources: [String: Source] = [:]

    init(homeURL: URL) {
        self.homeURL = homeURL
        super.init()
        userContentController.addScriptMessageHandler(self, contentWorld: .page, name: "webapp")
        UNUserNotificationCenter.current().delegate = self
    }

    func start() async {
        installScript(permission: await currentPermission())
    }

    private func currentPermission() async -> String {
        switch await UNUserNotificationCenter.current().notificationSettings().authorizationStatus {
        case .authorized, .provisional: "granted"
        case .denied: "denied"
        default: "default"
        }
    }

    private func installScript(permission: String) {
        let source = Self.script
            .replacingOccurrences(of: "__PERMISSION__", with: permission)
            .replacingOccurrences(of: "__DOMAIN__", with: Site.registrableDomain(homeURL.host() ?? ""))
        userContentController.removeAllUserScripts()
        userContentController.addUserScript(
            WKUserScript(source: source, injectionTime: .atDocumentStart, forMainFrameOnly: false))
    }

    // MARK: Messages from pages

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage)
        async -> (Any?, String?) {
        // Other websites, such as ads in frames, must not notify under this app's name.
        let origin = message.frameInfo.securityOrigin
        guard Site.registrableDomain(origin.host) == Site.registrableDomain(homeURL.host() ?? ""),
              let body = message.body as? [String: Any], let type = body["type"] as? String
        else { return ("denied", nil) }

        switch type {
        case "requestPermission":
            _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
            let permission = await currentPermission()
            installScript(permission: permission)
            return (permission, nil)
        case "notify":
            return (await notify(body, from: message), nil)
        case "closeNotification":
            if let id = body["id"] as? String {
                UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [id])
                sources[id] = nil
            }
            return (true, nil)
        case "badge":
            NSApp.dockTile.badgeLabel = (body["label"] as? String).flatMap { $0.isEmpty ? nil : String($0.prefix(6)) }
            return (true, nil)
        default:
            return (nil, "Unknown message")
        }
    }

    private func notify(_ body: [String: Any], from message: WKScriptMessage) async -> Bool {
        guard let id = body["id"] as? String, let pageID = body["pageID"] as? String,
              await currentPermission() == "granted" else { return false }
        let content = UNMutableNotificationContent()
        content.title = body["title"] as? String ?? ""
        content.body = body["body"] as? String ?? ""
        if body["silent"] as? Bool != true { content.sound = .default }
        sources[id] = Source(webView: message.webView, frame: message.frameInfo, pageID: pageID)
        do {
            try await UNUserNotificationCenter.current().add(
                UNNotificationRequest(identifier: id, content: content, trigger: nil))
            return true
        } catch {
            sources[id] = nil
            return false
        }
    }

    // MARK: Notification Center

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification)
        async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            didReceive response: UNNotificationResponse) async {
        let id = response.notification.request.identifier
        await handleClick(id)
    }

    private func handleClick(_ id: String) {
        let source = sources.removeValue(forKey: id)
        onNotificationClick?(source?.webView)
        guard let source, let webView = source.webView else { return }
        webView.callAsyncJavaScript(
            "window.__webAppNotificationClicked?.(pageID, id)", arguments: ["pageID": source.pageID, "id": id],
            in: source.frame, in: .page, completionHandler: nil)
    }

    // MARK: Page script

    private static let script = """
    (() => {
      const domain = "__DOMAIN__";
      const host = location.hostname;
      const isHome = host === domain || host.endsWith("." + domain);
      if (!isHome || !window.webkit?.messageHandlers?.webapp) return;

      const handler = window.webkit.messageHandlers.webapp;
      const post = (message) => handler.postMessage(message);
      const pageID = Math.random().toString(36).slice(2);
      const active = new Map();
      let permission = "__PERMISSION__";
      let count = 0;

      class Notification extends EventTarget {
        #id = `${pageID}-${++count}`;

        constructor(title, options = {}) {
          super();
          if (arguments.length === 0) throw new TypeError("Not enough arguments");
          this.title = String(title);
          this.body = options.body == null ? "" : String(options.body);
          this.tag = options.tag == null ? "" : String(options.tag);
          this.icon = options.icon ?? "";
          this.data = options.data ?? null;
          this.silent = options.silent ?? null;
          this.onclick = this.onshow = this.onclose = this.onerror = null;
          if (this.tag) for (const other of [...active.values()]) if (other.tag === this.tag) other.close();
          active.set(this.#id, this);
          const message = { type: "notify", id: this.#id, pageID, title: this.title, body: this.body,
                            silent: this.silent === true };
          const shown = permission === "granted" ? post(message) : Promise.resolve(false);
          shown.then((ok) => {
            if (!ok) active.delete(this.#id);
            this.#emit(ok ? "show" : "error");
          });
        }

        close() {
          if (!active.delete(this.#id)) return;
          post({ type: "closeNotification", id: this.#id });
          this.#emit("close");
        }

        #emit(type) {
          const event = new Event(type, { cancelable: true });
          this.dispatchEvent(event);
          const callback = this["on" + type];
          if (typeof callback === "function") callback.call(this, event);
        }

        static clicked(id) {
          const notification = active.get(id);
          active.delete(id);
          notification?.#emit("click");
        }

        static get permission() { return permission; }
        static get maxActions() { return 0; }
        static async requestPermission(callback) {
          permission = await post({ type: "requestPermission" });
          callback?.(permission);
          return permission;
        }
      }

      const clicked = Notification.clicked;
      delete Notification.clicked;
      const define = (target, name, value) =>
        Object.defineProperty(target, name, { value, writable: true, configurable: true });
      define(window, "__webAppNotificationClicked", (page, id) => { if (page === pageID) clicked(id); });
      define(window, "Notification", Notification);

      if (window.ServiceWorkerRegistration) {
        define(ServiceWorkerRegistration.prototype, "showNotification", async (title, options) => {
          if (permission !== "granted") throw new TypeError("Notification permission was not granted");
          new Notification(title, options);
        });
        define(ServiceWorkerRegistration.prototype, "getNotifications", async () => [...active.values()]);
      }

      // Pages often ask through the Permissions API instead of reading Notification.permission.
      const query = navigator.permissions?.query?.bind(navigator.permissions);
      if (query) {
        define(navigator.permissions, "query", async (descriptor) => {
          if (descriptor?.name !== "notifications") return query(descriptor);
          const status = new EventTarget();
          status.name = "notifications";
          status.state = permission === "default" ? "prompt" : permission;
          status.onchange = null;
          return status;
        });
      }

      const badge = (label) => post({ type: "badge", label }).then(() => undefined);
      define(navigator, "setAppBadge", (value) =>
        badge(value === undefined ? "•" : Number(value) > 0 ? String(Math.floor(value)) : ""));
      define(navigator, "clearAppBadge", () => badge(""));
    })();
    """
}
