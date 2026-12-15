# Swift

A small, native Mac cleaner with a blue glass interface. It shows what is taking up space and removes only what you tick.

It runs entirely on your Mac: no account, no subscription, no internet connection. Nothing about your files leaves the computer.

| It looks for | Where | What Clean does |
| --- | --- | --- |
| App caches | `~/Library/Caches` (Apple's own are left alone) | Deletes |
| Logs | `~/Library/Logs` | Deletes |
| Trash | `~/.Trash` | Deletes (empties it) |
| Developer junk | Xcode build data, npm / Gradle / tool caches | Deletes |
| Old downloads | Items in Downloads untouched for 90 days | Moves to Trash |
| Large files | Files over 100 MB in Downloads, Documents, Desktop, Movies, Music, Pictures | Moves to Trash |

Caches, logs and developer junk are ticked for you after a scan. Your own files (downloads, large files) and the Trash never are; you choose them. Photo and music libraries are never listed.

## Install

1. Open the latest run under **Actions → Build** and download the **Swift** artifact.
2. Unzip it, open `Swift.dmg`, and drag Swift into Applications.
3. The app is not notarized by Apple, so the first launch is blocked. Open **System Settings → Privacy & Security**, scroll down, and click **Open Anyway**.

Requires macOS 13 or later (Apple silicon or Intel). On macOS 26 and later the panels and buttons are real Liquid Glass; older versions get a frosted-glass look.

macOS will ask before Swift can read Downloads, Documents and Desktop. To include the Trash, turn on Swift under **Privacy & Security → Full Disk Access**.

## Build it yourself

```sh
swift test                 # engine tests
./scripts/build-app.sh     # creates dist/Swift.app, .zip and .dmg
```

Try it on pretend files instead of your real ones:

```sh
./scripts/make-demo-home.sh /tmp/demo-home
open dist/Swift.app --args -CleanerHome /tmp/demo-home
```

## How it is put together

- `Sources/CleanerCore`: scanning and removal, plain Foundation, unit tested. The cleaner refuses any path outside the folders listed above and never follows symbolic links.
- `Sources/SwiftCleaner`: the SwiftUI app.
