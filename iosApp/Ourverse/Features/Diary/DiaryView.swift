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
                        DiaryFilterBar(filter: d.filter, partnerName: model.state.partner?.displayName) {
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
