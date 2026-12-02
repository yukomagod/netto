import SwiftUI
import NettoCore

@main
struct NettoApp: App {
    @Environment(\.scenePhase) private var scenePhase
    private let options = LaunchOptions(arguments: ProcessInfo.processInfo.arguments)

    init() {
        AppModel.bootstrap(options: options)
        if options.demoLock, let model = AppModel.shared {
            var settings = model.data.settings
            settings.appLock = true
            model.update(settings: settings)
        }
        AppLockController.setUp(demo: options.demoLock)
        // iOS могла закрыть приложение посреди поездки — продолжить её с накопленными км.
        TripTracker.shared.resumeIfNeeded()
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
                // Пока идёт смена — iOS будит Netto обновить деньги на плашке.
                if options.demoScenario == nil {
                    ShiftPlateRefresh.schedule(model: AppModel.shared)
                }
                // Копии «Открыть в Netto», если какие-то остались, не должны храниться и попадать в бэкап.
                DocumentLoader.purgeInbox()
            case .active:
                Task { await LiveActivityController.shared.appBecameActive(model: AppModel.shared) }
                SigningMonitor.shared.scheduleReminder(using: NotificationScheduler.shared)
                AppIconSwitcher.sync(AppModel.shared)
                if options.demoScenario == nil {
                    // Поездки, записанные без сети, — досчитать км от дома; городам — узнать названия.
                    Task {
                        await TripTracker.shared.refinePending()
                        await TripTracker.shared.fillMissingCityNames()
                    }
                }
            default:
                break
            }
        }
        .backgroundTask(.appRefresh(ShiftPlateRefresh.identifier)) {
            await ShiftPlateRefresh.run()
        }
    }
}

/// Параметры запуска для UI-тестов и скриншотов.
struct LaunchOptions {
    let demoScenario: DemoScenario?
    let forcedScheme: ColorScheme?
    let skipLaunchAnimation: Bool
    let demoLanguage: AppLanguage?
    let demoCountry: Country?
    let demoState: USState?
    /// Вход по Face ID включён, «Face ID» проходит по кнопке без окна iOS.
    let demoLock: Bool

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
        demoLanguage = value("-demoLanguage").flatMap(AppLanguage.init(rawValue:))
        demoCountry = value("-demoCountry").flatMap(Country.init(rawValue:))
        demoState = value("-demoState").flatMap(USState.init(rawValue:))
        demoLock = arguments.contains("-demoLock")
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
            let data = DemoData.make(scenario, now: Date())
            try? store.save(DemoData.customized(data, language: options.demoLanguage,
                                                country: options.demoCountry, state: options.demoState))
        } else {
            let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("Netto", isDirectory: true)
            store = JSONFileStore(directory: directory)
        }
        shared = AppModel(store: store, clock: SystemClock())
    }
}
