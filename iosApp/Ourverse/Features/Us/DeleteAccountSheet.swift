import SwiftUI
import Shared

/// SET-01 account deletion with explicit consequences; nothing happens until the user confirms.
struct DeleteAccountSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var understood = false

    var body: some View {
        let partner = model.state.partner?.displayName ?? String(localized: "người ấy")
        NavigationStack {
            Form {
                Section {
                    Label("Không gian chung được lưu trữ ngay. \(partner) cũng mất quyền xem nhật ký và câu hỏi cũ.", systemImage: "archivebox")
                    Label("Nhật ký, ảnh và câu trả lời bạn viết bị xoá vĩnh viễn và không thể khôi phục.", systemImage: "trash")
                    Label("Nhật ký và câu trả lời của \(partner) không bị xoá nhưng không ai xem được nữa.", systemImage: "lock")
                    Label("Ảnh đã tải về máy khác có thể vẫn còn trên máy đó.", systemImage: "iphone")
                    Label("Bạn bị đăng xuất. Email này có thể dùng để tạo tài khoản mới.", systemImage: "person.crop.circle.badge.xmark")
                } header: {
                    Text("Điều gì sẽ xảy ra")
                }
                Section {
                    Toggle("Tôi hiểu và muốn xoá tài khoản", isOn: $understood)
                }
                if let error = model.state.error {
                    Section { ErrorBanner(error: error, onDismiss: model.dismissError) }.listRowBackground(Color.clear)
                }
                Section {
                    Button(role: .destructive) { model.deleteAccount() } label: {
                        HStack {
                            if model.state.busy { ProgressView() }
                            Text("Xoá tài khoản vĩnh viễn").fontWeight(.semibold)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .disabled(!understood || model.state.busy)
                }
            }
            .navigationTitle("Xoá tài khoản")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Huỷ") { dismiss() } } }
        }
        .onAppear { model.dismissError() }
        .interactiveDismissDisabled(model.state.busy)
    }
}
