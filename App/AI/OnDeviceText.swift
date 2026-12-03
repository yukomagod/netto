import NettoCore
import PDFKit
import UIKit
import Vision

/// Текст документа без сети и без Claude: текстовый слой PDF или распознавание на телефоне. Распознаются цифры
/// и латиница — для отчёта часов этого хватает: в нём важны даты и время.
enum OnDeviceText {
    /// Текстовый слой PDF; nil — его нет (скан или фото внутри PDF).
    static func pdfText(_ data: Data) -> String? {
        guard let text = PDFDocument(data: data)?.string?.trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty else { return nil }
        return text
    }

    /// Скан PDF: страницы картинками (до `maxPages`), по очереди.
    static func recognize(pdf data: Data, maxPages: Int = 10) async -> String {
        guard let document = PDFDocument(data: data) else { return "" }
        var parts: [String] = []
        for index in 0..<min(document.pageCount, maxPages) {
            guard let page = document.page(at: index) else { continue }
            let bounds = page.bounds(for: .mediaBox)
            let image = page.thumbnail(of: CGSize(width: bounds.width * 2, height: bounds.height * 2), for: .mediaBox)
            if let picture = image.cgImage {
                parts.append(await recognize(picture))
            }
        }
        return parts.joined(separator: "\n")
    }

    static func recognize(jpeg data: Data) async -> String {
        guard let picture = UIImage(data: data)?.cgImage else { return "" }
        return await recognize(picture)
    }

    /// Распознать картинку: строки сверху вниз, слова в строке слева направо.
    static func recognize(_ picture: CGImage) async -> String {
        await Task.detached(priority: .userInitiated) {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = false
            try? VNImageRequestHandler(cgImage: picture).perform([request])
            return lines(request.results ?? [])
        }.value
    }

    /// Слова, чьи середины по высоте близко, — одна строка.
    static func lines(_ observations: [VNRecognizedTextObservation]) -> String {
        let words = observations
            .compactMap { item -> (text: String, box: CGRect)? in
                guard let text = item.topCandidates(1).first?.string else { return nil }
                return (text, item.boundingBox)
            }
            .sorted { $0.box.midY > $1.box.midY }
        var rows: [[(text: String, box: CGRect)]] = []
        for word in words {
            if let last = rows.last?.last,
               abs(last.box.midY - word.box.midY) < max(last.box.height, word.box.height) * 0.5 {
                rows[rows.count - 1].append(word)
            } else {
                rows.append([word])
            }
        }
        return rows.map { row in row.sorted { $0.box.minX < $1.box.minX }.map(\.text).joined(separator: " ") }
            .joined(separator: "\n")
    }
}

/// Смены из отчёта часов. Таблица (CSV) и PDF с текстом — на телефоне; иначе — Claude по ключу, а без ключа —
/// распознавание текста на телефоне.
enum ReportReader {
    /// Разобрать без Claude. `recognize` — распознавать сканы и фото на телефоне (когда ключа нет).
    static func local(_ payload: DocumentPayload, monthFirst: Bool, recognize: Bool) async -> [ImportedShift] {
        switch payload {
        case let .text(text):
            return ShiftTableParser.parse(text, monthFirst: monthFirst)
        case let .pdf(data):
            if let layer = OnDeviceText.pdfText(data) {
                let found = parse(layer, monthFirst: monthFirst)
                if !found.isEmpty { return found }
            }
            return recognize ? parse(await OnDeviceText.recognize(pdf: data), monthFirst: monthFirst) : []
        case let .jpeg(data):
            return recognize ? parse(await OnDeviceText.recognize(jpeg: data), monthFirst: monthFirst) : []
        }
    }

    /// Текст PDF и распознанные фото: таблица на иврите читается справа налево — «выход» мог стать раньше «входа».
    private static func parse(_ text: String, monthFirst: Bool) -> [ImportedShift] {
        ShiftTableParser.parse(text, monthFirst: monthFirst).map { $0.likelyOrder() }
    }
}
