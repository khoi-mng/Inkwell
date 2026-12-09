import SwiftUI

@main
struct InkwellApp: App {
    @State private var library = LibraryModel()

    var body: some Scene {
        WindowGroup {
            LibraryView(model: library)
                .task {
                    await library.reload()
                }
        }
    }
}
