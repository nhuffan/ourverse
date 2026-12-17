import PhotosUI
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
    @State private var avatarOptions = false
    @State private var pickingPhoto = false
    @State private var pickedItem: PhotosPickerItem?
    @State private var cropping: CropTarget?
    @State private var photoUnreadable = false

    private struct CropTarget: Identifiable {
        let id = UUID()
        let image: UIImage
    }

    var body: some View {
        let s = model.state
        NavigationStack {
            List {
                Section {
                    VStack(spacing: 8) {
                        HStack(spacing: -10) {
                            Button { avatarOptions = true } label: {
                                AvatarCircle(name: s.profile?.displayName, path: s.profile?.avatarPath,
                                             colors: [Color(hex: 0x5AC8FA), Color(hex: 0x3A6DF0)])
                                    .overlay(alignment: .bottomTrailing) {
                                        Image(systemName: s.busy ? "ellipsis" : "camera.fill")
                                            .font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                                            .frame(width: 22, height: 22)
                                            .background(Color.accentColor, in: Circle())
                                            .overlay(Circle().stroke(Color(.systemBackground), lineWidth: 2))
                                    }
                            }
                            .buttonStyle(.plain)
                            .disabled(s.busy)
                            .accessibilityLabel(Text("Ảnh đại diện"))
                            .zIndex(1)
                            AvatarCircle(name: s.partner?.displayName, path: s.partner?.avatarPath,
                                         colors: [Color(hex: 0xFFB37B), Color(hex: 0xFF5E8A)])
                        }
                        Text("\(s.profile?.displayName ?? "") & \(s.partner?.displayName ?? "")").font(.title3.bold())
                    }
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
                }
                Section {
                    Button { editingName = true } label: {
                        LabeledContent("Tên hiển thị", value: s.profile?.displayName ?? "—")
                    }
                    .tint(.primary)
                    Button { avatarOptions = true } label: {
                        LabeledContent("Ảnh đại diện", value: s.profile?.avatarPath == nil ? String(localized: "Chưa có") : String(localized: "Đã đặt"))
                    }
                    .tint(.primary)
                    .disabled(s.busy)
                } header: {
                    Text("Hồ sơ")
                } footer: {
                    Text("Ảnh đại diện là tuỳ chọn. Chỉ bạn và người ấy xem được.")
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
            .confirmationDialog("Ảnh đại diện", isPresented: $avatarOptions, titleVisibility: .visible) {
                Button("Chọn ảnh") { pickingPhoto = true }
                if s.profile?.avatarPath != nil {
                    Button("Xoá ảnh", role: .destructive) { model.removeAvatar() }
                }
            }
            .photosPicker(isPresented: $pickingPhoto, selection: $pickedItem, matching: .images)
            .onChange(of: pickedItem) { _, item in
                guard let item else { return }
                pickedItem = nil
                Task {
                    let data = try? await item.loadTransferable(type: Data.self)
                    let image = await Task.detached(priority: .userInitiated) {
                        data.flatMap(AvatarCropView.loadImage)
                    }.value
                    if let image { cropping = CropTarget(image: image) } else { photoUnreadable = true }
                }
            }
            .fullScreenCover(item: $cropping) { target in
                AvatarCropView(image: target.image) { jpeg in model.setAvatar(jpeg) }
            }
            .alert("Không đọc được ảnh này. Hãy chọn ảnh khác.", isPresented: $photoUnreadable) {
                Button("OK", role: .cancel) {}
            }
        }
    }

    static var currentLanguageName: String {
        let code = Bundle.main.preferredLocalizations.first ?? "vi"
        return Locale.current.localizedString(forLanguageCode: code)?.localizedCapitalized ?? code
    }
}
