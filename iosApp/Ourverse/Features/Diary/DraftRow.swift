import Shared
import SwiftUI

struct DraftRow: View {
    let draft: DiaryDraft
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon).foregroundStyle(tint).frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(preview).font(.subheadline.weight(.semibold)).lineLimit(1)
                Text(statusText).font(.caption).foregroundStyle(tint)
            }
            Spacer()
            if draft.status == .publishing { ProgressView() } else { Image(systemName: "chevron.right").foregroundStyle(.tertiary) }
        }
        .padding(14)
        .background(.regularMaterial, in: .rect(cornerRadius: 18))
    }

    private var preview: String {
        let title = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !title.isEmpty { return title }
        let body = draft.content.trimmingCharacters(in: .whitespacesAndNewlines)
        if !body.isEmpty { return body }
        return draft.photos.isEmpty ? String(localized: "Bản nháp trống") : String(localized: "\(draft.photos.count) ảnh")
    }

    private var statusText: LocalizedStringKey {
        switch draft.status {
        case .publishing: return "Đang đăng…"
        case .failed: return draft.error.map { ErrorText.message($0) } ?? "Chưa đăng được"
        case .conflict: return "Có thay đổi mới ở máy khác"
        default: return draft.isEdit ? "Đang sửa" : "Chưa đăng"
        }
    }

    private var icon: String {
        switch draft.status {
        case .failed: return "exclamationmark.triangle.fill"
        case .conflict: return "arrow.triangle.2.circlepath"
        case .publishing: return "icloud.and.arrow.up"
        default: return "doc.text"
        }
    }

    private var tint: Color {
        switch draft.status {
        case .failed, .conflict: return .orange
        default: return .secondary
        }
    }
}
