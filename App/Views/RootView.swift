import SwiftUI
import NettoCore

enum AppTab: Hashable {
    case today, shifts, pay, check, settings
}

struct RootView: View {
    let options: LaunchOptions
    @Environment(AppModel.self) private var model
    @State private var tab: AppTab = .today
    @State private var showLaunch: Bool
    @State private var incoming: IncomingFile?
    /// Файл из «Открыть в Netto» не прочитался.
    @State private var openError: String?

    /// Файл, присланный в Netto из другого приложения.
    struct IncomingFile: Identifiable {
        let id = UUID()
        let payload: DocumentPayload
    }

    init(options: LaunchOptions) {
        self.options = options
        _showLaunch = State(initialValue: !options.skipLaunchAnimation && options.demoScenario != .liveActivity)
    }

    var body: some View {
        ZStack {
            if options.demoScenario == .liveActivity {
                LockScreenPreview()
            } else if !model.data.settings.onboardingDone {
                WelcomeView()
                    .transition(.opacity)
            } else {
                TabView(selection: $tab) {
                    TodayView(launchDelay: showLaunch ? 1.1 : 0, openPay: { tab = .pay })
                        .tabItem { Label(L("Сегодня"), systemImage: "clock") }
                        .tag(AppTab.today)
                    ShiftsView()
                        .tabItem { Label(L("Смены"), systemImage: "calendar") }
                        .tag(AppTab.shifts)
                    PayView()
                        .tabItem { Label(L10n.language == .ruIsrael ? "Маскорет" : L("Зарплата"), systemImage: "banknote") }
                        .tag(AppTab.pay)
                    CheckPlaceholderView()
                        .tabItem { Label(L("Проверка"), systemImage: "doc.text.magnifyingglass") }
                        .tag(AppTab.check)
                    SettingsView()
                        .tabItem { Label(L("Настройки"), systemImage: "slider.horizontal.3") }
                        .tag(AppTab.settings)
                }
            }
            if showLaunch && model.data.settings.onboardingDone {
                LaunchView(symbol: model.data.job.jurisdiction.symbol) {
                    withAnimation(.easeOut(duration: 0.25)) { showLaunch = false }
                }
                .transition(.opacity)
                .zIndex(1)
            }
        }
        // Новый язык — всё приложение заново. На приветственном экране язык выбирают прямо на нём,
        // и он перерисовывается сам, не теряя выбранную страну и ставку.
        .id(model.data.settings.onboardingDone ? Optional(model.data.settings.language) : nil)
        .preferredColorScheme(options.forcedScheme ?? model.data.settings.appearance.colorScheme)
        .tint(model.data.settings.accent.color)
        .accentColor(model.data.settings.accent.color)
        .environment(\.locale, Fmt.locale)
        // Иврит — справа налево: всё приложение, вместе с листами, которые открываются отсюда.
        .environment(\.layoutDirection, L10n.layoutDirection)
        .environment(\.timeZone, IsraelCalendar.shared.calendar.timeZone)
        .environment(\.calendar, IsraelCalendar.shared.calendar)
        .onOpenURL { url in
            guard url.isFileURL else { return }
            // Копия файла в Documents/Inbox удаляется сразу после чтения; не прочитался — сказать об этом.
            do {
                let payload = try DocumentLoader.takeIncoming(url)
                incoming = IncomingFile(payload: payload)
            } catch {
                openError = ((error as? ClaudeError) ?? .unsupportedFile).message
            }
        }
        .sheet(item: $incoming) { file in
            IncomingFileSheet(payload: file.payload)
        }
        .alert("Netto", isPresented: problemAlert) {
            Button(L("Понятно"), role: .cancel) {}
        } message: {
            Text(model.storageProblem ?? openError ?? "")
        }
        .onAppear {
            Fmt.currencyCode = model.data.settings.currencyCode
            // После приветственного экрана заставка не нужна: она играет только при обычном открытии.
            if !model.data.settings.onboardingDone { showLaunch = false }
        }
    }

    /// Одно окно для двух проблем: данные не прочитались или присланный файл не открылся.
    private var problemAlert: Binding<Bool> {
        Binding(
            get: { model.storageProblem != nil || openError != nil },
            set: { shown in
                guard !shown else { return }
                model.storageProblem = nil
                openError = nil
            })
    }
}

/// Раздел «Проверка» появится в следующей версии (план 3).
struct CheckPlaceholderView: View {
    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                Image(systemName: "doc.text.magnifyingglass")
                    .font(.system(size: 48))
                    .foregroundStyle(Palette.base)
                Text(L("Проверка тлуша и отчёта часов"))
                    .font(.title3.bold())
                Text(L("Скоро: загрузишь PDF или фото, Claude прочитает, а Netto сверит с расчётом и покажет, где недоплатили."))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 32)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(.systemGroupedBackground))
            .navigationTitle(L("Проверка"))
        }
    }
}
