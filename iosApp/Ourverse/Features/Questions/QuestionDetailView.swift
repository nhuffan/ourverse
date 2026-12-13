import Shared
import SwiftUI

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
