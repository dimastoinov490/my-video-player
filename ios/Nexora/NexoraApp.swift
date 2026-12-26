import SwiftUI

@main
struct NexoraApp: App {
    @StateObject private var library = MediaLibrary()

    var body: some Scene {
        WindowGroup {
            LibraryView()
                .environmentObject(library)
                .preferredColorScheme(.dark)
                .tint(AppTheme.accent)
        }
    }
}
