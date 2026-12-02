import SwiftUI
import NettoCore

@main
struct NettoApp: App {
    @Environment(\.scenePhase) private var scenePhase

    init() {
        let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Netto", isDirectory: true)
        AppModel.shared = AppModel(store: JSONFileStore(directory: directory), clock: SystemClock())
    }

    var body: some Scene {
        WindowGroup {
            VStack(spacing: 8) {
                Text("Netto")
                    .font(.largeTitle.bold())
                Text("v\(NettoCore.version)")
                    .foregroundStyle(.secondary)
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background {
                AppModel.shared.flush()
            }
        }
    }
}
