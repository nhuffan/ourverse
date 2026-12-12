import Shared
import SwiftUI

/// Entry detail: photos, text, and edit/delete for the author only (DIA-02).
struct DiaryDetailView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    let entryId: String
    @State private var editor: EditorTarget?
    @State private var confirmDelete = false

    var body: some View {
        let d = model.diary
        Group {
            if let entry = d.entry(id: entryId) {
                content(entry, mine: d.isMine(entry: entry))
            } else {
                ContentUnavailableView("Kỷ niệm không còn", systemImage: "book.closed",
                                       description: Text("Kỷ niệm này đã bị xoá hoặc không còn truy cập được."))
            }
        }
        .background(Theme.background(scheme))
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editor) { DiaryEditorView(draftId: $0.id) }
    }

    private func content(_ entry: DiaryEntry, mine: Bool) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if !entry.media.isEmpty {
                    TabView {
                        ForEach(entry.media, id: \.id) { media in
                            RemoteImage(path: media.path)
                                .scaledToFit()
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .clipped()
                        }
                    }
                    .tabViewStyle(.page(indexDisplayMode: entry.media.count > 1 ? .always : .never))
                    .frame(height: 360)
                    .clipShape(.rect(cornerRadius: 22))
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text(DisplayDate.short(entry.memoryDateIso)).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent)
                    if let title = entry.title, !title.isEmpty {
                        Text(title).font(.title2.bold())
                    }
                    Text(mine ? String(localized: "Bạn viết")
                         : String(localized: "\(model.state.partner?.displayName ?? String(localized: "Người ấy")) viết"))
                        .font(.caption).foregroundStyle(.secondary)
                    if !entry.content.isEmpty {
                        Text(entry.content).font(.body).textSelection(.enabled).padding(.top, 4)
                    }
                    HeartRow(entry: entry, mine: mine)
                        .padding(.top, 8)
                }
            }
            // Full width even for short text-only entries, so the background fills the screen.
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
        }
        .toolbar {
            if mine {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button("Sửa", systemImage: "pencil") {
                            if let id = model.editEntry(entry.id) { editor = EditorTarget(id: id) }
                        }
                        Button("Xoá", systemImage: "trash", role: .destructive) { confirmDelete = true }
                    } label: {
                        Image(systemName: "ellipsis")
                    }
                    .accessibilityLabel(Text("Tuỳ chọn"))
                }
            }
        }
        .confirmationDialog("Xoá kỷ niệm này?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Xoá kỷ niệm", role: .destructive) {
                model.deleteEntry(entry.id)
                dismiss()
            }
        } message: {
            Text("Kỷ niệm và ảnh sẽ biến mất với cả hai bạn. Bản đã tải về máy khác có thể vẫn còn.")
        }
    }
}

/// Partner's entry: a heart toggle. Own entry: shows whether the partner left a heart (P1, D-012).
private struct HeartRow: View {
    @Environment(AppModel.self) private var model
    let entry: DiaryEntry
    let mine: Bool

    var body: some View {
        let hearted = !entry.reactedBy.isEmpty
        if mine {
            if hearted {
                Label {
                    Text("\(model.state.partner?.displayName ?? String(localized: "Người ấy")) đã thả tim")
                } icon: {
                    Image(systemName: "heart.fill").foregroundStyle(Theme.accent)
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
            }
        } else {
            Button {
                model.toggleHeart(entry.id)
            } label: {
                Label(hearted ? "Đã thả tim" : "Thả tim", systemImage: hearted ? "heart.fill" : "heart")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(hearted ? Theme.accent : .primary)
                    .contentTransition(.symbolEffect(.replace))
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .glassCapsule()
            }
            .buttonStyle(.plain)
            .sensoryFeedback(.impact(weight: .light), trigger: hearted)
            .accessibilityAddTraits(hearted ? .isSelected : [])
            .accessibilityIdentifier("diary.heart")
        }
    }
}
