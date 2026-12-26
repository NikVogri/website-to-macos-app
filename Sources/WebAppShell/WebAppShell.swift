import AppKit

@main
@MainActor
enum WebAppShell {
    // NSApplication holds its delegate weakly.
    private static let delegate = AppDelegate()

    static func main() {
        NSApplication.shared.delegate = delegate
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.run()
    }
}
