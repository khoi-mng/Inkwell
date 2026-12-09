# Inkwell — decisions and roadmap

## Product

Personal GoodNotes-inspired app. Similar workflows, original UI and branding.
Not a clone: no GoodNotes assets, icons, name, or trade dress.

## Decisions

| Decision | Choice | Why |
|---|---|---|
| Platforms | iPad, iPhone, Mac (Mac Catalyst) | `PKCanvasView` exists on iOS and Catalyst, not native macOS; Catalyst reuses one canvas and one file format |
| Windows | Out of v1 | iCloud has no good Windows story; Mac covers desktop |
| Ink | PencilKit | Pressure, tilt, palm rejection, hover, Scribble for free |
| Page geometry | Fixed 1024×1448 page points, scaled to fit the window | Stroke coordinates must be identical on iPad, iPhone and Mac |
| Reader | Whole-page bitmap in a zooming scroll view | A PDF layer and a PencilKit canvas cannot zoom together without blur and gesture conflicts |
| Sync | Shared folder in iCloud Drive via document picker | Works with AltStore/free signing; no CloudKit entitlement |
| Signing | AltStore, free Apple ID | No $99/yr; 7-day refresh, no iCloud entitlement |
| Notebook format | Folder package with `manifest.json` + per-page files | Page-level conflicts instead of whole-notebook corruption |
| Pencil | Apple Pencil Pro | Pencil 2 is incompatible with iPad Air M2/M3; USB-C Pencil has no pressure |
| Language | English | |

## Storage

```
<Notebook>.nb/
├── manifest.json
├── pages/<uuid>.drawing
├── pdf/<uuid>.pdf                (Phase 2)
└── audio/
    ├── <uuid>.m4a                (Phase 3)
    └── <uuid>.timeline.json      (Phase 3)
```

`NotebookStore` is an actor so the root URL can switch from local Documents to a
security-scoped iCloud Drive folder later.

## Phases

0. Project + library + package storage (done)
1. PencilKit canvas, tool palette, pages, backgrounds (done)
2. PDF import/annotation, PDF export/print (done)
3. Audio recording + stroke timeline replay (done)
4. iPhone capture/reader, Mac polish, icon (done)
5. iCloud Drive folder sync + conflict handling, device install (code done; needs a two-device test)

## Canvas notes (Phase 1)

- `PKCanvasView` lives inside a `UIViewRepresentable` at canonical page size.
- The page is scaled with `.scaleEffect` to fit; no resize, so ink coordinates
  survive iPad ↔ iPhone ↔ Mac.
- Autosave: 600 ms debounce per page, flushed when leaving the editor and when
  switching pages. File writes are atomic.
- Eraser is `PKEraserTool(.bitmap, width:)`; highlighter is `PKInkingTool(.marker)`.
- Finger drawing is on by default so the app is testable before an Apple Pencil
  arrives. Turn it off in the page options menu for palm rejection.

## PDF notes (Phase 2)

- Import copies the PDF into the notebook package as `pdf/<uuid>.pdf`; each PDF
  page becomes a normal `PageRef` that points at the shared asset by index.
- The imported page is aspect-fit under the ink canvas with a 24 pt margin.
  Ink coordinates still use the fixed 1024×1448 canvas.
- Export renders the whole notebook or just the current page at real A4 size
  (595×842 pt) with `UIGraphicsPDFRenderer`: paper, PDF page (vector), then ink.
- Print uses `UIPrintInteractionController` with the exported PDF, so the print
  dialog sees a correctly sized document.
- PDF pages keep the import's own layout; the blank/lined/grid background menu
  is hidden for them.

## Audio notes (Phase 3, schema 4)

- Recordings are **per page**, and a page can hold several: every clip gets its
  own `audio/<clip-id>.m4a` and `audio/<clip-id>.timeline.json`, listed in
  `PageRef.audioClips`. Schema 3 stored one `audioPath`/`audioDuration` per page
  and replaced it on re-record; those manifests are migrated on decode into a
  single clip whose id is the page id, so the existing files stay reachable.
- Recording writes AAC mono at 44.1 kHz / 64 kbps into the temporary directory;
  on stop it is copied into the notebook package atomically. A failed start
  never destroys an existing recording, and a new clip is appended instead of
  replacing older ones.
- PencilKit strokes have no timestamps, so every drawing change is diffed by a
  stable FNV-1a fingerprint over the stroke geometry. New strokes are tagged
  with the audio clock's current time. Fingerprints survive relaunch; Swift's
  `Hasher` would not.
- Playback uses a separate read-only `PKCanvasView` overlay, so the live canvas
  and its undo stack are never modified. Strokes without a timestamp in that
  clip (drawn before the clip or during another clip) stay visible.
- Recording stops on page switch, page add/delete, PDF import, app backgrounding
  and leaving the editor.
- Reading mode shows the page's clips and plays audio, but does not run the ink
  replay overlay; replay needs the editor canvas.
- Limitation: erasing or undoing during a recording can move a stroke's reveal
  time to the edit time; playback reveals ink but does not replay erasures.

## Reader notes (Phase 4)

- Reading mode is a bitmap of the whole page (paper or PDF, then ink) shown in a
  `UIScrollView` with pinch zoom, pan and double-tap. Rendering the page as one
  image avoids trying to zoom a PDF layer and a PencilKit canvas in lockstep and
  keeps reading gestures away from the drawing canvas.
- The image renders at 2.5 px per page point and zoom stops at 1.25× the page's
  real size (about 3.5× fit on iPhone), which keeps text sharp without holding a
  50 MB bitmap.
- iPhone defaults to reading mode; the pencil button switches to the existing
  fit-to-page editor canvas for quick capture. Zoomed writing on iPhone is not
  in v1.
- Compact width collapses Import/Export/background/delete into a **More** menu
  and keeps Add Page and Pages as direct buttons.
- Reader zoom resets per page. Recordings stay playable in reader mode through
  the chip bar; entering reader mode stops playback started in the editor.

## Sync notes (Phase 5)

- The user picks a folder in iCloud Drive through a folder document picker. The
  returned URL is security-scoped; a `.minimalBookmark` is stored in
  `UserDefaults` while the scope is open, and every later use resolves it and
  calls `startAccessingSecurityScopedResource()`. No iCloud/CloudKit
  entitlement is needed, so free signing works.
- Sync is a two-way mirror of `<uuid>.nb` packages between the local root and
  the picked folder (`NotebookMirror`). Other files in the folder are ignored.
- Notebooks present on one side only are copied whole.
- Pages present on both sides are merged per page: the `pages/<id>.drawing`
  with the newer modification date wins, and the whole page (background, PDF
  index) follows it. Ink is never merged stroke by stroke.
- Recordings and PDFs are append-only: the merge keeps the union of clips and
  copies any missing `.m4a`, `.timeline.json` or PDF file. Files are written
  through a temporary sibling and replaced, so a half-written copy never
  overwrites a good one.
- Page order and title come from the manifest with the newer `modifiedAt`; the
  merged manifest is written to both sides so the next run is a no-op.
- Sync runs only while the library is on screen (on appear, on foreground, after
  closing a notebook, and from **Sync Now**). Nothing runs in the background
  and no notebook is edited while its files are copied.
- `NSFileCoordinator` is not used yet; FileProvider already serializes downloads
  for the folder, and the app never writes while editing.
- Known v1 gaps: deletions do not propagate (a page or notebook deleted on one
  device returns from the other), and two devices editing the same notebook at
  the same time can still lose the loser's last page edit.

## Open questions

- Notebook templates beyond blank/lined/grid?
- Audio: one recording that spans several pages instead of per-page clips?
- Page size: fixed A4/Letter, or infinite canvas?
- Max PDF size for import?
