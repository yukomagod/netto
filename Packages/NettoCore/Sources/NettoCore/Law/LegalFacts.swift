import Foundation

/// Источник правила: официальный документ или пересказ простым языком.
public struct SourceRef: Sendable, Equatable {
    public let title: String
    public let url: URL
    public let official: Bool

    public init(title: String, url: String, official: Bool) {
        self.title = title
        self.url = URL(string: url)!
        self.official = official
    }
}

public enum LegalTopic: String, CaseIterable, Sendable {
    case incomeTax
    case bituachLeumi
    case pension
    case minimumWage
    case travel
    case hours
    case night
    case restDays
    case holidays
    case havraa
    case sick
    case vacation
}

/// Правило или ставка, по которой считает приложение, с источниками.
public struct LegalFact: Identifiable, Sendable, Equatable {
    public let id: String
    public let topic: LegalTopic
    public let title: String
    public let value: String
    public let effective: String
    public let sources: [SourceRef]
    /// false — значение спорное или не подтверждено официальным источником.
    public let verified: Bool

    public init(id: String, topic: LegalTopic, title: String, value: String, effective: String,
                sources: [SourceRef], verified: Bool = true) {
        self.id = id
        self.topic = topic
        self.title = title
        self.value = value
        self.effective = effective
        self.sources = sources
        self.verified = verified
    }
}
