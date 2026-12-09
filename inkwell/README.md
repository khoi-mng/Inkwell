# Inkwell

A GoodNotes-class handwriting notebook for **iPad, iPhone and Mac**, built from scratch.
Personal project — own branding, own UI, own file format.

Phase 5 complete: handwriting, pages, PDF import/annotation, PDF export and print,
audio recording that replays your strokes, a zoomable reading mode, a compact
iPhone layout, and two-way sync through a folder you pick in iCloud Drive.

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
- Sync uses a **shared folder in iCloud Drive** picked through the system document
  picker (security-scoped bookmark), which works without the paid program.

## Storage layout

Notebooks are folders ending in `.nb`:

```
Notebooks/
└── <uuid>.nb/
    ├── manifest.json
    ├── pages/
    │   └── <uuid>.drawing     # PencilKit PKDrawing data
    ├── pdf/
    │   └── <uuid>.pdf         # imported PDF, shared by its pages
    └── audio/
        ├── <uuid>.m4a         # AAC recording (one per clip)
        └── <uuid>.timeline.json  # when each stroke appeared during that clip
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

## Audio workflow

- Tap the red **record** button above the tool palette to record the page.
  The microphone permission prompt appears the first time.
- Write while recording. Each new stroke is timestamped against the audio clock.
- Tap **Stop**. The clip and its timeline are saved inside the notebook package.
- Every recording is kept as its own chip, so you can record the same page
  several times without losing an earlier clip.
- Tap a chip to play it: the page audio plays and the strokes recorded during
  that clip appear in the order they were written. Pre-existing ink stays
  visible; scrub the slider to jump around.
- Long-press a chip (right-click on Mac) to delete just that clip, or use the
  **⋯** menu to delete all recordings on the page.
- Reading mode shows the same chips at the bottom of the page so recordings stay
  visible and playable while reading. Ink replay only happens in the editor.
- Pages recorded with the older single-clip format are migrated automatically:
  the old recording becomes the first chip.
- Recordings are per page. Turning the page, adding/deleting a page, importing a
  PDF, or leaving the editor stops recording and saves it.

Limitations: erasing or undoing a stroke during a recording can make that
stroke reveal at the edit time rather than when it was first drawn. Playback
replays ink, not the eraser action. Clips shorter than half a second are
discarded so an accidental tap on record cannot add an empty clip.

Mac Catalyst note: local debug builds only need the microphone usage string.
If you sandbox or notarize the Mac app, add the
`com.apple.security.device.audio-input` entitlement or macOS will block the
microphone.

## Reading and iPhone

- The **book / pencil** button in the toolbar switches between reading and
  editing. Reading mode renders the page to one image, so ink and imported PDFs
  stay aligned while you pinch to zoom (up to 125% of the page's real size),
  drag to pan, or double-tap to zoom in and out.
- On iPhone the app opens notebooks in reading mode. Tap **Edit** under the page
  or the pencil button to write with a finger. The phone is for quick capture
  and reading; long writing is still better on iPad.
- In a narrow window the toolbar keeps **Add Page** and **Pages** visible and
  moves Import, Export, background and delete into the **More** menu.
- Reader mode is also available on iPad and Mac, and zoom resets when you turn
  the page.

## Mac shortcuts

| Action | Shortcut |
|---|---|
| New notebook | ⌘N |
| Add page | ⇧⌘N |
| Pages | ⇧⌘P |
| Previous / next page | ⌘← / ⌘→ |
| Record / stop recording | ⌘R |
| Undo / redo | ⌘Z / ⇧⌘Z |

## Sync with iCloud Drive

No iCloud entitlement is requested. Instead the app mirrors notebooks into a
folder you pick yourself, which works with a free Apple ID:

- In the library, open the **cloud** menu → **Choose Sync Folder…** and pick a
  folder in iCloud Drive (an `Inkwell` folder keeps it tidy).
- The picker returns a security-scoped URL; its bookmark is stored in
  `UserDefaults`, so later launches reopen the folder without asking again.
- Sync runs on launch, when the app returns to the foreground, when you close a
  notebook, and from **Sync Now** in the cloud menu.
- Only `<uuid>.nb` packages are copied; anything else in the folder is ignored.

Conflict rules:

- A notebook that exists on only one side is copied across.
- A page that exists on both sides keeps the drawing with the newer file
  modification date. Ink is never merged stroke by stroke.
- Recordings and PDFs are append-only, so both sides end up with the union of
  clips and assets.
- Page order and the notebook title come from the newer manifest.

Limitations: deletions do not propagate in v1, so a page or notebook deleted on
one device comes back from the other. Sync only runs while the library is on
screen; do not edit the same notebook on two devices at the same time.

## Phases

| Phase | Scope | Status |
|---|---|---|
| 0 | Xcode project, library, notebook packages | done |
| 1 | PencilKit canvas, tools, pages, backgrounds | done |
| 2 | PDF import/annotation, export/print | done |
| 3 | Audio recording + stroke timeline replay | done |
| 4 | iPhone capture/reader, Mac polish, app icon | done |
| 5 | iCloud Drive folder sync, conflict handling, device install | implemented |

## Not in v1

OCR/search, lasso, shape recognition, study sets, collaboration, Windows app,
importing `.goodnotes` files.
