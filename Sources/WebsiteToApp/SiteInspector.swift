import AppKit
import Shared

struct SiteInfo {
    var name: String
    /// The website's icons, best first.
    var icons: [CGImage]
}

/// Finds a website's name and its icons.
enum SiteInspector {
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 12
        configuration.timeoutIntervalForResource = 20
        configuration.httpAdditionalHeaders = ["User-Agent": UserAgent.full]
        return URLSession(configuration: configuration)
    }()

    private struct Manifest: Decodable {
        struct Icon: Decodable {
            let src: String
            let purpose: String?
        }
        let name: String?
        let short_name: String?
        let icons: [Icon]?
    }

    private struct Candidate {
        let url: URL
        /// Added to the pixel size when ranking. Icons made for home screens suit the Dock better.
        let bonus: Int
    }

    private struct RankedIcon {
        let order: Int
        let score: Int
        let image: CGImage
    }

    static func inspect(_ url: URL) async throws -> SiteInfo {
        let (data, response) = try await session.data(from: url)
        let pageURL = response.url ?? url
        let html = String(data: data.prefix(3_000_000), encoding: .utf8)
            ?? String(data: data.prefix(3_000_000), encoding: .isoLatin1) ?? ""
        let head = HTMLHead(html: html)

        var candidates: [Candidate] = []
        var manifest: Manifest?
        if let href = head.links(rel: ["manifest"]).first?.href, let manifestURL = URL(string: href, relativeTo: pageURL),
           let data = try? await fetch(manifestURL) {
            manifest = try? JSONDecoder().decode(Manifest.self, from: data)
            for icon in manifest?.icons ?? [] {
                let purposes = (icon.purpose ?? "any").split(separator: " ")
                guard purposes.contains("any") || purposes.contains("maskable"),
                      let iconURL = URL(string: icon.src, relativeTo: manifestURL) else { continue }
                candidates.append(Candidate(url: iconURL, bonus: purposes.contains("maskable") ? 180 : 150))
            }
        }
        for link in head.links(rel: ["apple-touch-icon", "apple-touch-icon-precomposed", "icon"]) {
            guard let iconURL = URL(string: link.href, relativeTo: pageURL) else { continue }
            candidates.append(Candidate(url: iconURL, bonus: link.rel == "icon" ? 0 : 200))
        }
        // Sites that send visitors to a sign-in page still keep icons at the usual places on their own host.
        for base in Set([url, pageURL].compactMap { URL(string: "/", relativeTo: $0)?.absoluteURL }) {
            candidates.append(Candidate(url: base.appending(path: "apple-touch-icon.png"), bonus: 200))
            candidates.append(Candidate(url: base.appending(path: "favicon.ico"), bonus: 0))
        }

        return SiteInfo(name: name(head: head, manifest: manifest, url: url, pageURL: pageURL),
                        icons: await icons(from: candidates))
    }

    // MARK: Name

    private static func name(head: HTMLHead, manifest: Manifest?, url: URL, pageURL: URL) -> String {
        let fallback = fallbackName(for: url)
        // After a redirect to another site, that site's own name would be wrong.
        let isSameSite = Site.isSame(url, pageURL)
        let declared = isSameSite
            ? [head.meta("apple-mobile-web-app-title"), manifest?.short_name, manifest?.name,
               head.meta("application-name"), head.meta("og:site_name")]
            : []
        if let name = declared.compactMap({ $0?.nonEmpty }).first(where: { $0.count <= 40 }) { return name }

        let parts = (head.title ?? "").split(separator: #/\s+[|\-–—·•:»]\s+|:\s+/#).map(String.init)
        // Prefer the part of the title that matches the address: "Inbox - Fastmail" on fastmail.com.
        let key = fallback.lowercased()
        if let match = parts.first(where: { $0.lowercased().filter(\.isLetter).contains(key) && $0.count <= 30 }) {
            return match
        }
        if isSameSite, parts.count == 1, parts[0].count <= 24 { return parts[0] }
        return fallback
    }

    static func fallbackName(for url: URL) -> String {
        let host = url.host() ?? "Website"
        let domain = Site.registrableDomain(host)
        guard domain.contains("."), domain.contains(where: \.isLetter) else { return host }
        return domain.split(separator: ".").first.map { $0.prefix(1).uppercased() + $0.dropFirst() } ?? host
    }

    // MARK: Icon

    private static func icons(from candidates: [Candidate]) async -> [CGImage] {
        var seen: Set<URL> = []
        let unique = candidates.filter { seen.insert($0.url.absoluteURL).inserted }.prefix(16)
        let icons = await withTaskGroup(of: RankedIcon?.self) { group -> [RankedIcon] in
            for (order, candidate) in unique.enumerated() {
                group.addTask {
                    guard let data = try? await fetch(candidate.url), let image = decode(data) else { return nil }
                    let size = min(image.width, image.height)
                    // Anything smaller looks blurry in the Dock, so a drawn letter is better.
                    guard size >= 48 else { return nil }
                    return RankedIcon(order: order, score: min(size, 512) + candidate.bonus, image: image)
                }
            }
            return await group.reduce(into: []) { icons, icon in icons += [icon].compactMap { $0 } }
        }
        // Sites list the same artwork at many sizes. Keep the best copy of each.
        var looks: [[UInt8]] = []
        var distinct: [CGImage] = []
        for icon in icons.sorted(by: { ($0.score, -$0.order) > ($1.score, -$1.order) }) {
            let look = IconRenderer.fingerprint(icon.image)
            if looks.contains(where: { IconRenderer.isSimilar($0, look) }) { continue }
            looks.append(look)
            distinct.append(icon.image)
        }
        return Array(distinct.prefix(3))
    }

    private static func fetch(_ url: URL) async throws -> Data {
        if url.scheme == "data" { return try Data(contentsOf: url) }
        guard Site.isWeb(url) else { throw URLError(.unsupportedURL) }
        let (data, response) = try await session.data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return data
    }

    /// Decodes any image format macOS knows, including .ico and SVG, at its largest size.
    static func decode(_ data: Data) -> CGImage? {
        guard let image = NSImage(data: data), image.size.width > 0, image.size.height > 0 else { return nil }
        let largest = image.representations.max { $0.pixelsWide < $1.pixelsWide }
        if let bitmap = largest as? NSBitmapImageRep, let result = bitmap.cgImage { return result }
        // Vector images have no pixel size of their own.
        let scale = 1024 / max(image.size.width, image.size.height)
        var rect = CGRect(x: 0, y: 0, width: image.size.width * scale, height: image.size.height * scale)
        return image.cgImage(forProposedRect: &rect, context: nil, hints: nil)
    }
}
