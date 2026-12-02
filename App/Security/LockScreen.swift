import SwiftUI

/// Экран замка: Netto закрыт, одна кнопка — Face ID (Touch ID или код-пароль).
struct LockScreen: View {
    let lock: AppLockController
    let accent: Color

    var body: some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: "lock.fill")
                .font(.system(size: 40, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 92, height: 92)
                .background(accent.gradient, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .accessibilityHidden(true)
            Text(L("Netto закрыт"))
                .font(.title.bold())
            Text(L("Зарплата и смены видны только тебе."))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Spacer()
            Button {
                Task { await lock.unlock() }
            } label: {
                Label(lock.method.unlockTitle, systemImage: lock.method.symbol)
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(lock.authenticating)
            .accessibilityIdentifier("lock.unlock")
        }
        .padding(.horizontal, 32)
        .padding(.bottom, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(uiColor: .systemBackground).ignoresSafeArea())
        .tint(accent)
    }
}
