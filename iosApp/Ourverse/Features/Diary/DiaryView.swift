import Shared
import SwiftUI

/// DIA-01/03: shared timeline (newest memory first) with drafts, pull-to-refresh and paging.
struct DiaryView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    @State private var editor: EditorTarget?

    var body: some View {
        let d = model.diary
        NavigationStack {
            ScrollView {
                // Conditional sections live in a plain VStack; only the entry rows are lazy. Mixing
                // conditional content and ForEach inside one LazyVStack left stale rows on screen after
                // a draft turned into an entry (iOS 26).
                VStack(spacing: 14) {
                    if let error = d.error {
                        ErrorBanner(error: error) { model.dismissDiaryError() }
                    }
                    if !d.drafts.isEmpty {
                        SectionTitle(text: "Bản nháp")
                        ForEach(d.drafts, id: \.id) { draft in
                            Button { editor = EditorTarget(id: draft.id) } label: { DraftRow(draft: draft) }
                                .buttonStyle(.plain)
                        }
                        SectionTitle(text: "Kỷ niệm")
                    }
                    if d.loading && d.entries.isEmpty {
                        ProgressView().padding(.top, 80)
                    } else if d.entries.isEmpty {
                        EmptyDiary { startNew() }
                    } else {
                        FilterBar(filter: d.filter, partnerName: model.state.partner?.displayName) {
                            model.setDiaryFilter($0)
                        }
                        let visible = d.visibleEntries
                        if visible.isEmpty && !d.loadingMore {
                            NoMatches { model.setDiaryFilter(DiaryFilter(author: .all, withPhotos: false, hearted: false)) }
                        }
                        LazyVStack(spacing: 14) {
                            ForEach(visible, id: \.id) { entry in
                                NavigationLink(value: entry.id) {
                                    EntryCard(entry: entry, mine: d.isMine(entry: entry), partnerName: model.state.partner?.displayName)
                                }
                                .buttonStyle(.plain)
                                .onAppear { if entry.id == visible.last?.id { model.loadMoreDiary() } }
                            }
                        }
                        if d.loadingMore { ProgressView().padding() }
                    }
                    if d.stale {
                        Label("Đang hiển thị dữ liệu đã lưu", systemImage: "icloud.slash")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .refreshable { model.refreshDiary() }
            .background(Theme.background(scheme))
            .navigationTitle("Nhật ký")
            .navigationDestination(for: String.self) { DiaryDetailView(entryId: $0) }
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button("Viết kỷ niệm", systemImage: "square.and.pencil") { startNew() }
                }
            }
            .sheet(item: $editor) { DiaryEditorView(draftId: $0.id) }
        }
    }

    private func startNew() {
        if let id = model.newDraft() { editor = EditorTarget(id: id) }
    }
}

struct EditorTarget: Identifiable, Hashable {
    let id: String
}

private struct SectionTitle: View {
    let text: LocalizedStringKey
    var body: some View {
        Text(text).font(.headline).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 4)
    }
}

private struct EmptyDiary: View {
    let onStart: () -> Void
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "book.closed").font(.system(size: 44)).foregroundStyle(Theme.accent)
            Text("Chưa có kỷ niệm nào").font(.title3.bold())
            Text("Lưu lại một khoảnh khắc của hai bạn: vài dòng chữ, vài tấm ảnh.")
                .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
            PrimaryButton(title: "Viết kỷ niệm đầu tiên", action: onStart).padding(.top, 8)
        }
        .padding(.top, 60).padding(.horizontal, 24)
    }
}

/// P1 filters (D-013): who wrote it, with photos, with a heart. Author chips are mutually exclusive.
private struct FilterBar: View {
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

private struct NoMatches: View {
    let onClear: () -> Void
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "line.3.horizontal.decrease.circle").font(.system(size: 36)).foregroundStyle(.secondary)
            Text("Không có kỷ niệm nào khớp bộ lọc").font(.headline).multilineTextAlignment(.center)
            Button("Bỏ lọc", action: onClear).buttonStyle(.bordered).tint(Theme.accent)
                .accessibilityIdentifier("diary.filter.clear")
        }
        .padding(.top, 40).padding(.horizontal, 24)
    }
}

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

private struct DraftRow: View {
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

/// Private photo shown through a short-lived signed URL (requested on appear, refreshed before expiry).
struct RemoteImage: View {
    @Environment(AppModel.self) private var model
    let path: String

    var body: some View {
        Group {
            if let raw = model.diary.mediaUrls[path], let url = URL(string: raw) {
                AsyncImage(url: url, transaction: Transaction(animation: .easeOut(duration: 0.2))) { phase in
                    switch phase {
                    case .success(let image): image.resizable().scaledToFill()
                    case .failure: placeholder(systemImage: "photo.badge.exclamationmark")
                    default: placeholder(systemImage: nil)
                    }
                }
            } else {
                placeholder(systemImage: nil)
            }
        }
        .onAppear { model.requestMedia([path]) }
        .accessibilityLabel(Text("Ảnh kỷ niệm"))
    }

    private func placeholder(systemImage: String?) -> some View {
        ZStack {
            Rectangle().fill(.secondary.opacity(0.15))
            if let systemImage { Image(systemName: systemImage).foregroundStyle(.secondary) } else { ProgressView() }
        }
    }
}
