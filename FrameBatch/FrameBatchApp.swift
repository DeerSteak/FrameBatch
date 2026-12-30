import SwiftUI

@main
struct FrameBatchApp: App {
    var body: some Scene {
        WindowGroup("FrameBatch") {
            ContentView()
                .frame(minWidth: 850, minHeight: 650)
        }
        .defaultSize(width: 1120, height: 720)
    }
}
