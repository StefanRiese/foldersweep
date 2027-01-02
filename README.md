<div align="center">

<img src="Support/AppIcon.svg" width="160" alt="Sort Buddy icon">

# Sort Buddy

A Mac app that tidies up Downloads, Documents and the Desktop. It reads your files, keeps related ones together
and recommends folders.

[![Build](https://github.com/StefanRiese/sortbuddy/actions/workflows/build.yml/badge.svg?branch=main)](https://github.com/StefanRiese/sortbuddy/actions/workflows/build.yml)
[![Release](https://img.shields.io/github/v/release/StefanRiese/sortbuddy)](https://github.com/StefanRiese/sortbuddy/releases/latest)
[![Last commit](https://img.shields.io/github/last-commit/StefanRiese/sortbuddy)](https://github.com/StefanRiese/sortbuddy/commits/main)
[![Open issues](https://img.shields.io/github/issues/StefanRiese/sortbuddy)](https://github.com/StefanRiese/sortbuddy/issues)
[![License](https://img.shields.io/github/license/StefanRiese/sortbuddy)](LICENSE)
![macOS 15 or newer](https://img.shields.io/badge/macOS-15%2B-blue?logo=apple)
![Swift 6](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)

</div>

<p align="center"><img src="Support/screenshot.png" width="900" alt="Sort Buddy with demo files, a recommended folder and a duplicate at the top"></p>

**Status: prototype.** Tested with made-up files, not yet used on a real Mac's folders.
Try the demo first.

## Install

1. Download `SortBuddy.zip` from the [latest release](https://github.com/StefanRiese/sortbuddy/releases/latest),
   open it, and move Sort Buddy to the Applications folder.
2. Open it. macOS blocks it the first time, because it is not signed with a paid Apple account.
3. Go to System Settings › Privacy & Security, scroll down and click *Open Anyway*.

macOS asks for access to Downloads, Documents and the Desktop.

The app looks for a new version and installs it when you click *Install and Restart*. Under *Options* you choose if it
looks at every launch, once a day or never. You can also use *Check for Updates…* in the app menu. Versions before 0.3.0 cannot do this,
so replace those by hand once.

To build it yourself, on a Mac with Xcode:

    git clone https://github.com/StefanRiese/sortbuddy.git
    cd sortbuddy
    scripts/build-app.sh
    open "build/Sort Buddy.app"

To try it with made-up files in a temporary folder: `open "build/Sort Buddy.app" --args --demo`

## Use it

1. Choose Downloads, Documents, Desktop or a folder of your own (*Add Folder…*, or drag it into the sidebar). Sort Buddy reads the files and shows where each one will go.
2. Accept a recommended folder if it suits you.
3. Untick what should stay, or pick another folder. *Deselect All* unticks the whole list, to choose only a few files. Space shows a preview of the selected file.
4. Click the trash button of a file you no longer need. It goes to the Trash, a folder only after you confirm.
5. Click *Sort*. The arrow in the toolbar undoes this or an earlier sort.

The app is in English and German and follows the language of the Mac.

## Where files go

Files stay inside the folder they are in. Only folders that are needed are created.

The first match decides: duplicates, your own rules, then the topic, then the kind of file.

### Topics

What belongs together ends up in one folder, no matter if it is a PDF, a scan, a photo of a letter or a
Word file. The folders are Rechnungen, Verträge, Steuern, Bank, Krankenkasse, Versicherungen, Rente, Wohnen,
Auto, Schule und Kita, Gehalt und Arbeit, Gesundheit, Behörden, Reisen und Tickets, Anleitungen,
Wissenschaft and Noten.

Sort Buddy reads PDFs, pictures and text documents, with text recognition where needed, and looks for typical
German and English terms. Headings count more than the rest. Of a PDF it also uses the title, subject and keywords in
its details, the program that made it, and the attached data of electronic invoices (ZUGFeRD, Factur-X, XRechnung).
Of presentations and spreadsheets it reads xlsx, pptx, csv and tsv. Of others, such as Numbers and Keynote, only the
name counts. If the terms give no clear answer,
Apple's language model on the Mac is asked, but not for screenshots. That needs macOS 26 with Apple Intelligence
switched on.
Files that are only in iCloud are not downloaded for this.

The list shows next to each file what decided, such as *Heading: Rechnung* or *Rule: Telekom*.

### Subfolders

Sort Buddy looks into subfolders, but only ever moves them as a whole. A folder goes where its name or most of the
documents in it belong, or else where most of its files belong: `robot-arm` with STL files to `3D-Modelle/robot-arm`.

- Extracted archives, which have a zip of the same name next to them, are ticked. The zip is marked as already
  extracted, so you can decide if you still need it.
- Other folders are ticked in Downloads. In Documents and on the Desktop you probably made them on purpose, so they
  are listed without a tick.
- Folders with mixed content, software projects and the folders that Sort Buddy sorts into stay where they are.

### Duplicates

Files with exactly the same content go to `Duplikate`, also if the first one was sorted earlier. Of `a.pdf` and
`a (1).pdf` the first counts as the original, otherwise the oldest one. The list shows duplicates first, highlighted and with the file they equal. You can move
one or all of them to the Trash right there, or sort them into `Duplikate` and decide later.

### Recommended folders

While it reads, the app looks for names that at least three files share: companies, web and mail addresses,
words in file names. It recommends a folder for them. *Create Folder* adds a rule, the cross hides the
recommendation for good.

It also learns from you: when you move two or more files with a shared name to another folder, it offers a rule for
all files with that name. If one of your rules sent them to the wrong folder, it offers to change that rule. It
remembers the last 200 files you moved like this.

### Kinds

Files without a topic, such as most photos, are sorted by kind:

| Folder | Files |
|---|---|
| PDFs | pdf |
| Texte | docx, odt, rtf, txt, md, pages … |
| Tabellen | xlsx, ods, csv, numbers … |
| Präsentationen | pptx, odp, key … |
| Bücher | epub, mobi, azw3 |
| Bilder | jpg, png, heic, svg, raw … |
| Screenshots | pictures of the screen, known by their name or by a mark from macOS and iOS |
| Videos | mp4, mov, mkv … |
| Audio | mp3, m4a, wav, flac … |
| Archive | zip, 7z, rar, tar.gz … |
| Programme | dmg, pkg, app, iso … |
| 3D-Modelle | stl, 3mf, step, dxf … |
| Schriften | ttf, otf, woff … |
| Code | py, js, swift, html, json … |
| Sonstiges | everything else |

### Options

Under *Options*:

- **Folders:** by kind, or divided further by year (`Bilder/2026`) or month (`Bilder/2026-12`).
  Documents count from the date in their text, such as the "Rechnungsdatum". Without one, and for other files,
  downloads count from the day they arrived, the rest from their last change.
- **Collect duplicates in one folder:** can be switched off.
- **Sort by topic:** can be switched off.
- **Rules:** files with "Telekom" in the name or content go to `Verträge/Telekom`, for example.
- **Color folders in Finder:** the folders that files are sorted into get a color. Money is green, health red,
  contracts, insurance and authorities orange, other topics yellow, your own rules purple, kinds blue, and
  Archive, Programme and Sonstiges gray. Folders with a color or tag of your own keep it.
- **Leave files newer than** a day, a week or 30 days.

## What protects your files

- Nothing moves before you click *Sort*.
- No file is ever overwritten, and nothing is deleted for good. Files only go to the Trash when you click that, and you
  get them back from there in Finder. Before a duplicate goes, the app checks again that the original is still there and
  the same. If a name is taken, the file gets a number.
- Every sort is written down before it starts, so it can be undone even after a crash.
  The last 50 are kept in `~/Library/Application Support/Sort Buddy`.
- Folders are never taken apart or merged. Software projects, links, unfinished downloads and app libraries,
  such as a Photos library, stay where they are.
- No folder that belongs to macOS, an app or a software project can be added, nor your whole home folder.
- Nothing about your files leaves the Mac. The app only asks GitHub for new versions. To read each file only once, the app keeps the beginning of its text in
  `~/Library/Application Support/Sort Buddy/documents.json`, which only your account can read. Next to it,
  `corrections.json` keeps the names and folders of files you moved to another folder.

What comes next is in the [plan](PLAN.md).

## Requirements

Mac with Apple silicon and macOS 15 or newer. Built with Swift, SwiftUI, PDFKit and Vision.

## Development

- `Sources/SortCore`: scanning, planning, moving and undoing. `swift test` runs on Linux too.
- `Sources/SortBuddy`: the app.
- `Support/de.lproj`: the German texts. The build fails if one is missing.

### Publish a release

1. Raise both versions in `Support/Info.plist` and add a section for it to `CHANGELOG.md`.
2. Push a tag: `git tag v0.1.0 && git push origin v0.1.0`

GitHub tests, builds and signs the app and attaches it to the release. The app only accepts updates signed with the
key of `Support/signing-cert.pem`. The key is in the repo secrets `SIGNING_P12` and `SIGNING_PASSWORD`.

## License

[MIT](LICENSE)
