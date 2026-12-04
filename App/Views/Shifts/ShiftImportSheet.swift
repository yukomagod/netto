import PhotosUI
import SwiftUI
import UniformTypeIdentifiers
import NettoCore

/// Смены из другого приложения: таблица (CSV) разбирается прямо на телефоне, PDF, скриншоты и отчёт часов
/// читает Claude. Перед добавлением — список с галочками; повторы и пересечения не отмечены.
struct ShiftImportSheet: View {
    var initial: DocumentPayload?
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var photo: PhotosPickerItem?
    @State private var showFiles = false
    @State private var pending: DocumentPayload?
    @State private var reading = false
    /// Чтение (Claude или на телефоне): закрыли лист — отменяется, чтобы не тратить ключ и не менять закрытый экран.
    @State private var work: Task<Void, Never>?
    @State private var error: String?
    @State private var found: [ImportedShift] = []
    @State private var notes: [String] = []
    @State private var selected: Set<String> = []
    @State private var result: String?
    @State private var started = false

    init(initial: DocumentPayload? = nil) {
        self.initial = initial
    }

    private enum RowStatus {
        case new, duplicate, overlap, invalid
    }

    var body: some View {
        NavigationStack {
            Form {
                if let result {
                    Section { Text(result) }
                    Section { Button(L("Готово")) { dismiss() } }
                } else if !found.isEmpty {
                    preview
                } else if reading {
                    Section {
                        HStack(spacing: 12) {
                            ProgressView()
                            Text(L("Claude читает файл… Обычно это 20–60 секунд."))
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
            .navigationTitle(L("Импорт смен"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("Закрыть")) { dismiss() } }
            }
            .fileImporter(isPresented: $showFiles, allowedContentTypes: [.pdf, .image, .commaSeparatedText, .plainText, .text]) { result in
                guard case let .success(url) = result else { return }
                do {
                    let payload = try DocumentLoader.load(from: url)
                    choose(payload)
                } catch {
                    self.error = ((error as? ClaudeError) ?? .unsupportedFile).message
                }
            }
            .onChange(of: photo) { _, item in
                // Сброс выбора после загрузки (чтобы то же фото выбиралось снова) — не новый выбор: не отменять чтение.
                guard let item else { return }
                work?.cancel(); work = Task { await loadPhoto(item) }
            }
            .onAppear {
                guard !started, let initial else { return }
                started = true
                choose(initial)
            }
        }
        .onDisappear { work?.cancel() }
    }

    // MARK: - Шаги

    private var sources: some View {
        Section {
            Button {
                showFiles = true
            } label: {
                Label(L("Файл: CSV, PDF или фото"), systemImage: "doc")
            }
            PhotosPicker(selection: $photo, matching: .images) {
                Label(L("Скриншот другого приложения"), systemImage: "photo")
            }
        } header: {
            Text(L("Откуда взять смены"))
        } footer: {
            Text(L("Таблицу (CSV) Netto разберёт сам и бесплатно. PDF, фото и скриншоты прочитает Claude по твоему ключу — примерно $0.1–0.2. Ещё можно в любом приложении нажать «Поделиться» → Netto."))
        }
    }

    private func privacy(_ payload: DocumentPayload) -> some View {
        Section {
            Text(L("Файл уйдёт в Claude (компания Anthropic) по твоему ключу, только чтобы прочитать смены. Netto больше никуда его не отправляет и копию не хранит."))
            Button(L("Понятно, отправить")) {
                var settings = model.data.settings
                settings.aiPrivacyAccepted = true
                model.update(settings: settings)
                send(payload)
            }
        } header: {
            Text(L("Перед отправкой"))
        }
    }

    @ViewBuilder
    private var preview: some View {
        Section {
            ForEach(found) { row in
                let rowStatus = status(of: row)
                Toggle(isOn: Binding(
                    get: { selected.contains(row.id) },
                    set: { on in if on { selected.insert(row.id) } else { selected.remove(row.id) } })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title(of: row)).monospacedDigit()
                        if let caption = caption(rowStatus, row) {
                            Text(caption).font(.caption).foregroundStyle(rowStatus == .new ? Color.secondary : Color.orange)
                        }
                    }
                }
                .disabled(rowStatus == .invalid || rowStatus == .duplicate)
            }
        } header: {
            Text(L("Нашлось смен: %@", found.count))
        } footer: {
            Text(L("Повторы и пересечения с твоими сменами не отмечены — так часы не посчитаются дважды."))
        }
        if !notes.isEmpty {
            Section(L("Заметки")) {
                ForEach(notes, id: \.self) { Text($0).font(.footnote) }
            }
        }
        Section {
            Button(L("Добавить смен: %@", selected.count)) { apply() }
                .disabled(selected.isEmpty)
                .accessibilityIdentifier("applyShiftImportButton")
        }
    }

    // MARK: - Логика

    private func choose(_ payload: DocumentPayload) {
        error = nil
        if case let .text(text) = payload {
            // Неясные даты (05/06) — как принято в стране: в США месяц первым.
            let rows = ShiftTableParser.parse(text, monthFirst: model.data.job.jurisdiction == .usa)
            if !rows.isEmpty {
                show(rows, notes: [])
                return
            }
        }
        pending = payload
        if model.data.settings.aiPrivacyAccepted {
            send(payload)
        }
    }

    private func send(_ payload: DocumentPayload) {
        guard !Task.isCancelled else { return }
        reading = true
        error = nil
        work?.cancel()
        work = Task {
            do {
                let answer = try await ClaudeClient.readShifts(payload, key: KeychainStore.load(), today: Date(),
                                                               country: model.data.job.jurisdiction)
                if answer.shifts.isEmpty {
                    error = L("Смен в файле не нашлось.") + (answer.notes.isEmpty ? "" : " " + answer.notes.joined(separator: " "))
                } else {
                    show(answer.shifts, notes: answer.notes)
                }
            } catch let failure as ClaudeError {
                error = failure.message
            } catch {
                self.error = ClaudeError.network.message
            }
            reading = false
            pending = nil
        }
    }

    private func show(_ rows: [ImportedShift], notes: [String]) {
        var unique: [ImportedShift] = []
        for row in rows where !unique.contains(where: { $0.id == row.id }) {
            unique.append(row)
        }
        found = unique.sorted { $0.date == $1.date ? $0.start < $1.start : $0.date < $1.date }
        self.notes = notes
        selected = Set(found.filter { status(of: $0) == .new }.map(\.id))
    }

    /// Смена строки, если её можно добавить: дата и время читаются, год — не дальше двух лет от сегодняшнего.
    private func validShift(of row: ImportedShift) -> Shift? {
        row.shift(calendar: model.calendar, now: Date())
    }

    private func status(of row: ImportedShift) -> RowStatus {
        guard let shift = validShift(of: row), let end = shift.end else { return .invalid }
        if model.data.shifts.contains(where: { $0.start == shift.start && $0.end == end }) { return .duplicate }
        if model.data.shifts.contains(where: { $0.start < end && shift.start < ($0.end ?? .distantFuture) }) { return .overlap }
        return .new
    }

    /// «12 ноября · 08:00–17:00»; не этого года — с годом («12 ноября 2025»), чтобы ошибку в годе было видно.
    private func title(of row: ImportedShift) -> String {
        let currentYear = model.calendar.yearMonth(Date()).year
        let day = row.shift(calendar: model.calendar).map { shift in
            model.calendar.yearMonth(shift.start).year == currentYear ? Fmt.shortDay(shift.start) : Fmt.fullDay(shift.start)
        } ?? row.date
        return "\(day) · \(row.start)–\(row.end)"
    }

    private func caption(_ status: RowStatus, _ row: ImportedShift) -> String? {
        switch status {
        case .invalid:
            if row.shift(calendar: model.calendar) != nil {
                return L("Год далеко от сегодняшнего — проверь дату")
            }
            return L("Не разобрать дату или время")
        case .duplicate: return L("Уже есть")
        case .overlap: return L("Пересекается с твоей сменой")
        case .new:
            var parts: [String] = []
            if let pause = row.breakMinutes, pause > 0 { parts.append(L("перерыв %@ мин", pause)) }
            if let note = row.note, !note.isEmpty { parts.append(note) }
            return parts.isEmpty ? nil : parts.joined(separator: " · ")
        }
    }

    private func apply() {
        var added = 0
        var skipped = 0
        for row in found where selected.contains(row.id) {
            guard let shift = validShift(of: row) else {
                skipped += 1
                continue
            }
            do {
                try model.save(shift)
                added += 1
            } catch {
                skipped += 1
            }
        }
        LiveActivityController.shared.syncSoon(model: model)
        result = L("Добавлено смен: %@.", added) + (skipped > 0 ? L(" Пропущено: %@ — они пересекаются с другими.", skipped) : "")
    }

    private func loadPhoto(_ item: PhotosPickerItem?) async {
        guard let item else { return }
        guard let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data),
              let jpeg = ImagePrep.jpeg(image) else {
            error = ClaudeError.unreadable.message
            return
        }
        choose(.jpeg(jpeg))
    }
}

/// Файл, открытый в Netto из другого приложения («Поделиться» → Netto): выбрать, что это.
struct IncomingFileSheet: View {
    let payload: DocumentPayload
    @Environment(AppModel.self) private var model
    @State private var choice: Choice?

    private enum Choice: String, Identifiable {
        case shifts, payslip, contract
        var id: String { rawValue }
    }

    init(payload: DocumentPayload) {
        self.payload = payload
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button { choice = .shifts } label: {
                        Label(L("Смены: экспорт другого приложения или отчёт часов"), systemImage: "calendar.badge.plus")
                    }
                    // Тлуш и договор Netto читает только израильские (см. DocumentKind.isSupported).
                    if DocumentKind.isSupported(in: model.data.job.jurisdiction) {
                        Button { choice = .payslip } label: {
                            Label(L("Тлуш — заполнить настройки"), systemImage: "doc.text.viewfinder")
                        }
                        Button { choice = .contract } label: {
                            Label(L("Договор — заполнить настройки"), systemImage: "signature")
                        }
                    }
                } header: {
                    Text(L("Что это за файл?"))
                }
            }
            .navigationTitle(L("Открыть в Netto"))
            .navigationBarTitleDisplayMode(.inline)
            .sheet(item: $choice) { picked in
                switch picked {
                case .shifts:
                    ShiftImportSheet(initial: payload)
                case .payslip:
                    DocumentImportSheet(kind: .payslip, job: jobBinding, tax: taxBinding, settings: settingsBinding, initial: payload)
                case .contract:
                    DocumentImportSheet(kind: .contract, job: jobBinding, tax: taxBinding, settings: settingsBinding, initial: payload)
                }
            }
        }
    }

    private var jobBinding: Binding<JobRules> {
        Binding(get: { model.data.job }, set: { model.update(job: $0) })
    }

    private var taxBinding: Binding<TaxProfile> {
        Binding(get: { model.data.tax }, set: { model.update(tax: $0) })
    }

    private var settingsBinding: Binding<AppSettings> {
        Binding(get: { model.data.settings }, set: { model.update(settings: $0) })
    }
}
