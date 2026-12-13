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
