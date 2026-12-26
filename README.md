# Disclaimer

This is vibecoded. The code wasn't written or read by a human being.

Prefer to use an actively maintained alternative, such as [tw93's Pake](https://github.com/tw93/pake), which I also used initially, before I started getting some issues with apps not opening on my MacBook.

Use at your own risk.

# Website to App

Turns any website into a standalone Mac app with its own icon, window, menus and Dock entry.

## Build and use

Needs macOS 14 or later to run, and Xcode to build.

```bash
./scripts/build.sh
```

```bash
open "build/Website to App.app"
```

Type an address and choose **Create App**. Apps are saved in `~/Applications`.

The website's best icon is selected for you. To use another, pick one from the row under the address, choose
**Choose Image…**, or drop an image on the large icon.

There is also a command-line mode, for scripts:

```bash
"build/Website to App.app/Contents/MacOS/WebsiteToApp" create github.com --name GitHub
```

Run `create` with no address to see its options.

## How it works

Each generated app is a small copy of `WebAppShell`, a native AppKit program that shows the site with
WebKit, the engine Safari uses. Website to App adds the address, name and icon, then signs the result.

| Folder                 | Contents                                                            |
| ---------------------- | ------------------------------------------------------------------- |
| `Sources/WebsiteToApp` | The app you use: site lookup, icon drawing, app generation          |
| `Sources/WebAppShell`  | The program inside every generated app                              |
| `Sources/Shared`       | The settings format, and the rules for which links belong to a site |

**Cookies and cache.** They are saved on disk separately for each app, so apps don't share sign-ins with
Safari or each other. Give two apps for one site different names to use two accounts. Updating an app
keeps its data. To erase it, use **Clear Website Data** in the app's own menu.

**Links.** Links to other websites open in your default browser, except sign-in pages, which have to stay
in the app. You can change this in the app's menu.

**Closing the window** hides it, so chats and music keep running. Quit with ⌘Q.

## Limits

- Generated apps are signed for local use only. Another Mac will block them unless you sign and notarize
  them with an Apple Developer account.
- Passkeys and browser extensions don't work. Apple limits passkeys to approved browsers.
- Notifications arrive only while the app is running. WebKit has no web push for embedded pages.
- Some sites refuse sign-in from anything but a full browser.
- After changing `WebAppShell`, create existing apps again to update them.

## Tests

```bash
swift test
```

## License

[MIT](LICENSE)
