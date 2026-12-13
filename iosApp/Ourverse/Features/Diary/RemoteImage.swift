import Shared
import SwiftUI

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
