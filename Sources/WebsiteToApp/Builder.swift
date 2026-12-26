import AppKit
import Observation
import Shared

/// The state behind the window.
@MainActor
@Observable
final class Builder {
    var address = ""
    var name = "" {
        didSet { if name != oldValue, !isFillingIn { nameIsCustom = !name.isEmpty } }
    }
    var opensExternalLinksInBrowser = true
    var showsToolbar = false
    var folder = AppGenerator.defaultFolder

    /// One icon the person can pick.
    struct IconChoice: Identifiable {
        enum ID: Hashable { case website(Int), letter, custom }
        let id: ID
        let label: String
        let image: CGImage
    }

    private(set) var iconChoices: [IconChoice] = []
    private(set) var selectedIcon = IconChoice.ID.letter
    private(set) var isLooking = false
    private(set) var isCreating = false
    private(set) var note: String?
    private(set) var createdApp: URL?
    var error: String?
    var asksToReplace = false

    private var siteIcons: [CGImage] = []
    private var customIcon: CGImage?
    private var nameIsCustom = false
    private var isFillingIn = false

    var url: URL? { Site.url(fromInput: address) }
    var icon: CGImage? { iconChoices.first { $0.id == selectedIcon }?.image }
    var canCreate: Bool { url != nil && name.nonEmpty != nil && !isCreating && !isLooking }

    /// Reads the website once typing pauses. SwiftUI cancels this when the address changes again.
    func lookUpSite() async {
        siteIcons = []
        note = nil
        isLooking = false
        guard let url else {
            fillInName("")
            return updateIcons()
        }
        try? await Task.sleep(for: .milliseconds(500))
        guard !Task.isCancelled else { return }
        isLooking = true
        do {
            let site = try await SiteInspector.inspect(url)
            guard !Task.isCancelled else { return }
            siteIcons = site.icons
            fillInName(site.name)
            if site.icons.isEmpty { note = "This website has no large icon. Use the letter, or choose an image." }
        } catch {
            guard !Task.isCancelled else { return }
            fillInName(SiteInspector.fallbackName(for: url))
            note = "Couldn't reach this website. You can still create the app."
        }
        isLooking = false
        updateIcons()
    }

    private func fillInName(_ text: String) {
        guard !nameIsCustom else { return }
        isFillingIn = true
        name = text
        isFillingIn = false
    }

    /// Rebuilds the choices for a different website. An image the person chose stays selected.
    private func updateIcons() {
        var choices: [IconChoice] = []
        if url != nil {
            choices = siteIcons.enumerated().map { index, image in
                IconChoice(id: .website(index), label: "Website icon \(index + 1)",
                           image: IconRenderer.render(image, name: name))
            }
            choices.append(letterChoice)
        }
        if let customIcon {
            choices.append(IconChoice(id: .custom, label: "Your image", image: IconRenderer.render(customIcon, name: name)))
        }
        iconChoices = choices
        if customIcon == nil || selectedIcon != .custom { selectedIcon = choices.first?.id ?? .letter }
    }

    private var letterChoice: IconChoice {
        IconChoice(id: .letter, label: "Letter", image: IconRenderer.render(nil, name: name))
    }

    /// The letter comes from the app's name.
    func updateLetter() {
        guard let index = iconChoices.firstIndex(where: { $0.id == .letter }) else { return }
        iconChoices[index] = letterChoice
    }

    func selectIcon(_ id: IconChoice.ID) { selectedIcon = id }

    func useIcon(from file: URL) -> Bool {
        guard let data = try? Data(contentsOf: file), let image = SiteInspector.decode(data) else {
            error = "“\(file.lastPathComponent)” isn't an image."
            return false
        }
        customIcon = image
        selectedIcon = .custom
        updateIcons()
        return true
    }

    func create(replacing: Bool = false) async {
        guard let url, let name = name.nonEmpty else { return }
        let config = WebAppConfig(url: url.absoluteString, name: name,
                                  opensExternalLinksInBrowser: opensExternalLinksInBrowser, showsToolbar: showsToolbar)
        let icon = icon ?? IconRenderer.render(nil, name: name)
        let folder = folder
        isCreating = true
        defer { isCreating = false }
        do {
            createdApp = try await Task.detached {
                try AppGenerator.generate(config, icon: icon, in: folder, replacing: replacing)
            }.value
        } catch GeneratorError.alreadyExists {
            asksToReplace = true
        } catch {
            self.error = error.localizedDescription
        }
    }

    func startOver() {
        createdApp = nil
        customIcon = nil
        nameIsCustom = false
        address = ""
        fillInName("")
        updateIcons()
    }
}
