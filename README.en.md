<img src="Assets/AppIcon.png" width="96" alt="OpenKind icon">

# OpenKind

[简体中文](README.md) · [Changelog](CHANGELOG.md)

A native macOS default-app manager. See which app opens each kind of file and link, change many at once, and undo any change.

## Features

- **File types**: browse common extensions by category; search by extension, kind or app; filter by Not Set, Unregistered or Custom; select several and change them together.
- **Inspector**: the system type identifier, extensions that share it, and every app macOS lists as able to open it, each one click from becoming the default.
- **Applications**: the types and links each app opens by default, plus types it can open but doesn't; assign many types to one app with Associate File Types….
- **Remove defaults**: hand every type and link an app opens to other apps in one step. Each item gets a suggested replacement, or send them all to an app of your choice.
- **App Guide**: common Mac apps grouped by task, what each is good at opening, and advice for each kind of file. Installed apps can become the default for their suggested types in one step.
- **Drag and drop**: drop a file on the window to choose how that kind of file opens; drop an app to add it to the list.
- **URL schemes**: `mailto:`, `http:`, `https:`, `ssh:`, `ftp:`, `tel:`, `facetime:` and more, plus your own schemes.
- **Change history and undo**: every change remembers the previous app. Undo one change or a whole batch; items changed again elsewhere are skipped with a reason.
- **Backup and restore**: export to JSON; importing lists the differences before anything changes. Apps that moved, or live on another Mac, are found by bundle identifier.
- **In-app updates**: checks GitHub for stable releases at most once a day, verifies the download's SHA-256, and lets an installer replace and reopen OpenKind.
- Picks up changes made in Finder's Get Info when you return to OpenKind.
- **Settings**: appearance (System, Light or Dark), language (English or Simplified Chinese, with an instant relaunch), start page, where to look for apps, beta updates and more.

### Shortcuts

| Action | Shortcut |
| --- | --- |
| Change the default app for the selection | ⌘E |
| Remove an app's defaults | ⌥⌘E |
| Undo the last change | ⌥⌘Z |
| Add a file type / URL scheme / app | ⌘N / ⇧⌘N / ⌥⌘N |
| Import / export a backup | ⌘O / ⇧⌘E |
| Refresh | ⌘R |
| File Types / Applications / URL Schemes / App Guide / Change History | ⌘1 / ⌘2 / ⌘3 / ⌘4 / ⌘5 |
| Show or hide the inspector | ⌃⌘I |
| Settings | ⌘, |

Double-click a row to choose an app. Right-click to show an app in Finder, copy extensions or remove custom entries.

## Download and install

Download `OpenKind-vX.Y.Z-macOS-universal.dmg` from [GitHub Releases](https://github.com/Amayakite/OpenKind/releases), open it and double-click **Install OpenKind**. The installer quits a running copy, replaces it and opens the new version. Alternatively, download the ZIP and drag OpenKind.app into Applications.

- Requires macOS 14 or later; universal for Apple silicon and Intel.
- The app is ad-hoc signed and not notarized by Apple. If macOS blocks the first launch, right-click the app in Finder and choose Open.
- From 0.7.0 on, later versions install from **Check for Updates…** inside OpenKind.

## Good to know

- The file type list holds common built-in extensions plus the ones you add; **it is not every type macOS knows**. The Applications page scans the usual Applications folders plus apps that are already defaults or that you added; it does not scan whole disks.
- Several extensions can share one system type (such as `.jpg` and `.jpeg`); changing one changes all of them. OpenKind says so beforehand and in the history.
- macOS cannot clear a default, so a change to a type that had no default cannot be undone. Remove Defaults likewise hands each type to another app rather than clearing it.
- Changing `http` or `https` makes macOS ask you to confirm the default browser; if you decline, OpenKind reports the change as not made.
- Whether an app really opens a file depends on the app. OpenKind warns when you pick an app macOS doesn't list.
- The App Guide is a curated list, not an endorsement; check each app's website for current prices and features.

## Privacy

OpenKind reads and changes the current user's defaults through `NSWorkspace` and `UTType`, and reads them back after each change. Custom entries, added apps and settings stay in local preferences; history is stored in `~/Library/Application Support/OpenKind/history.json`. The only network request is the update check to the GitHub API, which you can turn off in Settings. Nothing is uploaded.

To keep settings from early versions, the bundle identifier remains `local.default-app-manager`.

## Building

Requires macOS 14 and Xcode or the Command Line Tools with Swift.

```sh
swift run OpenKindChecks        # core logic checks
./scripts/build-app.sh          # builds build/OpenKind.app and build/Install OpenKind.app
open build/OpenKind.app
```

See [docs/RELEASING.md](docs/RELEASING.md) for universal builds, packaging and releases.

## License

The repository is public for viewing and maintenance; no open-source license has been chosen yet. Without the copyright holder's permission, a public repository does not grant permission to copy, modify or redistribute it.
