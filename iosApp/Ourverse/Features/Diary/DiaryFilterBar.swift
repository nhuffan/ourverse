import Shared
import SwiftUI

/// P1 filters (D-013): who wrote it, with photos, with a heart. Author chips are mutually exclusive.
struct DiaryFilterBar: View {
    let filter: DiaryFilter
    let partnerName: String?
    let onChange: (DiaryFilter) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Chip(title: String(localized: "Của bạn"), systemImage: "person", on: filter.author == .mine, id: "mine") {
                    set(author: filter.author == .mine ? .all : .mine)
                }
                Chip(title: String(localized: "Của \(partnerName ?? String(localized: "Người ấy"))"), systemImage: "person.2",
                     on: filter.author == .partner, id: "partner") {
                    set(author: filter.author == .partner ? .all : .partner)
                }
                Chip(title: String(localized: "Có ảnh"), systemImage: "photo", on: filter.withPhotos, id: "photos") {
                    onChange(DiaryFilter(author: filter.author, withPhotos: !filter.withPhotos, hearted: filter.hearted))
                }
                Chip(title: String(localized: "Có tim"), systemImage: "heart", on: filter.hearted, id: "hearted") {
                    onChange(DiaryFilter(author: filter.author, withPhotos: filter.withPhotos, hearted: !filter.hearted))
                }
            }
            .padding(.vertical, 2)
        }
        .scrollClipDisabled()
    }

    private func set(author: DiaryAuthorFilter) {
        onChange(DiaryFilter(author: author, withPhotos: filter.withPhotos, hearted: filter.hearted))
    }

    private struct Chip: View {
        let title: String
        let systemImage: String
        let on: Bool
        let id: String
        let action: () -> Void

        var body: some View {
            Button(action: action) {
                Label(title, systemImage: on ? "checkmark" : systemImage)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .foregroundStyle(on ? Color.white : Color.primary)
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background {
                        if on { Capsule().fill(Theme.accent) }
                    }
                    .modifier(GlassUnlessOn(on: on))
            }
            .buttonStyle(.plain)
            .sensoryFeedback(.selection, trigger: on)
            .accessibilityAddTraits(on ? .isSelected : [])
            .accessibilityIdentifier("diary.filter.\(id)")
        }
    }

    private struct GlassUnlessOn: ViewModifier {
        let on: Bool
        func body(content: Content) -> some View {
            if on { content } else { content.glassCapsule() }
        }
    }
}
