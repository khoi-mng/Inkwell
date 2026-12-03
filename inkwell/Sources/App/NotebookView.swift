import SwiftUI

struct NotebookView: View {
    let notebook: NotebookManifest

    var body: some View {
        List(notebook.pages) { page in
            HStack {
                Image(systemName: "doc")
                Text(page.background.displayName)
                Spacer()
            }
        }
        .overlay {
            Text("The ink canvas lands in Phase 1.")
                .foregroundStyle(.secondary)
        }
        .navigationTitle(notebook.title)
    }
}
