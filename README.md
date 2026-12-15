# Swift

A small, native Mac cleaner with a light blue glass interface. It shows what is taking up space, lets you preview any file, and removes or moves only what you tick.

It runs entirely on your Mac: no account, no subscription, no internet connection. Nothing about your files leaves the computer.

| It looks for | Where | What Clean does |
| --- | --- | --- |
| App caches | `~/Library/Caches` (Apple's own are left alone) | Deletes |
| Logs | `~/Library/Logs` | Deletes |
| Trash | `~/.Trash` | Deletes (empties it) |
| Developer junk | Xcode build data, npm / Gradle / tool caches | Deletes |
| Old downloads | Items in Downloads untouched for 90 days | Moves to Trash |
| Large files | Files over 100 MB in Downloads, Documents, Desktop, Movies, Music, Pictures | Moves to Trash |
| Photos & Videos | Photos and footage over 1 MB in Downloads, Documents, Desktop, Movies, Pictures | Moves to Trash |

Caches, logs and developer junk are ticked for you after a scan. Your own files (downloads, large files, photos, videos) and the Trash never are; you choose them. Photo and music libraries are never listed, so pictures kept inside the Photos app are not touched.

## Photos, videos and moving them off the Mac

- **Preview**: every row has a Preview button that opens the file in Quick Look, without leaving the app.
- **Filters**: All, Videos, Photos and **Chase**. A file counts as Chase when "Chase" appears in its name or in the name of a folder it sits in. Chase files are always listed, whatever their size.
- **Move to…**: tick files, then choose a connected external drive, your Google Drive folder (needs Google Drive for desktop), or any folder. Each file is copied, the copy is checked against the original, and only then does the original go to the Trash. Nothing already at the destination is overwritten.
- Rows can be dragged out of the window, for example onto an upload page in a browser.

## Install

1. Open the latest run under **Actions → Build** and download the **Swift** artifact.
2. Unzip it, open `Swift.dmg`, and drag Swift into Applications.
3. The app is not notarized by Apple, so the first launch is blocked. Open **System Settings → Privacy & Security**, scroll down, and click **Open Anyway**.

Requires macOS 13 or later (Apple silicon or Intel). On macOS 26 and later the buttons are real Liquid Glass; older versions draw frosted-glass buttons instead.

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

To look for a different project word than "Chase", change `projectKeywords` in `Sources/CleanerCore/DiskScanner.swift`.

## How it is put together

- `Sources/CleanerCore`: scanning, removal and moving, plain Foundation, unit tested. It refuses any path outside the folders listed above and never follows symbolic links.
- `Sources/SwiftCleaner`: the SwiftUI app.
