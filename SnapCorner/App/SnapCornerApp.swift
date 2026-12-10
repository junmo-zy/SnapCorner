import SwiftUI

@main
enum SnapCornerMain {
    @MainActor static func main() {
        let args = Array(CommandLine.arguments.dropFirst())
        if let first = args.first, !first.hasPrefix("-psn_"), !first.hasPrefix("-NS"), !first.hasPrefix("-Apple") {
            exit(CaptureCLI.client(args))
        }
        SnapCornerApp.main()
    }
}

struct SnapCornerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        Settings {
            EmptyView()
        }
    }
}
