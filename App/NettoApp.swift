import SwiftUI
import NettoCore

@main
struct NettoApp: App {
    @Environment(\.scenePhase) private var scenePhase
    private let options = LaunchOptions(arguments: ProcessInfo.processInfo.arguments)

    init() {
        AppModel.bootstrap(options: options)
        let profile = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision")
            .flatMap { try? Data(contentsOf: $0) }
        SigningMonitor.shared = SigningMonitor(profileData: profile, clock: SystemClock())
    }

    var body: some Scene {
        WindowGroup {
            RootView(options: options)
                .environment(AppModel.shared)
                .environment(SigningMonitor.shared)
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background:
                AppModel.shared.flush()
            case .active:
                Task { await LiveActivityController.shared.appBecameActive(model: AppModel.shared) }
                SigningMonitor.shared.scheduleReminder(using: NotificationScheduler.shared)
            default:
                break
            }
        }
    }
}

/// Параметры запуска для UI-тестов и скриншотов.
struct LaunchOptions {
    let demoScenario: DemoScenario?
    let forcedScheme: ColorScheme?
    let skipLaunchAnimation: Bool

    init(arguments: [String]) {
        func value(_ key: String) -> String? {
            guard let index = arguments.firstIndex(of: key), index + 1 < arguments.count else { return nil }
            return arguments[index + 1]
        }
        demoScenario = value("-demoScenario").flatMap(DemoScenario.init(rawValue:))
        switch value("-forceTheme") {
        case "dark": forcedScheme = .dark
        case "light": forcedScheme = .light
        default: forcedScheme = nil
        }
        skipLaunchAnimation = arguments.contains("-skipLaunchAnimation")
    }
}

extension AppModel {
    /// Создаёт общую модель: настоящую или демо (для скриншотов). Вызывается и из App Intents.
    static func bootstrap(options: LaunchOptions = LaunchOptions(arguments: ProcessInfo.processInfo.arguments)) {
        guard shared == nil else { return }
        let store: JSONFileStore
        if let scenario = options.demoScenario {
            let directory = FileManager.default.temporaryDirectory
                .appendingPathComponent("netto-demo-\(UUID().uuidString)", isDirectory: true)
            store = JSONFileStore(directory: directory)
            try? store.save(DemoData.make(scenario, now: Date()))
        } else {
            let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("Netto", isDirectory: true)
            store = JSONFileStore(directory: directory)
        }
        shared = AppModel(store: store, clock: SystemClock())
    }
}
