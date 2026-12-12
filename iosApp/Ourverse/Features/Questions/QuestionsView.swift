import Shared
import SwiftUI

/// Q-01/02/03: today's question for both partners, private until both answered, then revealed and
/// locked; earlier days stay in history and missed ones can still be answered.
struct QuestionsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let q = model.questions
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    if let error = q.error {
                        ErrorBanner(error: error) { model.dismissQuestionError() }
                    }
                    if let today = q.today {
                        QuestionCard(question: today, highlight: true)
                    } else if q.loading || q.refreshing {
                        ProgressView().padding(.top, 80)
                    } else {
                        ContentUnavailableView("Chưa tải được câu hỏi", systemImage: "questionmark.bubble",
                                               description: Text("Kéo xuống để thử lại."))
                    }
                    let history = q.history
                    if !history.isEmpty {
                        Text("Những ngày trước").font(.headline)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8)
                        LazyVStack(spacing: 10) {
                            ForEach(history, id: \.id) { day in
                                NavigationLink(value: day.id) { HistoryRow(question: day) }
                                    .buttonStyle(.plain)
                                    .onAppear { if day.id == history.last?.id { model.loadMoreQuestions() } }
                            }
                        }
                        if q.loadingMore { ProgressView().padding() }
                    }
                    if q.stale {
                        Label("Đang hiển thị dữ liệu đã lưu", systemImage: "icloud.slash")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .refreshable { model.refreshQuestions() }
            .background(Theme.background(scheme))
            .navigationTitle("Câu hỏi")
            .navigationDestination(for: String.self) { QuestionDetailView(questionId: $0) }
        }
    }
}

struct QuestionDetailView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    let questionId: String

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                if let error = model.questions.error {
                    ErrorBanner(error: error) { model.dismissQuestionError() }
                }
                if let day = model.questions.day(id: questionId) {
                    QuestionCard(question: day, highlight: false)
                } else {
                    ContentUnavailableView("Không tìm thấy câu hỏi", systemImage: "questionmark.bubble")
                }
            }
            .padding(16)
        }
        .background(Theme.background(scheme))
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Prompt + answer area. The partner's answer exists on the client only after reveal (server rule).
private struct QuestionCard: View {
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

struct StatusChip: View {
    let status: QuestionStatus
    let partner: String
    var body: some View {
        Text(label)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 9).padding(.vertical, 4)
            .background(color.opacity(0.16), in: Capsule())
            .foregroundStyle(color)
    }

    private var label: String {
        switch status {
        case .revealed: return String(localized: "Đã mở")
        case .waitingpartner: return String(localized: "Chờ \(partner)")
        case .partneranswered: return String(localized: "\(partner) đã trả lời")
        default: return String(localized: "Chưa trả lời")
        }
    }

    private var color: Color {
        switch status {
        case .revealed: return .green
        case .partneranswered: return Theme.accent
        default: return .secondary
        }
    }
}

private struct HistoryRow: View {
    @Environment(AppModel.self) private var model
    let question: DailyQuestion
    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(DisplayDate.short(question.localDateIso)).font(.caption).foregroundStyle(.secondary)
                Text(model.questions.prompt(question: question)).font(.subheadline.weight(.semibold)).lineLimit(2)
                StatusChip(status: question.status, partner: model.state.partner?.displayName ?? String(localized: "Người ấy"))
            }
            Spacer()
            Image(systemName: "chevron.right").foregroundStyle(.tertiary)
        }
        .padding(14)
        .background(.regularMaterial, in: .rect(cornerRadius: 18))
    }
}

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
