<div align="center">

<img src="Support/AppIcon.svg" width="160" alt="Folder Sweep icon">

# Folder Sweep

A Mac app that sorts the loose files in Downloads and Documents into folders.

[![Build](https://github.com/StefanRiese/foldersweep/actions/workflows/build.yml/badge.svg?branch=main)](https://github.com/StefanRiese/foldersweep/actions/workflows/build.yml)
[![Release](https://img.shields.io/github/v/release/StefanRiese/foldersweep)](https://github.com/StefanRiese/foldersweep/releases/latest)
[![Last commit](https://img.shields.io/github/last-commit/StefanRiese/foldersweep)](https://github.com/StefanRiese/foldersweep/commits/main)
[![Open issues](https://img.shields.io/github/issues/StefanRiese/foldersweep)](https://github.com/StefanRiese/foldersweep/issues)
[![License](https://img.shields.io/github/license/StefanRiese/foldersweep)](LICENSE)
![macOS 15 or newer](https://img.shields.io/badge/macOS-15%2B-blue?logo=apple)
![Swift 6](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)

</div>

**Status: prototype.** Tested with made-up files, not yet used on a real Mac's folders.
Try the demo first.

## Install

1. Download `FolderSweep.zip` from the [latest release](https://github.com/StefanRiese/foldersweep/releases/latest),
   open it, and move Folder Sweep to the Applications folder.
2. Open it. macOS blocks it the first time, because it is not signed with a paid Apple account.
3. Go to System Settings › Privacy & Security, scroll down and click *Open Anyway*.

macOS asks for access to Downloads and Documents. After an update it may ask again.

To build it yourself, on a Mac with Xcode:

    git clone https://github.com/StefanRiese/foldersweep.git
    cd foldersweep
    scripts/build-app.sh
    open "build/Folder Sweep.app"

To try it with made-up files in a temporary folder: `open "build/Folder Sweep.app" --args --demo`

## Use it

1. Choose Downloads or Documents. The list shows every loose file and the folder it will go to.
2. Untick what should stay, or pick another folder. Space shows a preview of the selected file.
3. Click *Sort*. The arrow in the toolbar undoes this or an earlier sort.

The app is in English and German and follows the language of the Mac.

## Where files go

Files stay inside the folder they are in. Only folders that are needed are created.

| Folder | Files |
|---|---|
| PDFs | pdf, divided by topic |
| Texte | docx, odt, rtf, txt, md, pages … |
| Tabellen | xlsx, ods, csv, numbers … |
| Präsentationen | pptx, odp, key … |
| Bücher | epub, mobi, azw3 |
| Bilder | jpg, png, heic, svg, raw … |
| Videos | mp4, mov, mkv … |
| Audio | mp3, m4a, wav, flac … |
| Archive | zip, 7z, rar, tar.gz … |
| Programme | dmg, pkg, app, iso … |
| 3D-Modelle | stl, 3mf, step, dxf … |
| Schriften | ttf, otf, woff … |
| Code | py, js, swift, html, json … |
| Sonstiges | everything else |

### PDFs by topic

Folder Sweep reads the first pages of each PDF, with text recognition for scans, and looks for typical
German and English terms. The topics are Rechnungen, Verträge, Steuern, Bank, Versicherungen,
Gehalt und Arbeit, Gesundheit, Behörden, Reisen und Tickets, Anleitungen, Wissenschaft and Noten,
each a folder in `PDFs`.

If the terms give no clear answer, Apple's language model on the Mac is asked. That needs macOS 26 with
Apple Intelligence switched on. What is still unclear goes to `PDFs`. PDFs that are only in iCloud are not
downloaded for this. Each PDF is read once, the result is remembered.

### Options

Under *Options*:

- **Folders:** by kind, or divided further by year (`Bilder/2026`) or month (`Bilder/2026-12`).
  Downloads count from the day they arrived, documents from their last change.
- **Sort PDFs by topic:** can be switched off.
- **Rules:** a name that contains "Rechnung" goes to `Finanzen/Rechnungen`, for example. Rules come before the kind.
- **Leave files newer than** a day, a week or 30 days.

## What protects your files

- Nothing moves before you click *Sort*.
- No file is ever deleted or overwritten. If a name is taken, the file gets a number.
- Every sort is written down before it starts, so it can be undone even after a crash.
  The last 50 are kept in `~/Library/Application Support/Folder Sweep`.
- Existing folders and what is in them, links, unfinished downloads and app libraries,
  such as a Photos library, stay where they are.
- Nothing leaves the Mac.

What comes next is in the [plan](PLAN.md).

## Requirements

Mac with Apple silicon and macOS 15 or newer. Built with Swift, SwiftUI, PDFKit and Vision.

## Development

- `Sources/FolderCore`: scanning, planning, moving and undoing. `swift test` runs on Linux too.
- `Sources/FolderSweep`: the app.
- `Support/de.lproj`: the German texts. The build fails if one is missing.

### Publish a release

1. Raise both versions in `Support/Info.plist` and add a section for it to `CHANGELOG.md`.
2. Push a tag: `git tag v0.1.0 && git push origin v0.1.0`

GitHub tests and builds the app and attaches it to the release.

## License

[MIT](LICENSE)
