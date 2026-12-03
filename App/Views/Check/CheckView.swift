import SwiftUI
import NettoCore

/// Раздел «Проверка»: отчёт часов работодателя и тлуш — против смен и расчёта Netto.
struct CheckView: View {
    @Environment(AppModel.self) private var model
    @State private var sheet: CheckSheet?

    private enum CheckSheet: String, Identifiable {
        case attendance, payslip
        var id: String { rawValue }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button { sheet = .attendance } label: {
                        row(L("Сверить с отчётом часов"),
                            L("Отчёт часов от работодателя против твоих смен — по дням: какие часы он не записал."),
                            symbol: "list.bullet.clipboard")
                    }
                    .accessibilityIdentifier("checkAttendance")
                    if DocumentKind.isSupported(in: model.data.job.jurisdiction) {
                        Button { sheet = .payslip } label: {
                            row(L("Проверить тлуш"),
                                L("Ставка, часы, налоги и нетто из тлуша против расчёта Netto за тот же месяц."),
                                symbol: "doc.text.magnifyingglass")
                        }
                        .accessibilityIdentifier("checkPayslip")
                    }
                } footer: {
                    Text(L("Netto сверяет на телефоне. Claude по твоему ключу только читает документы — без ключа тоже работает."))
                }
            }
            .navigationTitle(L("Проверка"))
            .sheet(item: $sheet) { which in
                switch which {
                case .attendance:
                    AttendanceCheckSheet()
                case .payslip:
                    PayslipCheckSheet(month: model.calendar.yearMonth(Date()).adding(months: -1))
                }
            }
        }
    }

    private func row(_ title: String, _ detail: String, symbol: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.title2)
                .foregroundStyle(Palette.base)
                .frame(width: 34)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.body.weight(.semibold))
                // Серым, а не цветом кнопки: светло-голубой мелкий текст читается плохо.
                Text(detail).font(.subheadline).foregroundStyle(Color.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}
