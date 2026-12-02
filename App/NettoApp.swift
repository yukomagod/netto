import SwiftUI
import NettoCore

@main
struct NettoApp: App {
    var body: some Scene {
        WindowGroup {
            VStack(spacing: 8) {
                Text("Netto")
                    .font(.largeTitle.bold())
                Text("v\(NettoCore.version)")
                    .foregroundStyle(.secondary)
            }
        }
    }
}
