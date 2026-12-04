import SwiftUI
import NettoCore

/// Отметить отпуск или больничный: вид, с какого по какое число, заметка. Пятницы, субботы и праздники не отмечаются.
struct AbsenceSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var kind: AbsenceKind
    @State private var from: Date
    @State private var to: Date
    @State private var note = ""

    init(kind: AbsenceKind = .vacation, day: Date = Date()) {
        _kind = State(initialValue: kind)
        _from = State(initialValue: day)
        _to = State(initialValue: day)
    }

    /// Сколько рабочих дней отметится (уже отмеченные и дни со сменой — нет).
    private var days: Int { model.absenceDaysToMark(from: from, to: to).count }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker(L("Что"), selection: $kind) {
                        Text(L("Отпуск")).tag(AbsenceKind.vacation)
                        Text(L("Больничный")).tag(AbsenceKind.sick)
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("absenceKind")
                    DatePicker(L("С"), selection: $from, displayedComponents: .date)
                    DatePicker(L("По"), selection: $to, in: from..., displayedComponents: .date)
                    TextField(L("Заметка"), text: $note)
                } footer: {
                    Text(L("Будет отмечено рабочих дней: %@. Пятницы, субботы, праздники и дни со сменой не отмечаются.", String(days)))
                }
            }
            .navigationTitle(L("Отпуск или больничный"))
            .navigationBarTitleDisplayMode(.inline)
            .onChange(of: from) { _, new in
                if to < new { to = new }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("Отмена")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Готово")) {
                        model.addAbsences(kind, from: from, to: to,
                                          note: note.trimmingCharacters(in: .whitespacesAndNewlines))
                        dismiss()
                    }
                    .disabled(days == 0)
                    .accessibilityIdentifier("absenceDone")
                }
            }
        }
    }
}

/// День отпуска или болезни в списке смен.
struct AbsenceRow: View {
    let absence: Absence
    /// В этот день есть смена: день оплачен работой, отметка его второй раз не оплачивает.
    var onWorkedDay = false

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: absence.kind == .vacation ? "beach.umbrella" : "cross.case")
                .font(.title3)
                .foregroundStyle(Palette.color(absence.kind == .vacation ? .vacation : .sick))
                .frame(width: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(absence.kind == .vacation ? L("Отпуск") : L("Больничный")).font(.body.weight(.semibold))
                if !absence.note.isEmpty {
                    Text(absence.note).font(.footnote).foregroundStyle(.secondary)
                }
                if onWorkedDay {
                    Text(absence.kind == .vacation ? L("В этот день смена — он оплачен работой, не отпуском")
                                                   : L("В этот день смена — он оплачен работой, не больничным"))
                        .font(.footnote)
                        .foregroundStyle(.orange)
                }
            }
            Spacer()
        }
        .contentShape(Rectangle())
    }
}
