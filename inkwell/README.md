# Inkwell

A GoodNotes-class handwriting notebook for **iPad, iPhone and Mac**, built from scratch.
Personal project — own branding, own UI, own file format.

Phase 2 complete: handwriting, pages, PDF import/annotation, PDF export and print.
Audio and sync land in later phases.

## Requirements

- macOS 14+ with Xcode 15+ (Xcode 16/26 recommended)
- [XcodeGen](https://github.com/yonaskolb/XcodeGen): `brew install xcodegen`
- An iPad Air (M2/M3) or any iPad running iPadOS 17+ for device testing
- **Apple Pencil Pro** for pressure-sensitive ink. Apple Pencil 2 does **not** work with
  iPad Air M2/M3, and the USB-C Pencil has no pressure sensitivity.

## Generate and build

```bash
cd inkwell
xcodegen generate
open Inkwell.xcodeproj
```

1. Select the `Inkwell` scheme.
2. Choose your team under **Signing & Capabilities** (personal Apple ID works).
3. Pick an iPad/iPhone simulator or **My Mac**, then Run.

The Mac target is **Mac Catalyst**, not native macOS: PencilKit's `PKCanvasView`
does not exist on native macOS, so Catalyst is what lets the Mac app reuse the
iPad canvas and the exact same `.drawing` files. Re-run `xcodegen generate`
after pulling new source files or changing `project.yml`.

Bundle ID is `com.inkwell.app` — change it and the display name to whatever you like.

## Install on device with AltStore

AltStore signs with your free Apple ID, so:

- **No iCloud/CloudKit entitlement** — this scaffold deliberately does not request one.
- Apps expire after 7 days and need AltServer to refresh.
- Sync will use a **shared folder in iCloud Drive** picked through the system document
  picker (security-scoped bookmark), which works without the paid program.

## Storage layout

Notebooks are folders ending in `.nb`:

```
Notebooks/
└── <uuid>.nb/
    ├── manifest.json
    ├── pages/
    │   └── <uuid>.drawing     # PencilKit PKDrawing data
    └── pdf/
        └── <uuid>.pdf         # imported PDF, shared by its pages
```

- iOS / iPadOS: `Documents/Notebooks`
- Mac Catalyst: `~/Library/Containers/com.inkwell.app/Data/Library/Application Support/Notebooks`

The store is behind an actor (`NotebookStore`) so the location can move to an
iCloud Drive folder without changing the UI.

## PDF workflow

- **Import:** open a notebook, tap **Import PDF**, pick a file. Every PDF page
  is inserted after the current page and becomes an annotatable Inkwell page.
- **Annotate:** write over the PDF with the same pen, highlighter and eraser.
- **Export:** the **Export** menu shares or prints the whole notebook, or only
  the page you are looking at. Output is A4 at 72 dpi with vector PDF content
  and rasterized ink.

## Phases

| Phase | Scope | Status |
|---|---|---|
| 0 | Xcode project, library, notebook packages | done |
| 1 | PencilKit canvas, tools, pages, backgrounds | done |
| 2 | PDF import/annotation, export/print | done |
| 3 | Audio recording + stroke timeline replay | next |
| 4 | iPhone capture/reader, Mac polish, app icon | |
| 5 | iCloud Drive folder sync, conflict tests, device install | |

## Not in v1

OCR/search, lasso, shape recognition, study sets, collaboration, Windows app,
importing `.goodnotes` files.
