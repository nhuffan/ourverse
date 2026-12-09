import SwiftUI
import Shared

/// "Chúng mình" — profile pair, relationship info, sign out, disconnect (SET-01 subset, PAIR-02).
struct UsView: View {
    @Environment(AppModel.self) private var model
    @State private var confirmDisconnect = false

    var body: some View {
        let s = model.state
        NavigationStack {
            List {
                Section {
                    VStack(spacing: 8) {
                        HStack(spacing: -10) {
                            avatar(s.profile?.displayName, colors: [Color(hex: 0x5AC8FA), Color(hex: 0x3A6DF0)])
                            avatar(s.partner?.displayName, colors: [Color(hex: 0xFFB37B), Color(hex: 0xFF5E8A)])
                        }
                        Text("\(s.profile?.displayName ?? "") & \(s.partner?.displayName ?? "")").font(.title3.bold())
                    }
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
                }
                Section("Mối quan hệ") {
                    LabeledContent("Ngày bắt đầu", value: s.couple?.startedOnIso ?? "—")
                    LabeledContent("Múi giờ chung", value: s.couple?.timeZone ?? "—")
                }
                Section("Tài khoản") {
                    Button("Đăng xuất") { model.signOut() }
                }
                Section {
                    Button("Ngắt kết nối…", role: .destructive) { confirmDisconnect = true }
                        // Anchored on the button so the iOS 26 popover points at what was tapped.
                        .confirmationDialog("Ngắt kết nối với \(s.partner?.displayName ?? "người ấy")?",
                                            isPresented: $confirmDisconnect, titleVisibility: .visible) {
                            Button("Ngắt kết nối", role: .destructive) { model.disconnect() }
                        } message: {
                            Text("Không gian chung sẽ được lưu trữ. Cả hai sẽ không xem được nhật ký và câu hỏi cũ, và không thể khôi phục tự động.")
                        }
                } footer: {
                    Text("Ngắt kết nối sẽ lưu trữ không gian chung; cả hai mất quyền truy cập và không tự khôi phục.")
                }
            }
            .navigationTitle("Chúng mình")
        }
    }

    private func avatar(_ name: String?, colors: [Color]) -> some View {
        Text(String((name ?? "?").prefix(1)).uppercased())
            .font(.title2.bold()).foregroundStyle(.white)
            .frame(width: 56, height: 56)
            .background(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing), in: Circle())
            .overlay(Circle().stroke(Color(.systemBackground), lineWidth: 3))
            .accessibilityHidden(true)
    }
}
