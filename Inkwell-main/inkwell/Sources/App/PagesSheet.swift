import SwiftUI

struct PagesSheet: View {
    @Bindable var model: NotebookEditorModel
    @Environment(\.dismiss) private var dismiss
    @State private var editMode: EditMode = .inactive

    var body: some View {
        NavigationStack {
            List {
                ForEach(Array(model.manifest.pages.enumerated()), id: \.element.id) { index, page in
                    Button {
                        model.goToPage(index)
                        dismiss()
                    } label: {
                        HStack {
                            Text("Page \(index + 1)")

                            Spacer()

                            if page.hasAudio {
                                Image(systemName: "waveform")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }

                            Text(page.hasPDF ? "PDF" : page.background.displayName)
                                .foregroundStyle(.secondary)

                            if index == model.currentPageIndex {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(Color.accentColor)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .onMove { source, destination in
                    Task { await model.movePages(from: source, to: destination) }
                }
                .onDelete { offsets in
                    Task { await model.deletePages(at: offsets) }
                }
            }
            .environment(\.editMode, $editMode)
            .navigationTitle("Pages")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    EditButton()
                }
            }
            .frame(minWidth: 320, minHeight: 380)
        }
    }
}
