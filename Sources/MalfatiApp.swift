import SwiftUI

@main
struct MalfatiApp: App {
    @StateObject private var store = FileStore()

    var body: some Scene {
        WindowGroup {
            FileBrowserView()
                .environmentObject(store)
                .environment(\.layoutDirection, .rightToLeft)
                .onOpenURL { url in
                    store.handleOpenURL(url)
                }
        }
    }
}
