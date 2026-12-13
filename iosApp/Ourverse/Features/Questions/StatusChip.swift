import Shared
import SwiftUI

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
