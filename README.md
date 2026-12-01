# Diario

A private journal app for macOS, written in SwiftUI. It works like Apple's Journal, but lets you lay out each entry the way you want: images where you choose, at the size you choose, and a cover framed exactly as you like.

Everything stays on your Mac. There is no account, no server and no sync.

## Features

- **Locked by default.** The app asks for Touch ID (or your Mac password) on launch, and locks again with ⌘L or when the screen sleeps.
- **Home page.** Entries are grouped by month and shown as cards with cover, title, date and place. Search looks inside the text of every entry.
- **Block editor.** An entry is a column of blocks you can reorder by dragging:
  - text, with title, heading, body and quote styles, plus bold, italic and underline
  - image rows, with one or several images side by side and left, centre or right alignment
  - tables, with an optional header row
- **Free image sizing.** Each image has three handles: the corner scales it, the right and bottom edges crop it.
- **Exact cover framing.** Pick any image as the cover, then drag and zoom to choose what shows. The card and the entry use the same framing.
- **Places and map.** Add places with worldwide suggestions from Apple Maps. New entries start with your current location. A map view shows every place, grouped into pins that open their entries.
- **Read-only until you press Edit.** Existing entries open locked so you cannot change them by accident.
- **Import from Apple Journal.** Reads the folder Apple Journal exports (`Entries` and `Resources`) and brings in text, photos, inline images and map locations.
- **Backup and restore.** Export the whole journal, images included, to a single `.zip`, and import it on another Mac. Importing only adds entries that are not already there.

## Requirements

- macOS 27 or later
- Xcode 27 or later
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`)

## Build and run

The Xcode project is generated from `project.yml` and is not checked in.

```sh
xcodegen generate
xcodebuild -project Diario.xcodeproj -scheme Diario -destination 'platform=macOS' -derivedDataPath build build
open build/Build/Products/Debug/Diario.app
```

Or run `xcodegen generate`, open `Diario.xcodeproj` in Xcode and press Run.

Run the tests with:

```sh
xcodebuild -project Diario.xcodeproj -scheme Diario -destination 'platform=macOS' -derivedDataPath build test
```

## Language

The app is available in Spanish and English, and both are included in every build. It follows the language of your Mac:

- If Spanish comes before English in your preferred languages, the app is in Spanish; if English comes first, it is in English.
- With any other language, it falls back to Spanish.

To use a language different from the rest of your Mac, either:

- open **System Settings → General → Language & Region → Applications**, add Diario and pick the language, or
- set it from the terminal, then relaunch the app:

  ```sh
  defaults write app.diario.Diario AppleLanguages -array en   # or es
  defaults delete app.diario.Diario AppleLanguages            # back to the system language
  ```

All the text lives in `Diario/Localizable.xcstrings`. To add a language, open that file in Xcode and add a localization.

## Your data

Entries are stored in `~/Library/Application Support/Diario/Entries`. Each entry has its own folder with an `entry.json` file and its images.

- **Not encrypted on disk.** Touch ID protects the app window, not the files. Anyone with access to your macOS user account can read them in Finder.
- **Deleting an entry** moves its folder to the Trash.
- **Images you remove from an entry** are deleted from its folder the next time the app starts.
- **Network use.** The app only goes online for Apple Maps: place suggestions, looking up coordinates and drawing the map.
- **Location.** macOS asks for permission the first time you create an entry. If you decline, entries are simply created without a place.

## Project layout

| Path | Contents |
| --- | --- |
| `Diario/Models` | Entry, blocks, cover geometry and map pins |
| `Diario/Store` | Storage on disk, session and lock, Apple Journal import, backup, current location |
| `Diario/Views` | Home page, entry editor, blocks, cover editor, map and place picker |
| `DiarioTests` | Unit tests for storage, import, backup, layout maths and rich text |
| `Tools/make_icon.swift` | Draws the app icon |
| `Diario/Localizable.xcstrings` | Spanish and English text |
| `project.yml` | XcodeGen project definition |

To regenerate the app icon after changing the script:

```sh
swift Tools/make_icon.swift Diario/Assets.xcassets/AppIcon.appiconset
```

## Known limitations

- No iCloud sync and no iPhone or iPad version.
- No undo for deleting or moving blocks.
- The build is signed ad hoc and is not sandboxed, so it is meant for running on your own Mac, not for distribution.
