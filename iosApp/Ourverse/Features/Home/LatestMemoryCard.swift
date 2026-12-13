import Shared
import SwiftUI

/// Home summary (spec §3): latest shared diary entry, or a nudge to write the first one.
struct LatestMemoryCard: View {
    let entry: DiaryEntry?
    let onOpen: () -> Void
    var body: some View {
        Button(action: onOpen) {
            HStack(spacing: 12) {
                Image(systemName: "book.closed.fill").font(.title3).foregroundStyle(Theme.accent).frame(width: 36)
                VStack(alignment: .leading, spacing: 3) {
                    Text(entry == nil ? "Nhật ký chung" : "Kỷ niệm gần nhất").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    if let entry {
                        Text(Self.headline(entry)).font(.subheadline.weight(.semibold)).lineLimit(2)
                        Text(DisplayDate.short(entry.memoryDateIso)).font(.caption).foregroundStyle(.secondary)
                    } else {
                        Text("Viết kỷ niệm đầu tiên của hai bạn").font(.subheadline.weight(.semibold))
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

    static func headline(_ e: DiaryEntry) -> String {
        if let t = e.title, !t.isEmpty { return t }
        if !e.content.isEmpty { return e.content }
        return String(localized: "\(e.media.count) ảnh")
    }
}
