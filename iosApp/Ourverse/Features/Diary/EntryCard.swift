import Shared
import SwiftUI

struct EntryCard: View {
    @Environment(AppModel.self) private var model
    let entry: DiaryEntry
    let mine: Bool
    let partnerName: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let first = entry.media.first {
                RemoteImage(path: first.path)
                    .frame(height: 200)
                    .frame(maxWidth: .infinity)
                    .clipped()
                    .overlay(alignment: .bottomTrailing) {
                        if entry.media.count > 1 {
                            Label("\(entry.media.count)", systemImage: "photo.on.rectangle")
                                .font(.caption.bold()).padding(.horizontal, 10).padding(.vertical, 5)
                                .glassCapsule().padding(10)
                        }
                    }
            }
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(DisplayDate.short(entry.memoryDateIso)).font(.caption.weight(.semibold)).foregroundStyle(Theme.accent)
                    Spacer()
                    if !entry.reactedBy.isEmpty {
                        Image(systemName: "heart.fill").font(.caption).foregroundStyle(Theme.accent)
                            .accessibilityLabel(Text("Được thả tim"))
                    }
                    Text(mine ? String(localized: "Bạn") : (partnerName ?? String(localized: "Người ấy"))).font(.caption).foregroundStyle(.secondary)
                }
                if let title = entry.title, !title.isEmpty {
                    Text(title).font(.headline)
                }
                if !entry.content.isEmpty {
                    Text(entry.content).font(.callout).lineLimit(3).foregroundStyle(.primary.opacity(0.85))
                }
            }
            .padding(14)
        }
        .background(.regularMaterial, in: .rect(cornerRadius: 22))
        .clipShape(.rect(cornerRadius: 22))
        .accessibilityElement(children: .combine)
    }
}
