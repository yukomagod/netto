import UIKit
import UniformTypeIdentifiers

/// Файл из «Файлов» или «Открыть в Netto» → что прислать: PDF как есть, фото уменьшенным JPEG,
/// таблицу или текст — текстом (UTF-8, UTF-16, иврит Windows-1255, кириллица Windows-1251).
enum DocumentLoader {
    static func payload(from url: URL) -> DocumentPayload? {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else { return nil }
        let type = UTType(filenameExtension: url.pathExtension.lowercased())
        if type?.conforms(to: .pdf) == true || data.starts(with: Array("%PDF".utf8)) {
            return .pdf(data)
        }
        if type?.conforms(to: .image) == true, let image = UIImage(data: data) {
            return ImagePrep.jpeg(image).map(DocumentPayload.jpeg)
        }
        return text(data).map(DocumentPayload.text)
    }

    static func text(_ data: Data) -> String? {
        let hebrew = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(
            CFStringEncoding(CFStringEncodings.windowsHebrew.rawValue)))
        for encoding in [String.Encoding.utf8, .utf16, hebrew, .windowsCP1251, .isoLatin1] {
            if let text = String(data: data, encoding: encoding), !text.isEmpty {
                return text
            }
        }
        return nil
    }
}
