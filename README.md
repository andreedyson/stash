# Stash

A native macOS menu bar vault for screenshots, snippets and web links. SwiftUI and AppKit, Apple Vision OCR, Core Image, SQLite FTS5 and Carbon. No package dependencies or model downloads.

## Install

### Homebrew (recommended)

```sh
brew install --cask andreedyson/tap/stash
```

> **Note:** Unsigned open-source build. If macOS Gatekeeper blocks launch, run:
> ```sh
> xattr -dr com.apple.quarantine /Applications/Stash.app
> ```
> Or install with `brew install --cask --no-quarantine andreedyson/tap/stash`.

### Build from source

Use macOS 14+ and a Swift 6.4 toolchain with the macOS SDK.

```sh
swift test
./scripts/build-app.sh
open build/Stash.app
```

To install, quit Stash first and run `./scripts/build-app.sh --install`, then `open /Applications/Stash.app`. This copies an ad-hoc signed build for your Mac. Enable Launch at Login from the installed copy. macOS may require approval under System Settings → General → Login Items.

## Capture and recall

- The first scan reads up to 30 recent images in the macOS screenshot location (Desktop by default). Add Downloads in Settings. Re-scan Folder imports older images. Watching is event-driven, nonrecursive and based on new paths. Replacing an indexed file at the same path does not refresh its OCR.
- Drop images or URLs onto the window. Use Command-Shift-S to clip clipboard images, plain text or HTTP(S) URLs. This global shortcut can override Save As in other apps.
- Command-Shift-Space toggles the window. If unavailable, try Option-Shift-V or use the menu bar icon.
- Command-K focuses search. Combine word prefixes with a bucket and tone. Arrow keys select, Return previews an image or opens a link, Escape dismisses the inspector then hides Stash.
- Command-C copies the image or selected text. Command-Shift-C copies the full OCR or clip text. PinSnap appears when a local bundle is found. Command-Q quits.
- Removing a referenced image keeps its original and excludes that path from future automatic scans. Drop it again to restore it. Removing a clipboard-only image deletes its managed JPEG. Prune Missing Files removes references and thumbnails for unavailable originals, including disconnected volumes.

## Data and privacy

Stash stores its SQLite database, JPEG thumbnails and clipboard-only JPEGs under `~/Library/Application Support/Stash/`. Preferences and excluded paths use macOS UserDefaults. The database contains plaintext OCR and URLs. It is not encrypted by Stash. Original images stay where they are. JPEG sizes are compression targets and vary by content.

Vision and Core Image run in a separate short-lived `StashWorker` binary for each image so the main UI process never links Vision/CoreImage and model memory is released immediately on exit. Text and images stay local. Clipping an HTTP(S) link requests up to 64 KiB of HTML for its title using an ephemeral URL session, following normal redirects. This contacts the destination and may disclose URL parameters to it. The domain is used when the title is unavailable.

The app runs in the menu bar without a Dock icon. Hiding the window tears down the SwiftUI view hierarchy, clears image caches, and releases SQLite page cache memory. Measured open-window physical footprint on macOS 27 is ~18–22 MB (~88–90 MiB RSS including shared system frameworks).
