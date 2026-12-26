import AppKit
import CryptoKit
import Shared

enum GeneratorError: LocalizedError {
    case alreadyExists(URL)
    case notOurs(URL)
    case isRunning(String)
    case missingShell

    var errorDescription: String? {
        switch self {
        case .alreadyExists(let url): "“\(url.lastPathComponent)” already exists."
        case .notOurs(let url): "“\(url.lastPathComponent)” is a different app that wasn't made here. Choose another name."
        case .isRunning(let name): "“\(name)” is open. Quit it, then try again."
        case .missingShell: "Website to App is damaged. Build it again with scripts/build.sh."
        }
    }
}

/// Assembles, signs and installs a standalone app for a website.
enum AppGenerator {
    static let defaultFolder = FileManager.default.homeDirectoryForCurrentUser.appending(path: "Applications")

    static func appURL(name: String, in folder: URL) -> URL {
        folder.appending(path: "\(fileName(name)).app")
    }

    /// Replacing an app keeps its identifier, and with it the cookies and sign-ins saved under it.
    static func generate(_ config: WebAppConfig, icon: CGImage, in folder: URL, replacing: Bool) throws -> URL {
        guard let shell = Bundle.main.executableURL?.deletingLastPathComponent().appending(path: "WebAppShell"),
              FileManager.default.isExecutableFile(atPath: shell.path) else { throw GeneratorError.missingShell }

        let files = FileManager.default
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        let destination = appURL(name: config.name, in: folder)
        var identifier = newIdentifier(for: config)
        if files.fileExists(atPath: destination.path) {
            let info = NSDictionary(contentsOf: destination.appending(path: "Contents/Info.plist")) as? [String: Any]
            guard WebAppConfig(infoDictionary: info) != nil, let existing = info?["CFBundleIdentifier"] as? String
            else { throw GeneratorError.notOurs(destination) }
            guard replacing else { throw GeneratorError.alreadyExists(destination) }
            identifier = existing
        }
        guard NSRunningApplication.runningApplications(withBundleIdentifier: identifier).isEmpty else {
            throw GeneratorError.isRunning(config.name)
        }

        // Build in a temporary folder on the same disk, so a failure never leaves a broken app behind.
        let staging = try files.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: folder, create: true)
        defer { try? files.removeItem(at: staging) }
        let bundle = staging.appending(path: destination.lastPathComponent)
        let contents = bundle.appending(path: "Contents")
        let executable = executableName(config.name)
        for name in ["MacOS", "Resources"] {
            try files.createDirectory(at: contents.appending(path: name), withIntermediateDirectories: true)
        }
        try files.copyItem(at: shell, to: contents.appending(path: "MacOS/\(executable)"))
        try IconRenderer.writeICNS(icon, to: contents.appending(path: "Resources/AppIcon.icns"))
        let info = try infoPlist(config, identifier: identifier, executable: executable)
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            .write(to: contents.appending(path: "Info.plist"))
        // Apple silicon only runs signed code. "-" signs for this Mac without a developer account.
        try Command.run("/usr/bin/codesign", ["--force", "--sign", "-", bundle.path])

        if files.fileExists(atPath: destination.path) {
            _ = try files.replaceItemAt(destination, withItemAt: bundle)
        } else {
            try files.moveItem(at: bundle, to: destination)
        }
        LSRegisterURL(destination as CFURL, true)
        return destination
    }

    private static func infoPlist(_ config: WebAppConfig, identifier: String, executable: String) throws -> [String: Any] {
        [
            "CFBundleIdentifier": identifier,
            "CFBundleName": config.name,
            "CFBundleDisplayName": config.name,
            "CFBundleExecutable": executable,
            "CFBundleIconFile": "AppIcon",
            "CFBundlePackageType": "APPL",
            "CFBundleInfoDictionaryVersion": "6.0",
            "CFBundleShortVersionString": "1.0",
            "CFBundleVersion": "1",
            "LSMinimumSystemVersion": "14.0",
            "NSPrincipalClass": "NSApplication",
            "NSHighResolutionCapable": true,
            // Marks downloaded files as coming from the internet, so Gatekeeper checks them.
            "LSFileQuarantineEnabled": true,
            "NSAppTransportSecurity": ["NSAllowsArbitraryLoadsInWebContent": true, "NSAllowsLocalNetworking": true],
            "NSCameraUsageDescription": "Websites you allow can use the camera, for example in video calls.",
            "NSMicrophoneUsageDescription": "Websites you allow can use the microphone, for example in calls.",
            "NSLocationUsageDescription": "Websites you allow can use your location.",
            "NSLocationWhenInUseUsageDescription": "Websites you allow can use your location.",
            "NSLocalNetworkUsageDescription": "This app shows a website that may be on your local network.",
            WebAppConfig.infoPlistKey: try config.plistValue(),
        ]
    }

    // MARK: Names

    /// Depends on the address and the name, so two apps for one site can be signed in to different accounts.
    private static func newIdentifier(for config: WebAppConfig) -> String {
        let digest = SHA256.hash(data: Data("\(config.url)\n\(config.name)".utf8))
        let hash = digest.prefix(4).map { String(format: "%02x", $0) }.joined()
        let host = (URL(string: config.url)?.host() ?? "site").lowercased()
            .replacing(#/[^a-z0-9]+/#, with: "-").prefix(40)
        return "local.websitetoapp.\(host)-\(hash)"
    }

    private static func fileName(_ name: String) -> String {
        let cleaned = name.replacing(#/[\/:\x00-\x1f]+/#, with: "-")
            .trimmingCharacters(in: CharacterSet(charactersIn: ".").union(.whitespaces))
        return cleaned.isEmpty ? "Website" : String(cleaned.prefix(60))
    }

    private static func executableName(_ name: String) -> String {
        let ascii = name.replacing(#/[^A-Za-z0-9]+/#, with: "")
        return ascii.isEmpty ? "WebApp" : ascii
    }
}
