import XCTest
import UIKit
import NettoCore
@testable import Netto

/// Вход по Face ID: когда Netto закрывается, что бывает при отмене и что окно Face ID не идёт по кругу.
@MainActor
final class AppLockTests: XCTestCase {
    private let start = ContinuousClock.now

    private func at(_ seconds: Int) -> ContinuousClock.Instant {
        start.advanced(by: .seconds(seconds))
    }

    private func settings(lock: Bool, delay: Int = 0) -> AppSettings {
        var value = AppSettings()
        value.appLock = lock
        value.appLockDelaySeconds = delay
        return value
    }

    private func makeLock(_ auth: FakeAuthenticator, settings value: AppSettings? = nil,
                          autoPrompt: Bool = false) -> AppLockController {
        let current = value ?? settings(lock: true)
        return AppLockController(authenticator: auth, autoPrompt: autoPrompt, settings: { current })
    }

    func testClosedAtLaunchOnlyWhenTurnedOn() {
        XCTAssertTrue(AppLockState(enabled: true).locked)
        XCTAssertFalse(AppLockState(enabled: false).locked)
    }

    func testClosesRightAwayAfterBackground() {
        var state = AppLockState(enabled: false)
        state.left(at: at(0))
        state.returned(at: at(1), enabled: true, delay: 0)
        XCTAssertTrue(state.locked)
    }

    func testDelayKeepsOpenUntilItPasses() {
        var state = AppLockState(enabled: false)
        state.left(at: at(0))
        state.returned(at: at(59), enabled: true, delay: 60)
        XCTAssertFalse(state.locked, "вернулся через 59 секунд при паузе в минуту — открыт")
        state.left(at: at(100))
        state.returned(at: at(160), enabled: true, delay: 60)
        XCTAssertTrue(state.locked, "минута прошла — закрыт")
    }

    func testTurnedOffNeverCloses() {
        var state = AppLockState(enabled: false)
        state.left(at: at(0))
        state.returned(at: at(3600), enabled: false, delay: 0)
        XCTAssertFalse(state.locked)
    }

    func testFaceIDOpens() async {
        let auth = FakeAuthenticator(.success)
        let lock = makeLock(auth)
        XCTAssertTrue(lock.isLocked)
        await lock.unlock()
        XCTAssertFalse(lock.isLocked)
        XCTAssertEqual(auth.calls, 1)
    }

    func testCancelKeepsClosed() async {
        let lock = makeLock(FakeAuthenticator(.cancelled))
        await lock.unlock()
        XCTAssertTrue(lock.isLocked)
    }

    /// Код-пароль на iPhone выключили — Netto не запирает хозяина навсегда.
    func testNoPasscodeOnPhoneOpens() async {
        let lock = makeLock(FakeAuthenticator(.unavailable))
        await lock.unlock()
        XCTAssertFalse(lock.isLocked)
    }

    /// Отменил Face ID — iOS снова делает приложение активным; новое окно Face ID само не появляется.
    func testCancelledPromptDoesNotRepeatByItself() async {
        let auth = FakeAuthenticator(.cancelled)
        let lock = makeLock(auth, autoPrompt: true)
        lock.didActivate(nil)
        await lock.promptTask?.value
        XCTAssertEqual(auth.calls, 1)
        lock.didActivate(nil)
        await lock.promptTask?.value
        XCTAssertEqual(auth.calls, 1, "второй раз — только кнопкой")
        XCTAssertTrue(lock.isLocked)
        // Ушёл и вернулся — Face ID снова спрашивается сам.
        lock.didEnterBackground(at: at(0))
        lock.willEnterForeground(at: at(5))
        lock.didActivate(nil)
        await lock.promptTask?.value
        XCTAssertEqual(auth.calls, 2)
    }

    func testShortTripKeepsOpenLongTripCloses() async {
        let lock = makeLock(FakeAuthenticator(.success), settings: settings(lock: true, delay: 300))
        await lock.unlock()
        lock.didEnterBackground(at: at(0))
        lock.willEnterForeground(at: at(120))
        XCTAssertFalse(lock.isLocked)
        lock.didEnterBackground(at: at(200))
        lock.willEnterForeground(at: at(500))
        XCTAssertTrue(lock.isLocked)
    }

    func testTurningOnNeedsFaceID() async {
        let cancelled = await makeLock(FakeAuthenticator(.cancelled), settings: settings(lock: false)).confirmEnable()
        XCTAssertFalse(cancelled)
        let passed = await makeLock(FakeAuthenticator(.success), settings: settings(lock: false)).confirmEnable()
        XCTAssertTrue(passed)
        let noPasscode = FakeAuthenticator(.success, method: .unavailable)
        let refused = await makeLock(noPasscode, settings: settings(lock: false)).confirmEnable()
        XCTAssertFalse(refused)
        XCTAssertEqual(noPasscode.calls, 0, "без код-пароля даже не спрашивает")
    }

    /// Нажал кнопку, пока окно Face ID уже открыто (сам вопрос при запуске) — второго окна нет.
    func testOneFaceIDAtATime() async {
        let auth = FakeAuthenticator(.success)
        auth.gated = true
        let lock = makeLock(auth)
        let first = Task { await lock.unlock() }
        for _ in 0..<1000 where auth.calls == 0 { await Task.yield() }
        await lock.unlock()
        XCTAssertEqual(auth.calls, 1)
        auth.release()
        await first.value
        XCTAssertFalse(lock.isLocked)
    }

    /// Без сцены (в тестах) окно замка не создаётся.
    func testNoWindowWithoutScene() {
        let lock = makeLock(FakeAuthenticator(.success))
        lock.connected(nil)
        lock.didActivate(nil)
        XCTAssertFalse(lock.isShowingWindow)
    }

    /// Замок на настоящей сцене: VoiceOver не читает Netto под ним; если iOS закрыла сцену и открыла заново,
    /// замок встаёт снова, а не остаётся в окне старой сцены.
    func testLockWindowOnRealScene() async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let lock = makeLock(FakeAuthenticator(.success))
        lock.connected(scene)
        XCTAssertTrue(lock.isShowingWindow)
        let others = scene.windows.filter { !$0.isHidden && $0.windowLevel == .normal }
        XCTAssertFalse(others.isEmpty)
        XCTAssertTrue(others.allSatisfy { $0.accessibilityElementsHidden }, "VoiceOver не читает Netto под замком")
        lock.disconnected(scene)
        XCTAssertFalse(lock.isShowingWindow)
        XCTAssertFalse(others.contains { $0.accessibilityElementsHidden })
        lock.didActivate(scene)
        XCTAssertTrue(lock.isShowingWindow, "после новой сцены замок снова встаёт")
        await lock.unlock()
        XCTAssertFalse(lock.isShowingWindow)
        XCTAssertFalse(others.contains { $0.accessibilityElementsHidden }, "после входа всё снова читается")
    }
}

@MainActor
private final class FakeAuthenticator: DeviceAuthenticating {
    let outcome: AuthOutcome
    let kind: LockMethod
    var calls = 0
    var gated = false
    private var waiter: CheckedContinuation<Void, Never>?

    init(_ outcome: AuthOutcome, method: LockMethod = .faceID) {
        self.outcome = outcome
        kind = method
    }

    func method() -> LockMethod { kind }

    func authenticate(reason: String) async -> AuthOutcome {
        calls += 1
        if gated { await withCheckedContinuation { waiter = $0 } }
        return outcome
    }

    func release() {
        waiter?.resume()
        waiter = nil
    }
}
