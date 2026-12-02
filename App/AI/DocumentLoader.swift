import UIKit
import UniformTypeIdentifiers

/// Файл из «Файлов» или «Открыть в Netto» → что прислать: PDF как есть, фото уменьшенным JPEG,
/// таблицу или текст — текстом (UTF-16 только с меткой BOM, UTF-8, иврит Windows-1255, кириллица Windows-1251, Latin-1).
/// Копии «Открыть в Netto» (Documents/Inbox) удаляются сразу после чтения: Netto их не хранит.
enum DocumentLoader {
    /// Иврит Windows-1255.
    static let hebrew = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(
        CFStringEncoding(CFStringEncodings.windowsHebrew.rawValue)))

    /// Папка, куда iOS кладёт копии файлов «Открыть в Netto».
    static var inbox: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Inbox", isDirectory: true)
    }

    /// Прочитать файл. Больше `maxBytes` — `.tooLarge` (размер проверяется до чтения в память);
    /// пустой файл или фото, которое не открывается, — `.unsupportedFile`.
    static func load(from url: URL, maxBytes: Int = ClaudeClient.maxBytes) throws -> DocumentPayload {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        if let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > maxBytes {
            throw ClaudeError.tooLarge
        }
        guard let data = try? Data(contentsOf: url) else { throw ClaudeError.unsupportedFile }
        guard data.count <= maxBytes else { throw ClaudeError.tooLarge }
        let type = UTType(filenameExtension: url.pathExtension.lowercased())
        if type?.conforms(to: .pdf) == true || data.starts(with: Array("%PDF".utf8)) {
            return .pdf(data)
        }
        if type?.conforms(to: .image) == true {
            guard let image = UIImage(data: data), let jpeg = ImagePrep.jpeg(image) else { throw ClaudeError.unsupportedFile }
            return .jpeg(jpeg)
        }
        guard let decoded = Self.text(data) else { throw ClaudeError.unsupportedFile }
        return .text(decoded)
    }

    static func payload(from url: URL) -> DocumentPayload? {
        try? load(from: url)
    }

    /// Файл из «Открыть в Netto»: прочитать, а копию в Inbox сразу удалить — и когда прочитался, и когда нет.
    static func takeIncoming(_ url: URL, inbox: URL = DocumentLoader.inbox) throws -> DocumentPayload {
        defer {
            if isInside(url, folder: inbox) {
                try? FileManager.default.removeItem(at: url)
            }
        }
        return try load(from: url)
    }

    /// Убрать оставшиеся копии из Inbox (от прошлых версий или недочитанные). Вызывается при уходе в фон:
    /// при запуске через «Открыть в Netto» файл лежит в Inbox ещё до того, как приложение его получит.
    static func purgeInbox(_ folder: URL = DocumentLoader.inbox) {
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else { return }
        for item in items {
            try? fm.removeItem(at: item)
        }
    }

    /// Файл лежит прямо в папке `folder` (пути сравниваются без ссылок: /var и /private/var — одно и то же).
    static func isInside(_ url: URL, folder: URL) -> Bool {
        url.deletingLastPathComponent().resolvingSymlinksInPath().path == folder.resolvingSymlinksInPath().path
    }

    static func text(_ data: Data) -> String? {
        // UTF-16 — только с меткой FF FE или FE FF: без неё любой файл «читается» как UTF-16 и получается мусор.
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]),
           let text = String(data: data, encoding: .utf16), !text.isEmpty {
            return text
        }
        if let text = String(data: data, encoding: .utf8), !text.isEmpty {
            return text
        }
        // Русские заглавные буквы в Windows-1255 становятся огласовками иврита (U+05B0–U+05C7) — тогда это Windows-1251.
        if let text = String(data: data, encoding: hebrew), !text.isEmpty,
           !text.unicodeScalars.contains(where: { (0x05B0...0x05C7).contains($0.value) }) {
            return text
        }
        for encoding in [String.Encoding.windowsCP1251, .isoLatin1] {
            if let text = String(data: data, encoding: encoding), !text.isEmpty {
                return text
            }
        }
        return nil
    }
}
