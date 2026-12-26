import Foundation

/// Decides which URLs belong to an app's website.
public enum Site {
    /// Hosting domains where each subdomain is a different owner's website.
    private static let sharedHosts: Set<String> = [
        "github.io", "gitlab.io", "vercel.app", "netlify.app", "pages.dev", "workers.dev", "web.app",
        "firebaseapp.com", "herokuapp.com", "fly.dev", "onrender.com", "blogspot.com", "wordpress.com",
        "tumblr.com", "myshopify.com", "substack.com", "notion.site", "webflow.io", "azurewebsites.net",
    ]

    /// Second-level labels used in country domains, such as "co" in example.co.uk.
    private static let countrySecondLevels: Set<String> = [
        "co", "com", "org", "net", "gov", "edu", "ac", "ne", "or", "go", "gob", "nom", "ltd", "plc", "sch",
    ]

    /// The part of a host that identifies its owner: "mail.google.com" becomes "google.com".
    /// This approximates the Public Suffix List, which macOS doesn't expose.
    public static func registrableDomain(_ host: String) -> String {
        let host = host.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
        let labels = host.split(separator: ".").map(String.init)
        let isIPAddress = host.contains(":") || (labels.count == 4 && labels.allSatisfy { Int($0) != nil })
        guard labels.count > 2, !isIPAddress else { return host }

        let lastTwo = labels.suffix(2).joined(separator: ".")
        let isCountryDomain = labels[labels.count - 1].count == 2
            && countrySecondLevels.contains(labels[labels.count - 2])
        let count = sharedHosts.contains(lastTwo) || isCountryDomain ? 3 : 2
        return labels.suffix(count).joined(separator: ".")
    }

    public static func isSame(_ a: URL?, _ b: URL?) -> Bool {
        guard let a = a?.host(), let b = b?.host() else { return false }
        return registrableDomain(a) == registrableDomain(b)
    }

    public static func isWeb(_ url: URL) -> Bool {
        ["http", "https"].contains(url.scheme?.lowercased())
    }

    // MARK: Sign-in pages

    private static let signInHosts: Set<String> = [
        "accounts.google.com", "accounts.youtube.com", "appleid.apple.com", "idmsa.apple.com",
        "login.microsoftonline.com", "login.live.com", "login.microsoft.com", "login.yahoo.com",
        "id.atlassian.com", "auth.openai.com", "challenges.cloudflare.com",
    ]
    private static let signInDomains: Set<String> = [
        "okta.com", "oktapreview.com", "okta-emea.com", "auth0.com", "onelogin.com", "duosecurity.com",
        "b2clogin.com", "pingidentity.com", "pingone.com", "workos.com", "clerk.com", "stytch.com",
    ]
    private static let signInPathParts: Set<String> = [
        "oauth", "oauth2", "authorize", "saml", "saml2", "sso", "openid-connect",
    ]

    /// Sign-in pages must load inside the app. In another browser, the session cookie would end up there.
    public static func isSignIn(_ url: URL) -> Bool {
        guard let host = url.host()?.lowercased() else { return false }
        if signInHosts.contains(host) || signInDomains.contains(registrableDomain(host)) { return true }
        let parts = url.pathComponents.map { $0.lowercased() }
        if parts.contains(where: signInPathParts.contains) { return true }
        switch registrableDomain(host) {
        case "github.com", "gitlab.com": return parts.dropFirst().first == "login" || parts.contains("sign_in")
        case "facebook.com": return parts.contains("login.php") || parts.contains("dialog")
        default: return false
        }
    }

    /// Pages that a site routes its outbound links through. They look internal but lead elsewhere.
    public static func isOutboundRedirect(_ url: URL) -> Bool {
        guard let host = url.host()?.lowercased() else { return false }
        let path = url.path()
        switch host {
        case "l.facebook.com", "lm.facebook.com", "l.messenger.com", "l.instagram.com", "out.reddit.com":
            return true
        case "youtube.com", "www.youtube.com": return path == "/redirect"
        case "steamcommunity.com": return path.hasPrefix("/linkfilter")
        case "www.linkedin.com": return path.hasPrefix("/safety/go") || path.hasPrefix("/redir/")
        default:
            return path == "/url" && registrableDomain(host).hasPrefix("google.")
        }
    }

    /// Turns what a person types into a URL. Local addresses rarely have certificates, so they get http.
    public static func url(fromInput input: String) -> URL? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !text.contains(where: \.isWhitespace) else { return nil }
        var candidate = text
        if !text.contains("://") {
            let host = text.prefix { $0 != "/" && $0 != ":" && $0 != "?" }.lowercased()
            let isLocal = host == "localhost" || host.hasSuffix(".local")
                || host.split(separator: ".").allSatisfy { Int($0) != nil }
            candidate = (isLocal ? "http://" : "https://") + text
        }
        guard let url = URL(string: candidate), isWeb(url), let host = url.host(), !host.isEmpty,
              host.contains(".") || host.contains(":") || host == "localhost"
        else { return nil }
        return url
    }
}
