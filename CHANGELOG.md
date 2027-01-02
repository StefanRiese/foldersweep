# Changelog

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project uses [Semantic Versioning](https://semver.org/).

## [Unreleased]

## [0.6.0] - 2027-01-02

### Added

- The list shows why a file goes to its folder, such as the heading or the rule that decided.
- Offers a rule when you move several files with a shared name to another folder, also over time. If one of your rules
  sent them to the wrong folder, it offers to change that rule.
- Reads Excel and PowerPoint files (xlsx, pptx).

### Changed

- Folders by year and month use the date in a document, such as the "Rechnungsdatum", if there is one.
- Reads several files at the same time.
- All files are read once more after the update.

## [0.5.0] - 2027-01-02

### Added

- Headings and bold text count more when a topic is chosen, also in scans and photos of letters.
- PDFs: the title, subject and keywords in their details, the program that made them, and the attached data of
  electronic invoices help to find the topic.
- Reads csv and tsv files.
- Screenshots go to a folder of their own instead of `Bilder`, also those from an iPhone that are named like photos.

### Changed

- PDFs with unreadable text are recognized like scans, and the second page is used if the first has little text.
- All files are read once more after the update.

### Fixed

- A "Gehaltsabrechnung" and other settlements no longer count as an invoice.

## [0.4.0] - 2027-01-01

### Added

- *Deselect All* and *Select All* for the files in the list.
- A button on every file and folder in the list moves it to the Trash.

## [0.3.1] - 2026-12-31

### Added

- Choose when to look for updates: at every launch, once a day or never.

## [0.3.0] - 2026-12-31

### Added

- Updates inside the app: looks for a new version once a day and installs it with one click.
- Own folders in the sidebar, also on external and network drives.

### Changed

- Releases are signed with a fixed certificate, so macOS keeps the access to the folders after an update.
  Coming from an older version, it asks once more.

## [0.2.0] - 2026-12-31

### Added

- Looks into subfolders and moves them as a whole, by topic or by kind. Knows folders that were extracted from
  an archive next to them.
- Colors the folders in Finder that files are sorted into.
- Desktop.
- Highlights duplicate files, to move them to the Trash or to the folder `Duplikate`.

## [0.1.0] - 2026-12-31

### Added

- Sorts the loose files in Downloads and Documents into folders by kind, on request also by year or month.
- Reads documents, scans and pictures and sorts them by topic, so that everything about the Krankenkasse, for
  example, is in one folder. All on the Mac.
- Recommends folders while it reads, for names that several files share.
- Preview of every move, with a choice of folder per file.
- Rules that send files to a folder by their name or content.
- Undo for the last 50 sorts.
- English and German.
