import AppKit
import Shared

enum CommandLineTool {
    static let usage = """
        usage: WebsiteToApp create <url> [options]
          --name <name>       App name (default: the website's own name)
          --icon <file>       Image to use as the icon (default: the website's icon)
          --output <folder>   Where to put the app (default: ~/Applications)
          --toolbar           Show back, forward and reload buttons
          --links-in-app      Open links to other websites inside the app
          --replace           Update the app if it exists, keeping its cookies
        """

    static func create(_ arguments: [String]) async {
        do {
            var values: [String: String] = [:]
            var flags: Set<String> = []
            var address: String?
            var rest = arguments[...]
            while let argument = rest.popFirst() {
                switch argument {
                case "--name", "--icon", "--output":
                    guard let value = rest.popFirst() else { return fail("\(argument) needs a value.\n\(usage)") }
                    values[argument] = value
                case "--toolbar", "--links-in-app", "--replace": flags.insert(argument)
                default:
                    guard !argument.hasPrefix("-"), address == nil else { return fail(usage) }
                    address = argument
                }
            }
            guard let address, let url = Site.url(fromInput: address) else { return fail(usage) }

            var site = SiteInfo(name: SiteInspector.fallbackName(for: url), icons: [])
            do { site = try await SiteInspector.inspect(url) } catch {
                print("Couldn't read the website (\(error.localizedDescription)). Using a plain icon.")
            }
            if let path = values["--icon"] {
                guard let data = FileManager.default.contents(atPath: path), let image = SiteInspector.decode(data)
                else { return fail("Couldn't read the image at \(path).") }
                site.icons = [image]
            }
            let name = values["--name"]?.nonEmpty ?? site.name
            let config = WebAppConfig(
                url: url.absoluteString, name: name,
                opensExternalLinksInBrowser: !flags.contains("--links-in-app"),
                showsToolbar: flags.contains("--toolbar"))
            let app = try AppGenerator.generate(
                config, icon: IconRenderer.render(site.icons.first, name: name),
                in: values["--output"].map { URL(filePath: $0) } ?? AppGenerator.defaultFolder,
                replacing: flags.contains("--replace"))
            print(app.path)
        } catch {
            fail(error.localizedDescription)
        }
    }

    private static func fail(_ message: String) {
        FileHandle.standardError.write(Data((message + "\n").utf8))
        exit(1)
    }
}
