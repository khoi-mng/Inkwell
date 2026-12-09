import SwiftUI
import UniformTypeIdentifiers

struct LibraryView: View {
    @Bindable var model: LibraryModel

    @State private var isCreating = false
    @State private var newTitle = ""
    @State private var renaming: NotebookManifest?
    @State private var renameTitle = ""
    @State private var sync = SyncModel()
    @State private var isChoosingFolder = false
    @State private var isEditorOpen = false
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Inkwell")
                .toolbar {
                    ToolbarItemGroup(placement: .primaryAction) {
                        syncMenu
                        newNotebookButton
                    }
                }
                .navigationDestination(for: NotebookManifest.self) { notebook in
                    NotebookView(notebook: notebook) {
                        Task { await reloadAndSync() }
                    }
                    .onAppear { isEditorOpen = true }
                    .onDisappear { isEditorOpen = false }
                }
                .sheet(isPresented: $isCreating) {
                    NotebookTitleSheet(
                        title: $newTitle,
                        confirmLabel: "Create",
                        onConfirm: {
                            let title = newTitle
                            isCreating = false
                            Task { await model.create(title: title) }
                        },
                        onCancel: { isCreating = false }
                    )
                }
                .sheet(item: $renaming) { notebook in
                    NotebookTitleSheet(
                        title: $renameTitle,
                        confirmLabel: "Rename",
                        onConfirm: {
                            let title = renameTitle
                            renaming = nil
                            Task { await model.rename(notebook, to: title) }
                        },
                        onCancel: { renaming = nil }
                    )
                }
                .fileImporter(
                    isPresented: $isChoosingFolder,
                    allowedContentTypes: [.folder],
                    allowsMultipleSelection: false
                ) { result in
                    switch result {
                    case .success(let urls):
                        guard let url = urls.first else { return }
                        Task {
                            await sync.useFolder(url)
                            await model.reload()
                        }
                    case .failure(let error):
                        // Cancelling the picker is reported as an error too.
                        guard (error as NSError).code != NSUserCancelledError else { return }
                        sync.report(error.localizedDescription)
                    }
                }
                .safeAreaInset(edge: .bottom) {
                    if let message = sync.lastError ?? model.lastError {
                        Text(message)
                            .font(.footnote)
                            .foregroundStyle(.white)
                            .padding(8)
                            .frame(maxWidth: .infinity)
                            .background(.red.opacity(0.85))
                    }
                }
        }
        .onAppear {
            // Pick up page/notebook edits and anything another device synced.
            Task { await reloadAndSync() }
        }
        .onChange(of: scenePhase) { _, phase in
            // Never mirror files while a notebook is open in the editor.
            guard phase == .active, !isEditorOpen else { return }
            Task { await reloadAndSync() }
        }
    }

    /// Reloads the library and, when a sync folder is configured, mirrors it
    /// first. The folder is resolved from its security-scoped bookmark.
    @MainActor
    private func reloadAndSync() async {
        sync.refresh()

        if sync.isConfigured, !isEditorOpen {
            await sync.syncNow()
        }

        await model.reload()
    }

    private var newNotebookButton: some View {
        Button {
            newTitle = ""
            isCreating = true
        } label: {
            Label("New Notebook", systemImage: "plus")
        }
        .keyboardShortcut("n", modifiers: .command)
        .help("Create a notebook")
    }

    private var syncMenu: some View {
        Menu {
            if sync.isConfigured {
                Button {
                    Task {
                        await sync.syncNow()
                        await model.reload()
                    }
                } label: {
                    Label("Sync Now", systemImage: "arrow.triangle.2.circlepath")
                }
                .disabled(sync.isSyncing)

                Button {
                    isChoosingFolder = true
                } label: {
                    Label("Change Folder…", systemImage: "folder")
                }

                Divider()

                Button(role: .destructive) {
                    sync.stopSyncing()
                } label: {
                    Label("Stop Syncing", systemImage: "xmark.circle")
                }
            } else {
                Button {
                    isChoosingFolder = true
                } label: {
                    Label("Choose Sync Folder…", systemImage: "folder.badge.plus")
                }
            }
        } label: {
            Image(systemName: sync.isSyncing ? "arrow.triangle.2.circlepath" : "cloud")
        }
        .help(sync.folderName.map { "Sync folder: \($0)" } ?? "Set up folder sync")
        .accessibilityLabel("Sync")
    }

    @ViewBuilder
    private var content: some View {
        if model.notebooks.isEmpty {
            ContentUnavailableView {
                Label("No notebooks yet", systemImage: "book.closed")
            } description: {
                Text("Create a notebook to start writing.")
            } actions: {
                Button("New Notebook") {
                    newTitle = ""
                    isCreating = true
                }
                .buttonStyle(.borderedProminent)
            }
        } else {
            List {
                ForEach(model.notebooks) { notebook in
                    NavigationLink(value: notebook) {
                        NotebookRow(notebook: notebook)
                    }
                    .contextMenu {
                        Button("Rename") {
                            renameTitle = notebook.title
                            renaming = notebook
                        }
                        Button("Delete", role: .destructive) {
                            Task { await model.delete(notebook) }
                        }
                    }
                }
            }
        }
    }
}

private struct NotebookRow: View {
    let notebook: NotebookManifest

    var body: some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color.accentColor.opacity(0.14))
                .frame(width: 34, height: 44)
                .overlay {
                    Image(systemName: "book.closed")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(Color.accentColor)
                }

            VStack(alignment: .leading, spacing: 4) {
                Text(notebook.title)
                    .font(.headline)
                    .lineLimit(1)

                HStack(spacing: 6) {
                    Text("\(notebook.pages.count) page\(notebook.pages.count == 1 ? "" : "s")")
                    Text("·")
                    Text(notebook.modifiedAt, style: .relative)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }
}
