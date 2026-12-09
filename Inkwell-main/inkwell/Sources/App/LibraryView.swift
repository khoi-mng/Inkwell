import SwiftUI

struct LibraryView: View {
    @Bindable var model: LibraryModel

    @State private var isCreating = false
    @State private var newTitle = ""
    @State private var renaming: NotebookManifest?
    @State private var renameTitle = ""

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Inkwell")
                .toolbar {
                    ToolbarItem(placement: .primaryAction) {
                        Button {
                            newTitle = ""
                            isCreating = true
                        } label: {
                            Label("New Notebook", systemImage: "plus")
                        }
                    }
                }
                .navigationDestination(for: NotebookManifest.self) { notebook in
                    NotebookView(notebook: notebook) {
                        Task { await model.reload() }
                    }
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
                .safeAreaInset(edge: .bottom) {
                    if let message = model.lastError {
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
            // Pick up page/notebook edits made inside the editor.
            Task { await model.reload() }
        }
    }

    @ViewBuilder
    private var content: some View {
        if model.notebooks.isEmpty {
            ContentUnavailableView {
                Label("No notebooks yet", systemImage: "book.closed")
            } description: {
                Text("Create a notebook to start writing.")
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
        VStack(alignment: .leading, spacing: 4) {
            Text(notebook.title)
                .font(.headline)
            Text("\(notebook.pages.count) page\(notebook.pages.count == 1 ? "" : "s")")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }
}
