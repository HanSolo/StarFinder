import SwiftUI

@main
struct StarFinderApp: App {
    var body: some Scene {
        Window("Star-Finder", id: "main") {
            ContentView()
                .frame(minWidth: 1000, minHeight: 550)
        }
        .defaultSize(width: 1400, height: 850)
    }
}
