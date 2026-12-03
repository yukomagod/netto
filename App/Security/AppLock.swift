import LocalAuthentication
import NettoCore
import SwiftUI
import UIKit

/// Чем iPhone подтверждает, что это владелец.
enum LockMethod: Equatable {
    case faceID, touchID, passcode
    /// На iPhone выключен код-пароль: закрыть Netto нечем.
    case unavailable

    var symbol: String {
        switch self {
        case .faceID: return "faceid"
        case .touchID: return "touchid"
        case .passcode, .unavailable: return "lock.fill"
        }
    }

    /// Кнопка на экране замка.
    var unlockTitle: String {
        switch self {
        case .faceID: return L("Открыть по Face ID")
        case .touchID: return L("Открыть по Touch ID")
        case .passcode, .unavailable: return L("Открыть по коду-паролю")
        }
    }

    /// Переключатель в настройках.
    var settingTitle: String {
        switch self {
        case .faceID: return L("Вход по Face ID")
        case .touchID: return L("Вход по Touch ID")
        case .passcode, .unavailable: return L("Вход по коду-паролю")
        }
    }
}

enum AuthOutcome: Equatable {
    case success
    /// Отменил человек или iOS (звонок, ушёл из приложения): Netto остаётся закрытым, можно ещё раз.
    case cancelled
    /// Код-пароль на iPhone выключили: защищать нечем — без кода телефон и так открыт всем, Netto открывается.
    case unavailable
}

@MainActor
protocol DeviceAuthenticating {
    func method() -> LockMethod
    func authenticate(reason: String) async -> AuthOutcome
}

/// Face ID, Touch ID или код-пароль iPhone. Лицо не узналось — iOS сама предлагает ввести код-пароль.
struct DeviceAuthenticator: DeviceAuthenticating {
    func method() -> LockMethod {
        let context = LAContext()
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) else { return .unavailable }
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil) else { return .passcode }
        switch context.biometryType {
        case .faceID: return .faceID
        case .touchID: return .touchID
        default: return .passcode
        }
    }

    func authenticate(reason: String) async -> AuthOutcome {
        let context = LAContext()
        do {
            let passed = try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
            return passed ? .success : .cancelled
        } catch let error as LAError where error.code == .passcodeNotSet {
            return .unavailable
        } catch {
            return .cancelled
        }
    }
}

/// Для UI-тестов и скриншотов (`-demoLock`): «Face ID» проходит сразу, без окна iOS.
struct DemoAuthenticator: DeviceAuthenticating {
    func method() -> LockMethod { .faceID }
    func authenticate(reason: String) async -> AuthOutcome { .success }
}

/// Когда Netto закрыт: при запуске (если вход включён) и после фона не короче выбранной паузы.
/// Время — `ContinuousClock`: идёт и пока телефон спит, и не зависит от перевода часов.
struct AppLockState: Equatable {
    private(set) var locked: Bool
    private(set) var leftAt: ContinuousClock.Instant?

    init(enabled: Bool) {
        locked = enabled
    }

    /// Ушёл в фон: запомнить, когда (первый уход, пока не вернулся).
    mutating func left(at now: ContinuousClock.Instant) {
        if leftAt == nil { leftAt = now }
    }

    /// Вернулся: закрыть, если вход включён и в фоне не меньше `delay` секунд (0 — сразу).
    mutating func returned(at now: ContinuousClock.Instant, enabled: Bool, delay: Int) {
        defer { leftAt = nil }
        guard enabled else {
            locked = false
            return
        }
        if let since = leftAt, since.duration(to: now) >= .seconds(max(0, delay)) {
            locked = true
        }
    }

    mutating func unlock() {
        locked = false
    }
}

extension Appearance {
    var interfaceStyle: UIUserInterfaceStyle {
        switch self {
        case .system: return .unspecified
        case .light: return .light
        case .dark: return .dark
        }
    }
}

/// Вход в Netto по Face ID. Замок — отдельное окно поверх всего (открытых листов и предупреждений тоже):
/// встаёт при запуске и сразу при уходе в фон — тогда и в переключателе приложений сумм не видно.
@MainActor
@Observable
final class AppLockController {
    static var shared: AppLockController?

    private(set) var state: AppLockState
    private(set) var authenticating = false
    private(set) var method: LockMethod

    @ObservationIgnored private let authenticator: DeviceAuthenticating
    @ObservationIgnored private let autoPrompt: Bool
    @ObservationIgnored private let settings: @MainActor () -> AppSettings
    @ObservationIgnored private var window: UIWindow?
    @ObservationIgnored private weak var scene: UIWindowScene?
    @ObservationIgnored private weak var previousKeyWindow: UIWindow?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    /// Окна, спрятанные от VoiceOver на время замка.
    @ObservationIgnored private var hiddenFromAccessibility: [UIWindow] = []
    /// Face ID спрашивается сам один раз за каждое закрытие. Отменил — дальше только кнопкой:
    /// после окна Face ID приложение снова становится активным, и иначе окно шло бы по кругу.
    @ObservationIgnored private var promptPending: Bool
    @ObservationIgnored private(set) var promptTask: Task<Void, Never>?

    var isLocked: Bool { state.locked }
    var isShowingWindow: Bool { window != nil }

    init(authenticator: DeviceAuthenticating, autoPrompt: Bool = true, settings: @escaping @MainActor () -> AppSettings) {
        self.authenticator = authenticator
        self.autoPrompt = autoPrompt
        self.settings = settings
        let enabled = settings().appLock
        state = AppLockState(enabled: enabled)
        method = authenticator.method()
        promptPending = enabled
    }

    /// Общий замок приложения. Демо (`-demoLock`) — без окна iOS и без автоматического вопроса.
    static func setUp(demo: Bool) {
        guard shared == nil else { return }
        let lock = AppLockController(
            authenticator: demo ? DemoAuthenticator() : DeviceAuthenticator(),
            autoPrompt: !demo,
            settings: { AppModel.shared?.data.settings ?? AppSettings() })
        lock.startObserving()
        shared = lock
    }

    /// Что сейчас есть на iPhone: Face ID, Touch ID, только код-пароль или ничего.
    func currentMethod() -> LockMethod {
        method = authenticator.method()
        return method
    }

    // MARK: - Жизнь сцены

    func startObserving() {
        guard observers.isEmpty else { return }
        observe(UIScene.willConnectNotification) { lock, scene in lock.connected(scene) }
        observe(UIScene.didEnterBackgroundNotification) { lock, _ in lock.didEnterBackground() }
        observe(UIScene.willEnterForegroundNotification) { lock, _ in lock.willEnterForeground() }
        observe(UIScene.didActivateNotification) { lock, scene in lock.didActivate(scene) }
        observe(UIScene.didDisconnectNotification) { lock, scene in lock.disconnected(scene) }
    }

    /// Без очереди: уведомление обрабатывается сразу, синхронно — замок встаёт до снимка экрана для переключателя приложений.
    private func observe(_ name: Notification.Name,
                         _ handle: @escaping @MainActor @Sendable (AppLockController, UIWindowScene?) -> Void) {
        let token = NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { [weak self] note in
            let scene = note.object as? UIWindowScene
            MainActor.assumeIsolated {
                guard let self else { return }
                handle(self, scene)
            }
        }
        observers.append(token)
    }

    func connected(_ scene: UIWindowScene?) {
        if let scene { self.scene = scene }
        if state.locked { showWindow() }
    }

    /// iOS закрыла сцену (бывает в фоне): окно замка от неё больше ничего не закрывает.
    func disconnected(_ scene: UIWindowScene?) {
        guard let scene, scene === self.scene || window?.windowScene === scene else { return }
        if let stale = window { drop(stale) }
        self.scene = nil
        previousKeyWindow = nil
    }

    func didEnterBackground(at now: ContinuousClock.Instant = .now) {
        guard settings().appLock else { return }
        state.left(at: now)
        showWindow()
    }

    func willEnterForeground(at now: ContinuousClock.Instant = .now) {
        let current = settings()
        state.returned(at: now, enabled: current.appLock, delay: current.appLockDelaySeconds)
        if state.locked {
            promptPending = true
        } else {
            hideWindow()
        }
    }

    func didActivate(_ scene: UIWindowScene?) {
        if let scene { self.scene = scene }
        guard state.locked else {
            hideWindow()
            return
        }
        showWindow()
        guard autoPrompt, promptPending else { return }
        promptPending = false
        promptTask = Task { await self.unlock() }
    }

    // MARK: - Вход

    /// Спросить Face ID (или код-пароль) и открыть. Окно Face ID одно: повторное нажатие, пока оно открыто, ничего не делает.
    func unlock() async {
        guard state.locked, !authenticating else { return }
        authenticating = true
        let outcome = await authenticator.authenticate(reason: L("Открыть Netto"))
        authenticating = false
        guard outcome != .cancelled else { return }
        state.unlock()
        hideWindow()
    }

    /// Включить вход: сначала убедиться, что Face ID (или код-пароль) проходит.
    func confirmEnable() async -> Bool {
        guard currentMethod() != .unavailable, !authenticating else { return false }
        authenticating = true
        let outcome = await authenticator.authenticate(reason: L("Включить вход в Netto"))
        authenticating = false
        return outcome == .success
    }

    // MARK: - Окно замка

    private func showWindow() {
        guard let scene = self.scene else { return }
        // iOS могла закрыть сцену в фоне и создать новую: окно от прежней сцены ничего не закрывает.
        if let stale = window, stale.windowScene !== scene { drop(stale) }
        if window == nil { makeWindow(in: scene) }
        hideOthersFromAccessibility(in: scene)
    }

    private func makeWindow(in scene: UIWindowScene) {
        method = authenticator.method()
        // Клавиатура живёт в своём окне выше замка: убрать её, иначе можно печатать в спрятанное поле.
        scene.windows.forEach { $0.endEditing(true) }
        previousKeyWindow = scene.keyWindow
        let current = settings()
        // Окно замка — отдельное от приложения: язык и направление письма задаются ему заново.
        let host = UIHostingController(rootView: LockScreen(lock: self, accent: current.accent.color).languageEnvironment())
        // Непрозрачный фон сразу, ещё до первой отрисовки SwiftUI.
        host.view.backgroundColor = .systemBackground
        let lockWindow = UIWindow(windowScene: scene)
        lockWindow.windowLevel = .alert + 1
        lockWindow.overrideUserInterfaceStyle = current.appearance.interfaceStyle
        lockWindow.rootViewController = host
        lockWindow.accessibilityViewIsModal = true
        lockWindow.makeKeyAndVisible()
        lockWindow.layoutIfNeeded()
        window = lockWindow
    }

    /// VoiceOver и «Управление голосом» не читают Netto под замком. При запуске окно приложения
    /// появляется позже замка, поэтому проверка повторяется при каждом показе.
    private func hideOthersFromAccessibility(in scene: UIWindowScene) {
        for other in scene.windows where other !== window && !other.accessibilityElementsHidden
            && other.windowLevel.rawValue <= UIWindow.Level.alert.rawValue {
            other.accessibilityElementsHidden = true
            hiddenFromAccessibility.append(other)
        }
    }

    private func restoreAccessibility() {
        hiddenFromAccessibility.forEach { $0.accessibilityElementsHidden = false }
        hiddenFromAccessibility = []
    }

    private func drop(_ stale: UIWindow) {
        stale.isHidden = true
        window = nil
        restoreAccessibility()
    }

    private func hideWindow() {
        guard let lockWindow = window else { return }
        drop(lockWindow)
        // При запуске ключевого окна до замка ещё не было: тогда ключевым снова становится окно приложения.
        let main = previousKeyWindow ?? scene?.windows.first(where: {
            $0 !== lockWindow && !$0.isHidden && $0.windowLevel == .normal
        })
        main?.makeKey()
        previousKeyWindow = nil
    }
}
