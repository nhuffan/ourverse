import PhotosUI
import Shared
import SwiftUI

/// Draft editor (DIA-01/02/03). Every change is saved to the local draft, so closing the sheet or
/// killing the app keeps it. Publishing runs in the shared pipeline; the sheet closes when it succeeds.
struct DiaryEditorView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let draftId: String

    @State private var title = ""
    @State private var content = ""
    @State private var date = Date()
    @State private var loaded = false
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var processing = 0
    @State private var photoError = false
    @State private var confirmDiscard = false
    @State private var wasPublishing = false

    private static let utc = TimeZone(identifier: "UTC")!

    var body: some View {
        let draft = model.diary.draft(id: draftId)
        NavigationStack {
            Form {
                if let draft {
                    statusSection(draft)
                    Section {
                        TextField("Tiêu đề (không bắt buộc)", text: $title, axis: .vertical)
                            .font(.headline)
                        ZStack(alignment: .topLeading) {
                            if content.isEmpty {
                                Text("Hôm nay hai bạn đã…").foregroundStyle(.tertiary).padding(.top, 8).padding(.leading, 4)
                            }
                            TextEditor(text: $content).frame(minHeight: 160)
                        }
                        DatePicker("Ngày kỷ niệm", selection: $date, in: ...maxDate, displayedComponents: .date)
                            .environment(\.timeZone, Self.utc)
                    } footer: {
                        HStack {
                            Text(verbatim: "\(title.count)/120").foregroundStyle(title.count > 120 ? .red : .secondary)
                            Spacer()
                            Text(verbatim: "\(content.count)/5000").foregroundStyle(content.count > 5000 ? .red : .secondary)
                        }
                        .font(.caption.monospacedDigit())
                    }
                    photosSection(draft)
                    Section {
                        Button("Xoá bản nháp", role: .destructive) { confirmDiscard = true }
                            .disabled(draft.status == .publishing)
                    } footer: {
                        Text("Bản nháp chỉ lưu trên máy này cho tới khi bạn đăng.")
                    }
                } else {
                    ProgressView()
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .disabled(draft?.status == .publishing)
            .navigationTitle(draft?.isEdit == true ? "Sửa kỷ niệm" : "Kỷ niệm mới")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { commitTyping(); save(); dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if draft?.status == .publishing {
                        ProgressView()
                    } else {
                        Button(draft?.isEdit == true ? "Lưu" : "Đăng") { commitTyping(); save(); model.publish(draftId) }
                            .disabled(processing > 0)
                    }
                }
            }
            .confirmationDialog("Xoá bản nháp?", isPresented: $confirmDiscard, titleVisibility: .visible) {
                Button("Xoá bản nháp", role: .destructive) { model.discardDraft(draftId); dismiss() }
            }
            .alert("Không xử lý được ảnh", isPresented: $photoError) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Hãy thử một ảnh khác (JPEG, PNG hoặc HEIC).")
            }
        }
        .interactiveDismissDisabled(draft?.status == .publishing)
        .onAppear(perform: load)
        .onDisappear(perform: save)
        // Debounced autosave while typing.
        .task(id: "\(title)\u{1}\(content)\u{1}\(date.timeIntervalSince1970)") {
            guard loaded else { return }
            try? await Task.sleep(for: .milliseconds(400))
            if !Task.isCancelled { save() }
        }
        .onChange(of: pickerItems) { _, items in importPhotos(items) }
        .onChange(of: draft != nil) { _, present in if present { load() } }
        .onChange(of: draft?.status) { _, status in
            if status == .publishing { wasPublishing = true }
        }
        .onChange(of: draft == nil) { _, gone in
            // Published (or discarded elsewhere): the draft disappeared from the shared state.
            // Dismiss on the next turn: dismissing inside this update pass made SwiftUI drop the
            // parent timeline's invalidation, leaving it showing the stale "publishing" row.
            if gone && wasPublishing { Task { @MainActor in dismiss() } }
        }
    }

    // MARK: Sections

    @ViewBuilder
    private func statusSection(_ draft: DiaryDraft) -> some View {
        switch draft.status {
        case .failed:
            Section {
                Label {
                    Text(draft.error.map { ErrorText.message($0) } ?? "Chưa đăng được. Hãy thử lại.")
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                }
                if draft.error?.code == .network || draft.error?.code == .unknown {
                    Button("Thử lại") { model.publish(draftId) }
                }
            }
        case .conflict:
            Section {
                Text("Kỷ niệm này vừa được sửa ở máy khác. Bản nháp của bạn vẫn được giữ nguyên.")
                Button("Giữ bản của tôi") { model.resolveConflict(draftId, keepMine: true) }
                Button("Tải bản mới, bỏ thay đổi", role: .destructive) {
                    model.resolveConflict(draftId, keepMine: false)
                    dismiss()
                }
            }
        case .publishing:
            Section { Label("Đang đăng…", systemImage: "icloud.and.arrow.up") }
        default:
            EmptyView()
        }
    }

    private func photosSection(_ draft: DiaryDraft) -> some View {
        Section {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                ForEach(draft.photos, id: \.key) { photo in
                    DraftPhotoTile(photo: photo, directory: model.draftDirectory) {
                        model.removePhoto(draftId, key: photo.key)
                    }
                }
                ForEach(0..<processing, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: 12).fill(.secondary.opacity(0.15))
                        .aspectRatio(1, contentMode: .fit).overlay(ProgressView())
                }
                if draft.photos.count + processing < 9 {
                    PhotosPicker(selection: $pickerItems,
                                 maxSelectionCount: 9 - draft.photos.count - processing,
                                 matching: .images) {
                        RoundedRectangle(cornerRadius: 12)
                            .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [5]))
                            .foregroundStyle(.secondary)
                            .aspectRatio(1, contentMode: .fit)
                            .overlay(Label("Thêm ảnh", systemImage: "plus").labelStyle(.iconOnly).font(.title2))
                    }
                    .accessibilityLabel(Text("Thêm ảnh"))
                }
            }
            .padding(.vertical, 4)
        } header: {
            Text("Ảnh (\(draft.photos.count)/9)")
        } footer: {
            Text("Ảnh được thu nhỏ và xoá thông tin vị trí trước khi tải lên. Chỉ hai bạn xem được.")
        }
    }

    // MARK: Draft state

    private var maxDate: Date {
        DisplayDate.date(model.diary.todayIso) ?? .now
    }

    private func load() {
        guard !loaded, let draft = model.diary.draft(id: draftId) else { return }
        title = draft.title
        content = draft.content
        date = DisplayDate.date(draft.memoryDateIso) ?? .now
        loaded = true
    }

    /// Vietnamese (Telex/VNI) and other IME keyboards hold the word being composed as marked text,
    /// which is not in the binding yet. Ending editing commits it before we read title/content.
    private func commitTyping() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    private func save() {
        guard loaded, let draft = model.diary.draft(id: draftId), draft.status != .publishing else { return }
        let iso = DisplayDate.isoString(date, in: Self.utc)
        if draft.title == title && draft.content == content && draft.memoryDateIso == iso { return }
        model.updateDraft(draftId, title: title, content: content, memoryDate: iso)
    }

    private func importPhotos(_ items: [PhotosPickerItem]) {
        guard !items.isEmpty else { return }
        pickerItems = []
        processing += items.count
        let directory = model.draftDirectory
        Task {
            var done: [ProcessedPhoto] = []
            var failed = false
            for item in items {
                do {
                    guard let data = try await item.loadTransferable(type: Data.self) else { throw PhotoProcessor.Failure.unreadable }
                    let photo = try await Task.detached(priority: .userInitiated) {
                        try PhotoProcessor.process(data, into: directory)
                    }.value
                    done.append(photo)
                } catch {
                    failed = true
                }
                processing -= 1
            }
            model.addPhotos(draftId, done.map(\.local))
            if failed { photoError = true }
        }
    }
}

private struct DraftPhotoTile: View {
    let photo: DraftPhoto
    let directory: URL
    let onRemove: () -> Void

    var body: some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let name = photo.fileName, let image = UIImage(contentsOfFile: directory.appendingPathComponent(name).path) {
                    Image(uiImage: image).resizable().scaledToFill()
                } else if let path = photo.path {
                    RemoteImage(path: path)
                }
            }
            .clipShape(.rect(cornerRadius: 12))
            .overlay(alignment: .topTrailing) {
                Button(action: onRemove) {
                    Image(systemName: "xmark.circle.fill")
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, .black.opacity(0.55))
                        .font(.title3)
                }
                .buttonStyle(.plain)
                .padding(4)
                .accessibilityLabel(Text("Bỏ ảnh"))
            }
    }
}
