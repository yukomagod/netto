import PhotosUI
import SwiftUI
import NettoCore

/// «Сверить с отчётом часов»: отчёт работодателя (PDF, фото, таблица) против смен Netto по дням.
/// Таблицу и PDF с текстом Netto читает сам; фото и сканы — Claude по ключу, а без ключа — распознавание на телефоне.
struct AttendanceCheckSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var photo: PhotosPickerItem?
    @State private var showFiles = false
    @State private var pending: DocumentPayload?
    @State private var reading = false
    /// Чтение (Claude или на телефоне): закрыли лист — отменяется, чтобы не тратить ключ и не менять закрытый экран.
    @State private var work: Task<Void, Never>?
    @State private var error: String?
    @State private var comparison: AttendanceComparison?
    /// Строки прочитанного отчёта — чтобы пересчитать сверку, когда смены из него добавлены.
    @State private var reportRows: [ImportedShift] = []
    @State private var readByClaude = false
    /// Дни, смены которых уже добавлены из отчёта.
    @State private var added: Set<Date> = []

    private var hasKey: Bool { KeychainStore.load() != nil }

    var body: some View {
        NavigationStack {
            Form {
                if let comparison {
                    results(comparison)
                } else if reading {
                    Section {
                        HStack(spacing: 12) {
                            ProgressView()
                            Text(L("Читаю отчёт…"))
                        }
                    }
                } else if let pending, !model.data.settings.aiPrivacyAccepted {
                    privacy(pending)
                } else {
                    sources
                }
                if let error {
                    Section { Text(error).foregroundStyle(.red) }
                }
            }
            .navigationTitle(L("Сверка с отчётом часов"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("Закрыть")) { dismiss() } }
            }
            .fileImporter(isPresented: $showFiles,
                          allowedContentTypes: [.pdf, .image, .commaSeparatedText, .plainText, .text]) { result in
                guard case let .success(url) = result else { return }
                do {
                    choose(try DocumentLoader.load(from: url))
                } catch {
                    self.error = ((error as? ClaudeError) ?? .unsupportedFile).message
                }
            }
            .onChange(of: photo) { _, item in
                // Сброс выбора после загрузки (чтобы то же фото выбиралось снова) — не новый выбор: не отменять чтение.
                guard let item else { return }
                work?.cancel(); work = Task { await loadPhoto(item) }
            }
        }
        .onDisappear { work?.cancel() }
    }

    // MARK: - Шаги

    private var sources: some View {
        Section {
            Button { showFiles = true } label: {
                Label(L("Файл: PDF, фото или таблица"), systemImage: "doc")
            }
            .accessibilityIdentifier("attendanceFile")
            PhotosPicker(selection: $photo, matching: .images) {
                Label(L("Фото или скриншот отчёта"), systemImage: "photo")
            }
        } header: {
            Text(L("Отчёт часов от работодателя"))
        } footer: {
            Text(hasKey
                 ? L("Таблицу и PDF с текстом Netto прочитает сам и бесплатно; фото и сканы — Claude по твоему ключу (примерно $0.1).")
                 : L("Таблицу и PDF с текстом Netto прочитает сам; фото и сканы распознает на телефоне (даты и время). С ключом Claude в Настройках будет точнее."))
        }
    }

    private func privacy(_ payload: DocumentPayload) -> some View {
        Section {
            Text(L("Файл уйдёт в Claude (компания Anthropic) по твоему ключу, только чтобы прочитать смены. Netto больше никуда его не отправляет и копию не хранит."))
            Button(L("Понятно, отправить")) {
                var settings = model.data.settings
                settings.aiPrivacyAccepted = true
                model.update(settings: settings)
                sendToClaude(payload)
            }
        } header: {
            Text(L("Перед отправкой"))
        }
    }

    @ViewBuilder
    private func results(_ check: AttendanceComparison) -> some View {
        Section {
            row(L("По отчёту"), Fmt.hours(check.reportMinutes))
            row(L("В Netto"), Fmt.hours(check.nettoMinutes))
            if check.missingFromReport > 0 {
                let money = Money.amount(minutes: check.missingFromReport, rate: model.data.job.hourlyRate, percent: 100)
                Text(L("В отчёте нет ≈ %@ из твоих смен — это ≈ %@ по обычной ставке. Покажи работодателю.",
                       Fmt.hours(check.missingFromReport), Fmt.money(money)))
                    .font(.subheadline)
                    .foregroundStyle(.orange)
                    .accessibilityIdentifier("attendanceMissing")
            } else if check.problems == 0 {
                Label(L("Отчёт совпадает со сменами Netto."), systemImage: "checkmark.seal")
                    .foregroundStyle(Palette.positive)
            }
        } header: {
            Text(L("Итог"))
        } footer: {
            Text(readByClaude ? L("Отчёт прочитал Claude.") : L("Отчёт прочитан на телефоне — проверь даты и время."))
        }
        Section {
            ForEach(check.days) { day in
                dayRow(day)
            }
        } header: {
            Text(L("По дням"))
        } footer: {
            Text(L("«Нет в Netto» — смену из отчёта можно добавить. Оранжевым — часы, которых у работодателя нет."))
        }
        Section {
            Button(L("Другой отчёт")) {
                comparison = nil
                reportRows = []
                added = []
                error = nil
            }
        }
    }

    private func dayRow(_ day: AttendanceDay) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: L10n.directionMark + "\(Fmt.weekday(day.day)) \(Fmt.shortDay(day.day))")
                    .font(.subheadline.weight(.semibold))
                Text(detail(day)).font(.caption).foregroundStyle(color(day))
            }
            Spacer()
            if day.status == .onlyInReport {
                if added.contains(day.day) {
                    Image(systemName: "checkmark").foregroundStyle(Palette.positive)
                } else {
                    Button(L("Добавить")) { add(day) }
                        .buttonStyle(.borderless)
                }
            }
        }
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(value).fontWeight(.semibold).monospacedDigit()
        }
    }

    private func detail(_ day: AttendanceDay) -> String {
        switch day.status {
        case .same: return L("совпадает · %@", Fmt.hours(day.nettoMinutes))
        case .onlyInReport: return L("нет в Netto · в отчёте %@", Fmt.hours(day.reportMinutes))
        case .onlyInNetto: return L("нет в отчёте · в Netto %@", Fmt.hours(day.nettoMinutes))
        case .different: return L("в Netto %@, в отчёте %@", Fmt.hours(day.nettoMinutes), Fmt.hours(day.reportMinutes))
        }
    }

    private func color(_ day: AttendanceDay) -> Color {
        switch day.status {
        case .same: return .secondary
        case .onlyInReport: return Palette.base
        case .onlyInNetto: return .orange
        case .different: return day.difference > 0 ? .orange : Palette.base
        }
    }

    // MARK: - Логика

    private func choose(_ payload: DocumentPayload) {
        // Лист закрыли, пока грузилось фото, — не читать.
        guard !Task.isCancelled else { return }
        error = nil
        reading = true
        work?.cancel()
        work = Task {
            // Сначала без Claude: таблица и PDF с текстом; без ключа — ещё и распознавание фото на телефоне.
            let local = await ReportReader.local(payload, monthFirst: model.data.job.jurisdiction == .usa,
                                                 recognize: !hasKey)
            reading = false
            if !local.isEmpty {
                show(local, byClaude: false)
                return
            }
            guard hasKey else {
                error = L("Смен в отчёте не нашлось. Пришли PDF или фото, где видны даты и время входа и выхода.")
                return
            }
            pending = payload
            if model.data.settings.aiPrivacyAccepted {
                sendToClaude(payload)
            }
        }
    }

    private func sendToClaude(_ payload: DocumentPayload) {
        guard !Task.isCancelled else { return }
        reading = true
        error = nil
        work?.cancel()
        work = Task {
            do {
                let answer = try await ClaudeClient.readShifts(payload, key: KeychainStore.load(), today: Date(),
                                                               country: model.data.job.jurisdiction)
                show(answer.shifts, byClaude: true)
            } catch let failure as ClaudeError {
                error = failure.message
            } catch {
                self.error = ClaudeError.network.message
            }
            reading = false
            pending = nil
        }
    }

    private func show(_ rows: [ImportedShift], byClaude: Bool) {
        readByClaude = byClaude
        let check = AttendanceCheck.compare(report: rows, shifts: model.data.shifts, now: Date(), calendar: model.calendar)
        if check.days.isEmpty {
            error = L("Смен в отчёте не нашлось. Пришли PDF или фото, где видны даты и время входа и выхода.")
        } else {
            reportRows = rows
            comparison = check
        }
    }

    /// Смены дня из отчёта — в Netto (пересекающиеся с другими не добавятся); сверка пересчитывается.
    private func add(_ day: AttendanceDay) {
        var saved = 0
        for row in day.report {
            guard let shift = row.shift(calendar: model.calendar, now: Date()) else { continue }
            if (try? model.save(shift)) != nil { saved += 1 }
        }
        guard saved > 0 else {
            error = L("Не получилось добавить: смена пересекается с другой.")
            return
        }
        added.insert(day.day)
        error = saved < day.report.count ? L("Добавлено не всё: часть смен пересекается с другими.") : nil
        comparison = AttendanceCheck.compare(report: reportRows, shifts: model.data.shifts, now: Date(),
                                             calendar: model.calendar)
        LiveActivityController.shared.syncSoon(model: model)
    }

    private func loadPhoto(_ item: PhotosPickerItem?) async {
        guard let item else { return }
        // Сбросить выбор, чтобы то же фото можно было выбрать ещё раз.
        photo = nil
        guard let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data),
              let jpeg = ImagePrep.jpeg(image) else {
            error = ClaudeError.unreadable.message
            return
        }
        choose(.jpeg(jpeg))
    }
}
