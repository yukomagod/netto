import SwiftUI

/// Подпись кнопки во всю ширину: значок и текст вместе, ровно по центру (справа налево — зеркально).
/// `Label` в такой кнопке оставлял место под значок, но значок не рисовался, и текст уезжал вправо.
struct ButtonLabel: View {
    let title: String
    let systemImage: String

    init(_ title: String, systemImage: String) {
        self.title = title
        self.systemImage = systemImage
    }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: systemImage)
            Text(title)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
    }
}
