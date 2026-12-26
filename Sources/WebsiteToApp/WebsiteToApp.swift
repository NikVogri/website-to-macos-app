import SwiftUI

@main
enum Main {
    // Not async: SwiftUI would then run inside a main-actor task that never ends, and no other task
    // on the main actor could start.
    static func main() {
        guard CommandLine.arguments.dropFirst().first == "create" else { return WebsiteToApp.main() }
        Task {
            await CommandLineTool.create(Array(CommandLine.arguments.dropFirst(2)))
            exit(0)
        }
        dispatchMain()
    }
}

struct WebsiteToApp: App {
    @NSApplicationDelegateAdaptor private var delegate: Delegate

    final class Delegate: NSObject, NSApplicationDelegate {
        func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    }

    var body: some Scene {
        Window("Website to App", id: "main") { ContentView() }
            .windowResizability(.contentSize)
    }
}
