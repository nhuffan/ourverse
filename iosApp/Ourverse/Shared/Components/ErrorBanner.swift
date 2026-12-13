import SwiftUI
import Shared

struct ErrorBanner: View {
    let error: AppError
    let onDismiss: () -> Void
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.red)
            Text(ErrorText.message(error)).font(.callout)
            Spacer(minLength: 0)
            Button(action: onDismiss) { Image(systemName: "xmark").font(.caption.bold()) }
                .accessibilityLabel(Text("Đóng"))
        }
        .padding(12)
        .background(.red.opacity(0.12), in: .rect(cornerRadius: 14))
        .accessibilityElement(children: .combine)
    }
}
