import SwiftUI
import Shared

/// "Chúng mình" — profile, relationship, language, widget privacy, sign out, disconnect, account
/// deletion (SET-01, AUTH-02, PAIR-02).
struct UsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @State private var confirmDisconnect = false
    @State private var editingDate = false
    @State private var editingName = false
    @State private var editingZone = false
    @State private var deletingAccount = false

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
                    .accessibilityElement(children: .combine)
                    .listRowBackground(Color.clear)
                }
                Section("Hồ sơ") {
                    Button { editingName = true } label: {
                        LabeledContent("Tên hiển thị", value: s.profile?.displayName ?? "—")
                    }
                    .tint(.primary)
                }
                Section {
                    // LOVE-01: either active member can change it; the partner sees it on next sync.
                    Button { editingDate = true } label: {
                        LabeledContent("Ngày bắt đầu", value: s.couple?.startedOnIso.map(DisplayDate.short) ?? "—")
                    }
                    .tint(.primary)
                    Button { editingZone = true } label: {
                        LabeledContent("Múi giờ chung", value: s.couple?.timeZone ?? "—")
                    }
                    .tint(.primary)
                } header: {
                    Text("Mối quan hệ")
                } footer: {
                    Text("Múi giờ chung quyết định khi nào sang ngày mới cho bộ đếm và câu hỏi. Đổi múi giờ có hiệu lực từ ngày hôm sau; các câu hỏi đã có giữ nguyên ngày.")
                }
                Section {
                    // iOS keeps the per-app language in Settings → Apps → Ourverse → Language. iOS 26 Settings can
                    // receive app-settings: and still stay on its root page, so the footer spells out the path.
                    Button {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    } label: {
                        LabeledContent("Ngôn ngữ", value: Self.currentLanguageName)
                    }
                    .tint(.primary)
                } footer: {
                    Text("Mặc định theo ngôn ngữ của máy; tiếng Việt nếu máy dùng ngôn ngữ khác. Để đổi riêng cho Ourverse: Cài đặt → Ứng dụng → Ourverse → Ngôn ngữ.")
                }
                ReminderSection()
                Section {
                    @Bindable var model = model
                    Toggle("Ẩn tên trên widget", isOn: $model.hideWidgetNames)
                } header: {
                    Text("Widget")
                } footer: {
                    Text("Thêm widget: chạm giữ màn hình chính → nút + → Ourverse. Widget chỉ lưu ngày bắt đầu, múi giờ và (nếu bật) tên hai bạn — không có nhật ký hay câu trả lời. Khi đăng xuất hoặc ngắt kết nối, widget trở về trạng thái ẩn.")
                }
                if let error = s.error {
                    Section { ErrorBanner(error: error, onDismiss: model.dismissError) }
                        .listRowBackground(Color.clear)
                }
                Section("Tài khoản") {
                    Button("Đăng xuất") { model.signOut() }
                }
                Section {
                    Button("Ngắt kết nối…", role: .destructive) { confirmDisconnect = true }
                        // Anchored on the button so the iOS 26 popover points at what was tapped.
                        .confirmationDialog("Ngắt kết nối với \(s.partner?.displayName ?? String(localized: "người ấy"))?",
                                            isPresented: $confirmDisconnect, titleVisibility: .visible) {
                            Button("Ngắt kết nối", role: .destructive) { model.disconnect() }
                        } message: {
                            Text("Không gian chung sẽ được lưu trữ. Cả hai sẽ không xem được nhật ký và câu hỏi cũ, và không thể khôi phục tự động.")
                        }
                    Button("Xoá tài khoản…", role: .destructive) { deletingAccount = true }
                } footer: {
                    Text("Ngắt kết nối sẽ lưu trữ không gian chung; cả hai mất quyền truy cập và không tự khôi phục.")
                }
            }
            .navigationTitle("Chúng mình")
            .sheet(isPresented: $editingDate) { EditStartDateSheet() }
            .sheet(isPresented: $editingName) { EditNameSheet() }
            .sheet(isPresented: $editingZone) { EditTimeZoneSheet() }
            .sheet(isPresented: $deletingAccount) { DeleteAccountSheet() }
        }
    }

    static var currentLanguageName: String {
        let code = Bundle.main.preferredLocalizations.first ?? "vi"
        return Locale.current.localizedString(forLanguageCode: code)?.localizedCapitalized ?? code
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
