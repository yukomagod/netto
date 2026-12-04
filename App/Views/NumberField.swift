import SwiftUI

/// Поле для числа: значение меняется с каждой нажатой цифрой. У `TextField(value:format:)` число попадает
/// в привязку только по Return или при уходе из поля, а у цифровой клавиатуры Return нет — и «Сохранить»
/// мог сохранить старое число. Запятая и точка — обе разделитель дробной части.
struct NumberField: View {
    let placeholder: String
    @Binding var value: Decimal?
    /// Где число в поле: справа (в строке настроек) или по центру (крупное поле).
    var alignment: TextAlignment = .trailing
    @State private var text = ""
    @State private var loaded = false

    init(_ placeholder: String, value: Binding<Decimal?>, alignment: TextAlignment = .trailing) {
        self.placeholder = placeholder
        _value = value
        self.alignment = alignment
    }

    /// Для чисел без «пусто»: пока поле пустое, остаётся прежнее число.
    init(_ placeholder: String, value: Binding<Decimal>, alignment: TextAlignment = .trailing) {
        self.init(placeholder, value: Binding<Decimal?>(
            get: { value.wrappedValue },
            set: { if let number = $0 { value.wrappedValue = number } }), alignment: alignment)
    }

    var body: some View {
        TextField(placeholder, text: $text)
            .keyboardType(.decimalPad)
            .multilineTextAlignment(alignment)
            .onAppear {
                guard !loaded else { return }
                text = value.map(Self.text) ?? ""
                loaded = true
            }
            .onChange(of: text) { _, new in
                if loaded { value = Self.parse(new) }
            }
            .onChange(of: value) { _, new in
                // Число поменяли не здесь (например, загрузили, когда поле уже было на экране) — показать его.
                if new != Self.parse(text) { text = new.map(Self.text) ?? "" }
            }
    }

    /// «0,34», «0.34», «1 234,5» → число; пусто или не число — nil.
    nonisolated static func parse(_ text: String) -> Decimal? {
        let cleaned = text.filter { !$0.isWhitespace }.replacingOccurrences(of: ",", with: ".")
        guard !cleaned.isEmpty, cleaned.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == ".") }),
              cleaned.filter({ $0 == "." }).count <= 1, cleaned != "." else { return nil }
        return Decimal(string: cleaned, locale: Locale(identifier: "en_US_POSIX"))
    }

    /// Число для поля — с разделителем дробной части языка приложения («0,34»), как в остальных текстах Netto.
    /// Набирать можно и с точкой, и с запятой — что даёт клавиатура телефона.
    static func text(_ value: Decimal) -> String {
        NSDecimalNumber(decimal: value).stringValue
            .replacingOccurrences(of: ".", with: Fmt.locale.decimalSeparator ?? ",")
    }

    nonisolated static func rounded(_ value: Decimal, places: Int) -> Decimal {
        var input = value
        var result = Decimal()
        NSDecimalRound(&result, &input, places, .plain)
        return result
    }
}
