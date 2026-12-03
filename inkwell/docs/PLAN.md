# Inkwell — decisions and roadmap

## Product

Personal GoodNotes-inspired app. Similar workflows, original UI and branding.
Not a clone: no GoodNotes assets, icons, name, or trade dress.

## Decisions

| Decision | Choice | Why |
|---|---|---|
| Platforms | iPad, iPhone, macOS (one SwiftUI multiplatform target) | PencilKit gives the only acceptable Apple Pencil latency |
| Windows | Out of v1 | iCloud has no good Windows story; Mac covers desktop |
| Ink | PencilKit | Pressure, tilt, palm rejection, hover, Scribble for free |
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
├── pages/<uuid>.background.pdf   (Phase 2)
├── audio/<uuid>.m4a              (Phase 3)
└── timeline.json                 (Phase 3)
```

`NotebookStore` is an actor so the root URL can switch from local Documents to a
security-scoped iCloud Drive folder later.

## Phases

0. Project + library + package storage (done)
1. PencilKit canvas, tool palette, pages, backgrounds
2. PDF import/annotation, PDF export/print
3. Audio recording + stroke timeline replay
4. iPhone capture/reader, Mac polish, icon
5. iCloud Drive folder sync + conflict handling, device install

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
