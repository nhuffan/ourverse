import Shared
import SwiftUI

/// Home summary of today's question (spec §3).
struct TodayQuestionCard: View {
    @Environment(AppModel.self) private var model
    let onOpen: () -> Void
    var body: some View {
        Button(action: onOpen) {
            HStack(spacing: 12) {
                Image(systemName: "questionmark.bubble.fill").font(.title3).foregroundStyle(Theme.accent).frame(width: 36)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Câu hỏi hôm nay").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    if let q = model.questions.today {
                        Text(model.questions.prompt(question: q)).font(.subheadline.weight(.semibold)).lineLimit(2)
                        StatusChip(status: q.status, partner: model.state.partner?.displayName ?? String(localized: "Người ấy"))
                    } else {
                        Text("Mở để xem câu hỏi của hai bạn").font(.subheadline.weight(.semibold))
                    }
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.regularMaterial, in: .rect(cornerRadius: 22))
        }
        .buttonStyle(.plain)
    }
}
