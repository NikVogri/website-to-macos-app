import AppKit

@MainActor
enum MainMenu {
    static func make(appName: String) -> NSMenu {
        let main = NSMenu()

        add(to: main, title: appName) { menu in
            menu.item("About \(appName)", #selector(NSApplication.orderFrontStandardAboutPanel(_:)))
            menu.addItem(.separator())
            menu.item("Open External Links in Browser", #selector(AppDelegate.toggleExternalLinks))
            menu.item("Clear Website Data…", #selector(AppDelegate.clearWebsiteData))
            menu.addItem(.separator())
            let services = NSMenu(title: "Services")
            menu.item("Services", nil).submenu = services
            NSApp.servicesMenu = services
            menu.addItem(.separator())
            menu.item("Hide \(appName)", #selector(NSApplication.hide(_:)), "h")
            menu.item("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option])
            menu.item("Show All", #selector(NSApplication.unhideAllApplications(_:)))
            menu.addItem(.separator())
            menu.item("Quit \(appName)", #selector(NSApplication.terminate(_:)), "q")
        }
        add(to: main, title: "File") { menu in
            menu.item("New Window", #selector(AppDelegate.newBrowserWindow), "n")
            menu.item("Close Window", #selector(NSWindow.performClose(_:)), "w")
            menu.addItem(.separator())
            menu.item("Copy Page Address", #selector(BrowserWindowController.copyPageAddress), "c", [.command, .shift])
            menu.item("Open Page in Browser", #selector(BrowserWindowController.openPageInBrowser))
            menu.addItem(.separator())
            menu.item("Print…", #selector(BrowserWindowController.printPage), "p")
        }
        add(to: main, title: "Edit") { menu in
            menu.item("Undo", Selector(("undo:")), "z")
            menu.item("Redo", Selector(("redo:")), "z", [.command, .shift])
            menu.addItem(.separator())
            menu.item("Cut", #selector(NSText.cut(_:)), "x")
            menu.item("Copy", #selector(NSText.copy(_:)), "c")
            menu.item("Paste", #selector(NSText.paste(_:)), "v")
            menu.item("Paste and Match Style", #selector(NSTextView.pasteAsPlainText(_:)), "v",
                      [.command, .option, .shift])
            menu.item("Delete", #selector(NSText.delete(_:)))
            menu.item("Select All", #selector(NSText.selectAll(_:)), "a")
            menu.addItem(.separator())
            menu.item("Find…", #selector(BrowserWindowController.showFindBar), "f")
            menu.item("Find Next", #selector(BrowserWindowController.findNext), "g")
            menu.item("Find Previous", #selector(BrowserWindowController.findPrevious), "g", [.command, .shift])
        }
        add(to: main, title: "View") { menu in
            menu.item("Reload Page", #selector(BrowserWindowController.reloadPage), "r")
            menu.item("Reload Without Cache", #selector(BrowserWindowController.reloadWithoutCache), "r",
                      [.command, .option])
            menu.addItem(.separator())
            menu.item("Actual Size", #selector(BrowserWindowController.resetZoom), "0")
            menu.item("Zoom In", #selector(BrowserWindowController.zoomIn), "+")
            menu.item("Zoom Out", #selector(BrowserWindowController.zoomOut), "-")
            menu.addItem(.separator())
            menu.item("Show Navigation Buttons", #selector(AppDelegate.toggleNavigationButtons))
            menu.item("Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control])
        }
        add(to: main, title: "Go") { menu in
            menu.item("Back", #selector(BrowserWindowController.goBack), "[")
            menu.item("Forward", #selector(BrowserWindowController.goForward), "]")
            menu.item("Home", #selector(BrowserWindowController.goHome), "h", [.command, .shift])
        }
        add(to: main, title: "Window") { menu in
            menu.item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m")
            menu.item("Zoom", #selector(NSWindow.performZoom(_:)))
            menu.addItem(.separator())
            menu.item("Main Window", #selector(AppDelegate.showMainWindow), "1")
            menu.item("Bring All to Front", #selector(NSApplication.arrangeInFront(_:)))
            NSApp.windowsMenu = menu
        }
        return main
    }

    private static func add(to main: NSMenu, title: String, build: (NSMenu) -> Void) {
        let menu = NSMenu(title: title)
        build(menu)
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.submenu = menu
        main.addItem(item)
    }
}

private extension NSMenu {
    @discardableResult
    func item(_ title: String, _ action: Selector?, _ key: String = "",
              _ modifiers: NSEvent.ModifierFlags = .command) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.keyEquivalentModifierMask = modifiers
        addItem(item)
        return item
    }
}
