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
├── audio/<uuid>.m4a              (Phase 3)
└── timeline.json                 (Phase 3)
```

`NotebookStore` is an actor so the root URL can switch from local Documents to a
security-scoped iCloud Drive folder later.

## Phases

0. Project + library + package storage (done)
1. PencilKit canvas, tool palette, pages, backgrounds (done)
2. PDF import/annotation, PDF export/print (done)
3. Audio recording + stroke timeline replay
4. iPhone capture/reader, Mac polish, icon
5. iCloud Drive folder sync + conflict handling, device install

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

## Sync design (Phase 5)

- User picks a folder in iCloud Drive once (document picker).
- Persist a security-scoped bookmark; resolve on launch.
- Coordinate reads/writes with `NSFileCoordinator`.
- Conflict policy: per-page last-writer-wins using `NSFileVersion`; never merge drawings.
- Reconcile on foreground; no background daemon.

## Open questions

- Notebook templates beyond blank/lined/grid?
- Audio: per notebook or per page?
- Page size: fixed A4/Letter, or infinite canvas?
- Max PDF size for import?
