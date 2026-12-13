import Shared
import SwiftUI

/// Prompt + answer area. The partner's answer exists on the client only after reveal (server rule).
struct QuestionCard: View {
    @Environment(AppModel.self) private var model
    let question: DailyQuestion
    let highlight: Bool
    @State private var text = ""
    @State private var editing = false

    var body: some View {
        let partner = model.state.partner?.displayName ?? String(localized: "Người ấy")
        let submitting = model.questions.isSubmitting(id: question.id)
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(highlight ? String(localized: "Câu hỏi hôm nay") : DisplayDate.short(question.localDateIso))
                    .font(.caption.weight(.semibold)).foregroundStyle(Theme.accent)
                Spacer()
                StatusChip(status: question.status, partner: partner)
            }
            Text(model.questions.prompt(question: question))
                .font(.title3.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)

            if question.revealed {
                AnswerBubble(author: String(localized: "Bạn"), text: question.myAnswer?.body ?? "", tint: Theme.partnerA)
                AnswerBubble(author: partner, text: question.partnerAnswer?.body ?? "", tint: Theme.partnerB)
                Label("Đã mở và khoá", systemImage: "lock.fill").font(.caption).foregroundStyle(.secondary)
            } else if let mine = question.myAnswer, !editing {
                AnswerBubble(author: String(localized: "Bạn"), text: mine.body, tint: Theme.partnerA)
                Text("Câu trả lời của \(partner) sẽ hiện khi người ấy trả lời. Bạn vẫn có thể sửa đến lúc đó.")
                    .font(.footnote).foregroundStyle(.secondary)
                SecondaryButton(title: "Sửa câu trả lời", systemImage: "pencil") {
                    text = mine.body
                    editing = true
                }
            } else {
                if question.partnerAnswered {
                    Label("\(partner) đã trả lời. Trả lời để cùng xem nhé.", systemImage: "envelope.badge")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                editor
                PrimaryButton(title: question.myAnswer == nil ? "Gửi câu trả lời" : "Lưu",
                              systemImage: "paperplane.fill",
                              busy: submitting,
                              disabled: text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                  || text.count > Int(QuestionRules.shared.MAX_ANSWER)) {
                    model.submitAnswer(question.id, text)
                }
                if editing {
                    Button("Huỷ") { editing = false }.font(.callout).frame(maxWidth: .infinity)
                }
            }
        }
        .padding(18)
        .background(.regularMaterial, in: .rect(cornerRadius: 24))
        // A saved answer (new version) or a reveal ends editing.
        .onChange(of: question.myAnswer?.version) { _, _ in editing = false }
        .onChange(of: question.revealed) { _, _ in editing = false }
    }

    private var editor: some View {
        VStack(alignment: .trailing, spacing: 4) {
            TextField("Câu trả lời của bạn…", text: $text, axis: .vertical)
                .lineLimit(4...10)
                .padding(12)
                .background(.background.opacity(0.55), in: .rect(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(.primary.opacity(0.12)))
            Text(verbatim: "\(text.count)/\(Int(QuestionRules.shared.MAX_ANSWER))")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(text.count > Int(QuestionRules.shared.MAX_ANSWER) ? .red : .secondary)
        }
    }
}

private struct AnswerBubble: View {
    let author: String
    let text: String
    let tint: Color
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(author).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            Text(text).font(.body).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tint.opacity(0.18), in: .rect(cornerRadius: 16))
        .accessibilityElement(children: .combine)
    }
}
