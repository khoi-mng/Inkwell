import SwiftUI

@main
struct InkwellApp: App {
    @State private var library = LibraryModel()

    var body: some Scene {
        WindowGroup {
            content
                .task {
                    await library.reload()
                }
        }
    }

    @ViewBuilder
    private var content: some View {
        #if targetEnvironment(macCatalyst)
        LibraryView(model: library)
            .frame(minWidth: 820, minHeight: 620)
        #else
        LibraryView(model: library)
        #endif
    }
}
