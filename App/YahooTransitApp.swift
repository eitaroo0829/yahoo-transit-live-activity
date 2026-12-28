import SwiftUI

@main
struct YahooTransitApp: App {
    var body: some Scene {
        WindowGroup {
            if ProcessInfo.processInfo.arguments.contains("-preview") {
                PreviewView()
            } else {
                ContentView()
            }
        }
    }
}
