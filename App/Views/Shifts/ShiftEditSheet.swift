import SwiftUI
import NettoCore

/// Правка смены. Сумма за смену пересчитывается сразу, при любом изменении, — с учётом других смен недели.
struct ShiftEditSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    let isNew: Bool
    private let original: Shift
    /// С чем сравниваются правки листа. Смену закончили с экрана блокировки, пока лист открыт, — лист берёт её конец
    /// и перерывы, как будто его открыли уже после этого: «идёт сейчас» не висит, перерыв не обнуляется.
    @State private var baseline: Shift
    @State private var start: Date
    @State private var end: Date?
    @State private var breakMinutes: Int
    @State private var note: String
    @State private var error: String?
    /// «Сейчас» для идущей смены: «Как посчитается» тикает, как «Заработано» на «Сегодня».
    @State private var now = Date()
    @State private var confirm = ConfirmState()

    init(shift: Shift, isNew: Bool) {
        self.isNew = isNew
        original = shift
        _baseline = State(initialValue: shift)
        _start = State(initialValue: shift.start)
        _end = State(initialValue: shift.end)
        _breakMinutes = State(initialValue: shift.closedBreakMinutes)
        _note = State(initialValue: shift.note)
    }

    /// Смена после «Готово»: правки листа поверх свежей записи — пока лист открыт, смену могли закончить
    /// или поставить на перерыв с экрана блокировки, и это не должно потеряться.
    private var draft: Shift {
        let latest = isNew ? original : (model.data.shifts.first { $0.id == original.id } ?? original)
        return latest.edited(from: baseline, start: Self.picked(start, opened: baseline.start),
                             end: end.map { Self.picked($0, opened: baseline.end ?? $0) },
                             breakMinutes: breakMinutes, note: note,
                             rebuildBreaks: isNew || original.source == .manual)
    }

    /// Время из пикера: не трогали — остаётся с секундами смены, поменяли — до минуты (пикер минут не знает).
    /// Иначе «Готово» без правок обрезало бы начало и конец до минуты.
    static func picked(_ value: Date, opened: Date) -> Date {
        value == opened ? opened : value.flooredToMinute
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if end == nil {
                        // Идущая смена не может начаться в будущем.
                        DatePicker(L("Начало"), selection: $start, in: ...model.clock.now,
                                   displayedComponents: [.date, .hourAndMinute])
                    } else {
                        DatePicker(L("Начало"), selection: $start, displayedComponents: [.date, .hourAndMinute])
                    }
                    if let end {
                        DatePicker(L("Конец"), selection: endBinding, in: start.addingTimeInterval(60)...,
                                   displayedComponents: [.date, .hourAndMinute])
                            .accessibilityIdentifier("endPicker")
                        HStack(spacing: 10) {
                            Button { shiftEnd(by: -15) } label: { Text(L("−15 мин")).fixedSize() }
                                .accessibilityLabel(L("Конец на 15 минут раньше"))
                                .accessibilityIdentifier("endMinusButton")
                            Button { shiftEnd(by: 15) } label: { Text(L("+15 мин")).fixedSize() }
                                .accessibilityLabel(L("Конец на 15 минут позже"))
                                .accessibilityIdentifier("endPlusButton")
                            Spacer(minLength: 8)
                            Text(L("длина %@ ч", Fmt.hm(seconds: Int(end.timeIntervalSince(start)))))
                                .font(.subheadline.monospacedDigit())
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        .buttonStyle(.bordered)
                        .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
                    } else {
                        LabeledContent(L("Конец"), value: L("идёт сейчас"))
                    }
                    Stepper(L("Перерыв: %@ мин", breakMinutes),
                            onIncrement: { breakMinutes = StepGrid.up(breakMinutes, step: 15, range: 0...maxBreak) },
                            onDecrement: { breakMinutes = StepGrid.down(breakMinutes, step: 15, range: 0...maxBreak) })
                        .disabled(end == nil)
                    TextField(L("Заметка"), text: $note)
                }
                Section(L("Как посчитается")) {
                    let preview = self.preview(now: now)
                    ForEach(preview.lines) { line in
                        HStack {
                            Circle().fill(line.color).frame(width: 8, height: 8)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(line.title).font(.subheadline)
                                if let detail = line.detail {
                                    Text(detail).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            Text(Fmt.money(line.amount)).font(.subheadline.weight(.semibold)).monospacedDigit()
                        }
                    }
                    HStack {
                        Text(L("Итого за смену")).font(.headline)
                        Spacer()
                        Text(Fmt.money(preview.total))
                            .font(.title3.bold())
                            .monospacedDigit()
                            .accessibilityIdentifier("shiftTotal")
                    }
                    .listRowSeparator(.hidden, edges: .top)
                }
                if let error {
                    Section { Text(error).foregroundStyle(.red) }
                }
                if !isNew {
                    Section {
                        Button(confirm.isArmed("delete") ? L("Точно удалить смену?") : L("Удалить смену")) {
                            guard confirm.confirm("delete") else { return }
                            model.delete(original.id)
                            LiveActivityController.shared.syncSoon(model: model)
                            dismiss()
                        }
                        .foregroundStyle(confirm.isArmed("delete") ? Palette.ot1 : Color.red)
                        .accessibilityIdentifier("shiftDeleteButton")
                    }
                }
            }
            .navigationTitle(isNew ? L("Новая смена") : L("Смена"))
            .navigationBarTitleDisplayMode(.inline)
            .onChange(of: start) { old, new in moveEnd(from: old, to: new) }
            .onChange(of: storedEnd) { _, newEnd in adoptEnd(newEnd) }
            .sensoryFeedback(.impact(weight: .light), trigger: confirm.armed)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("Отмена")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(L("Готово")) { save() } }
            }
        }
        .task {
            // Идущая смена — каждую секунду (в демо — раз в минуту), закрытая — не тикает.
            let step: Duration = ProcessInfo.processInfo.arguments.contains("-demoScenario") ? .seconds(60) : .seconds(1)
            while !Task.isCancelled {
                try? await Task.sleep(for: step)
                if end == nil { now = Date() }
            }
        }
    }

    /// Конец смены в данных (не на листе): у идущей смены он появляется, когда её заканчивают с экрана блокировки.
    private var storedEnd: Date? {
        model.data.shifts.first { $0.id == original.id }?.end
    }

    /// Перерыв не длиннее смены (до 4 ч).
    private var maxBreak: Int {
        guard let end else { return 240 }
        return max(0, min(240, Int(end.timeIntervalSince(start) / 60)))
    }

    /// Смену, открытую идущей, закончили с экрана блокировки: показать её конец и перерыв.
    private func adoptEnd(_ newEnd: Date?) {
        guard end == nil, baseline.end == nil, let newEnd,
              let stored = model.data.shifts.first(where: { $0.id == original.id }) else { return }
        baseline.end = stored.end
        baseline.breaks = stored.breaks
        end = newEnd
        breakMinutes = stored.closedBreakMinutes
    }

    private var endBinding: Binding<Date> {
        Binding(get: { end ?? start }, set: { end = max($0, start.addingTimeInterval(60)) })
    }

    /// Перенесли начало на другой день — конец переезжает на столько же дней (смена задним числом).
    /// Начало оказалось позже конца — конец сдвигается, длина смены сохраняется.
    private func moveEnd(from old: Date, to new: Date) {
        guard let current = end else { return }
        let cal = model.calendar.calendar
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: old), to: cal.startOfDay(for: new)).day ?? 0
        var moved = days == 0 ? current : (cal.date(byAdding: .day, value: days, to: current) ?? current)
        if moved < new.addingTimeInterval(60) {
            moved = new.addingTimeInterval(max(current.timeIntervalSince(old), 60))
        }
        if moved != current {
            end = moved
        }
    }

    private func shiftEnd(by minutes: Int) {
        guard let current = end else { return }
        let next = current.addingTimeInterval(Double(minutes) * 60)
        end = max(next, start.addingTimeInterval(60))
    }

    private struct PreviewLine: Identifiable {
        let id: String
        let title: String
        let detail: String?
        let amount: Decimal
        let color: Color
    }

    private func preview(now: Date) -> (lines: [PreviewLine], total: Decimal) {
        let rules = model.data.job
        let shift = draft
        let status = ShiftProjection.status(shift, among: model.data.shifts, rules: rules, now: shift.end ?? now,
                                            calendar: model.calendar, display: model.data.settings.earningsDisplay)
        // Идущая смена: доля идущей минуты — в строку её ставки, итог — как «Заработано» на «Сегодня».
        var amounts = status.amounts
        if shift.end == nil, let current = status.current, status.live > status.earned {
            amounts[current, default: 0] += status.live - status.earned
        }
        var lines: [PreviewLine] = []
        for category in PayCategory.allCases {
            guard let amount = amounts[category], let percent = DaySplitter.percent(category, rules: rules) else { continue }
            let minutes = status.minutes[category] ?? 0
            lines.append(PreviewLine(id: category.rawValue,
                                     title: CoreText.payTitle(category, percent: percent, weekend: rules.restWindow == .weekend),
                                     detail: minutes > 0 ? "\(Fmt.hours(minutes)) × \(Fmt.number(percent))%" : nil,
                                     amount: amount, color: Palette.color(category)))
        }
        if case let .perWorkDay(perDay) = rules.travel, !lines.isEmpty {
            lines.append(PreviewLine(id: "travel", title: L("Проезд за день"), detail: nil, amount: perDay, color: Palette.travel))
        }
        return (lines, lines.reduce(Decimal(0)) { $0 + $1.amount })
    }

    private func save() {
        do {
            try model.save(draft)
            LiveActivityController.shared.syncSoon(model: model)
            dismiss()
        } catch let ShiftError.overlaps(id) {
            let other = model.data.shifts.first { $0.id == id }
            let when = other.map { " (\(Fmt.shortDay($0.start)), \(Fmt.time($0.start))–\($0.end.map(Fmt.time) ?? L("сейчас")))" } ?? ""
            error = L("Эта смена пересекается с другой%@. Поправь время.", when)
        } catch ShiftError.endBeforeStart {
            error = L("Конец смены раньше начала.")
        } catch {
            self.error = L("Не получилось сохранить.")
        }
    }
}
