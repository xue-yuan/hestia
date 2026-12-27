# Hestia

A small macOS cleanup tool built with SwiftUI. Requires macOS 14 or later.

Hestia finds caches, logs, Xcode data and rebuildable project artifacts, and can uninstall apps along with their leftover files.

## Safety

- Items are only ever moved to the Trash. There is no permanent delete, so space is freed only once you empty the Trash.
- Only allowlisted locations are touched (see `Sources/HestiaCore/Rules.swift`). Every path is checked again before it is moved, and symlinks are rejected.
- Caches of running apps are disabled. This only works for caches whose owning app can be identified.
- When uninstalling an app, only leftovers that exactly match its bundle ID or name are listed. Name-only matches are not selected by default.
- No administrator rights and no network access needed.

## Build

Requires a Swift 6 toolchain.

```sh
./build.sh          # creates build/Hestia.app, signed ad hoc for this Mac
swift test
```

## Command line

Both commands are read-only.

```sh
build/Hestia.app/Contents/MacOS/Hestia --scan ~/workspace   # report cleanable items
build/Hestia.app/Contents/MacOS/Hestia --apps               # list apps and their leftovers
```
