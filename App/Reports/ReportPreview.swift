import PDFKit
import SwiftUI

/// Что открыть в просмотре: отчёт PDF или таблицу CSV.
struct ReportPreviewItem: Identifiable {
    enum Kind {
        case pdf, csv
    }

    let id = UUID()
    let kind: Kind
    let url: URL
    let title: String
}

/// Отчёт внутри Netto: сначала посмотреть, потом «Экспорт» (сохранить в Файлы, отправить).
struct ReportPreviewSheet: View {
    let item: ReportPreviewItem
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                switch item.kind {
                case .pdf:
                    PDFPreview(url: item.url)
                        .ignoresSafeArea(edges: .bottom)
                case .csv:
                    CSVTable(rows: ReportTable.rows(fromFile: item.url))
                }
            }
            .navigationTitle(item.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // Длинный заголовок («Отчёт Netto · Декабрь 2026») уменьшается, а не обрезается многоточием.
                ToolbarItem(placement: .principal) {
                    Text(item.title)
                        .font(.headline)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .accessibilityAddTraits(.isHeader)
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("Готово")) { dismiss() }
                        .accessibilityIdentifier("reportDone")
                }
                ToolbarItem(placement: .primaryAction) {
                    ShareLink(item: item.url) {
                        Label(L("Экспорт"), systemImage: "square.and.arrow.up")
                    }
                    .accessibilityIdentifier("reportExport")
                }
            }
        }
    }
}

/// PDF во всю ширину, страницы листаются вниз.
struct PDFPreview: UIViewRepresentable {
    let url: URL

    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.displayDirection = .vertical
        view.backgroundColor = .secondarySystemBackground
        view.document = PDFDocument(url: url)
        view.accessibilityIdentifier = "reportPDF"
        return view
    }

    func updateUIView(_ view: PDFView, context: Context) {
        if view.document?.documentURL != url {
            view.document = PDFDocument(url: url)
        }
    }
}

/// Таблица CSV как таблица: первая колонка влево, числа вправо; пустая строка — разделитель между таблицами.
/// Сумма показывается сразу после названия, чтобы на узком экране её было видно без прокрутки (файл — как был).
struct CSVTable: View {
    let rows: [[String]]

    /// Порядок колонок для экрана: «Сумма» (пятая колонка в обеих таблицах Netto) — второй.
    static func displayRows(_ rows: [[String]]) -> [[String]] {
        rows.map { row in
            guard row.count >= 5 else { return row }
            var reordered = row
            reordered.insert(reordered.remove(at: 4), at: 1)
            return reordered
        }
    }

    var body: some View {
        // Таблица меньше экрана — от верхнего левого угла, а не посередине.
        GeometryReader { geometry in
            ScrollView([.vertical, .horizontal]) {
                table
                    .frame(minWidth: geometry.size.width, minHeight: geometry.size.height, alignment: .topLeading)
            }
            .defaultScrollAnchor(.topLeading)
            .accessibilityIdentifier("reportCSV")
        }
    }

    private var table: some View {
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 8) {
                ForEach(displayed.indices, id: \.self) { index in
                    let row = displayed[index]
                    if row.allSatisfy(\.isEmpty) {
                        Divider().gridCellUnsizedAxes(.horizontal)
                    } else {
                        GridRow {
                            ForEach(row.indices, id: \.self) { column in
                                Text(row[column])
                                    .font(isHeader(index) ? .footnote.weight(.semibold) : .footnote)
                                    .monospacedDigit()
                                    .lineLimit(1)
                                    .gridColumnAlignment(column == 0 ? .leading : .trailing)
                            }
                        }
                    }
                }
            }
            .padding()
    }

    private var displayed: [[String]] { Self.displayRows(rows) }

    /// Заголовок — первая строка и строка сразу после пустой (начало таблицы поездок).
    private func isHeader(_ index: Int) -> Bool {
        index == 0 || rows[index - 1].allSatisfy(\.isEmpty)
    }
}

/// Разбор таблицы CSV Netto: «;» между полями, поле с «;», кавычками или переносом — в кавычках
/// (кавычка внутри — двойная), метка BOM в начале пропускается.
enum ReportTable {
    static func rows(fromFile url: URL) -> [[String]] {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return rows(from: text)
    }

    static func rows(from text: String) -> [[String]] {
        let chars = Array(text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text)
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var quoted = false
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if quoted {
                if c == "\"" {
                    if i + 1 < chars.count, chars[i + 1] == "\"" {
                        field.append("\"")
                        i += 1
                    } else {
                        quoted = false
                    }
                } else {
                    field.append(c)
                }
            } else {
                switch c {
                case "\"":
                    quoted = true
                case ";":
                    row.append(field)
                    field = ""
                case "\n", "\r\n":
                    row.append(field)
                    rows.append(row)
                    row = []
                    field = ""
                case "\r":
                    break
                default:
                    field.append(c)
                }
            }
            i += 1
        }
        if !field.isEmpty || !row.isEmpty {
            row.append(field)
            rows.append(row)
        }
        return rows
    }
}
