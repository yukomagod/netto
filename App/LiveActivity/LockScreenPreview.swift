import SwiftUI
import NettoCore

/// Превью плашки экрана блокировки внутри приложения — для скриншотов (`-demoScenario liveActivity`).
struct LockScreenPreview: View {
    @Environment(AppModel.self) private var model

    init() {}

    var body: some View {
        ZStack {
            Color(hex: 0x0F172A).ignoresSafeArea()
            VStack(spacing: 6) {
                Text(Fmt.day(Date())).font(.title3.weight(.semibold)).foregroundStyle(.white.opacity(0.8))
                Text(Fmt.time(Date())).font(.system(size: 88, weight: .semibold)).foregroundStyle(.white)
                Spacer()
                if let shift = model.activeShift {
                    ShiftLockScreenView(
                        attributes: ShiftActivityAttributes(jobName: model.data.job.displayName,
                                                            currencyCode: model.data.settings.currencyCode,
                                                            language: model.data.settings.language.rawValue,
                                                            timeZone: model.calendar.calendar.timeZone.identifier),
                        state: LiveActivityPlan.contentState(for: shift, among: model.data.shifts, rules: model.data.job, now: Date()),
                        isStale: false)
                        .background(Color.black.opacity(0.78), in: RoundedRectangle(cornerRadius: 26))
                        .padding(.horizontal, 12)
                }
                Spacer().frame(height: 120)
            }
            .padding(.top, 70)
        }
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("lockScreenPreview")
    }
}
