import SwiftUI

@main
struct OzanApp: App {
    @StateObject private var library = Library()
    @StateObject private var player = Player()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            LibraryView()
                .environmentObject(library)
                .environmentObject(player)
                .preferredColorScheme(.dark)
                .tint(Theme.amber)
        }
        .onChange(of: phase) { _, p in
            // Arka plana geçerken yeri kaydet; çalma devam eder.
            if p == .background && !player.isPlaying { player.pause() }
        }
    }
}
