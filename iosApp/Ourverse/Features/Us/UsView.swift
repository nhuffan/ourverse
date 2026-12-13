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
                    // iOS keeps the per-app language in the Settings app (Ourverse → Language).
                    Button {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    } label: {
                        LabeledContent("Ngôn ngữ", value: Self.currentLanguageName)
                    }
                    .tint(.primary)
                } footer: {
                    Text("Mặc định theo ngôn ngữ của máy; tiếng Việt nếu máy dùng ngôn ngữ khác. Có thể đổi riêng cho Ourverse trong Cài đặt.")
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

/// AUTH-02: display name 1–50 characters, own profile only.
private struct EditNameSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var submitted = false

    var body: some View {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        NavigationStack {
            Form {
                TextField("Tên hiển thị", text: $name)
                    .textContentType(.nickname)
                    .submitLabel(.done)
                Text("\(trimmed.count)/50").font(.caption.monospacedDigit())
                    .foregroundStyle(trimmed.count > 50 ? .red : .secondary)
                if let error = model.state.error { ErrorBanner(error: error, onDismiss: model.dismissError) }
            }
            .navigationTitle("Tên hiển thị")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Huỷ") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if model.state.busy { ProgressView() } else {
                        Button("Lưu") {
                            submitted = true
                            model.saveProfile(trimmed)
                        }
                        .disabled(trimmed.isEmpty || trimmed.count > 50 || trimmed == model.state.profile?.displayName)
                    }
                }
            }
        }
        .presentationDetents([.medium])
        .onAppear {
            model.dismissError()
            name = model.state.profile?.displayName ?? ""
        }
        .onChange(of: model.state.profile?.displayName) { _, _ in if submitted && model.state.error == nil { dismiss() } }
    }
}

/// LOVE-01 timezone: IANA identifiers; the server applies a change from the next local day for questions.
private struct EditTimeZoneSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var submitted = false

    var body: some View {
        let current = model.state.couple?.timeZone
        let zones = TimeZone.knownTimeZoneIdentifiers.filter {
            query.isEmpty || $0.localizedCaseInsensitiveContains(query.replacingOccurrences(of: " ", with: "_"))
        }
        NavigationStack {
            List {
                if let error = model.state.error {
                    ErrorBanner(error: error, onDismiss: model.dismissError).listRowBackground(Color.clear)
                }
                ForEach(zones, id: \.self) { zone in
                    Button {
                        guard let couple = model.state.couple, let start = couple.startedOnIso, zone != current else { return }
                        submitted = true
                        model.saveRelationship(startedOn: start, timeZone: zone)
                    } label: {
                        HStack {
                            Text(zone.replacingOccurrences(of: "_", with: " "))
                            Spacer()
                            if zone == current { Image(systemName: "checkmark").foregroundStyle(Theme.accent) }
                        }
                    }
                    .tint(.primary)
                    .accessibilityAddTraits(zone == current ? .isSelected : [])
                }
            }
            .searchable(text: $query, prompt: Text("Tìm thành phố"))
            .navigationTitle("Múi giờ chung")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Huỷ") { dismiss() } }
                if model.state.busy { ToolbarItem(placement: .confirmationAction) { ProgressView() } }
            }
        }
        .onAppear { model.dismissError() }
        .onChange(of: model.state.couple?.version) { _, _ in if submitted && model.state.error == nil { dismiss() } }
    }
}

/// SET-01 account deletion with explicit consequences; nothing happens until the user confirms.
private struct DeleteAccountSheet: View {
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

/// LOVE-01 edit: optimistic version check on the server; a conflict surfaces as an error banner.
private struct EditStartDateSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var date = Date()
    @State private var submitted = false

    var body: some View {
        let couple = model.state.couple
        let zone = couple?.timeZone.flatMap(TimeZone.init(identifier:)) ?? .current
        NavigationStack {
            Form {
                DatePicker("Ngày bắt đầu", selection: $date, in: ...Date(), displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .environment(\.timeZone, zone)
                if let error = model.state.error { ErrorBanner(error: error, onDismiss: model.dismissError) }
            }
            .navigationTitle("Bên nhau từ ngày…")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Huỷ") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if model.state.busy { ProgressView() } else {
                        Button("Lưu") {
                            guard let couple, let tz = couple.timeZone else { return }
                            submitted = true
                            model.saveRelationship(startedOn: DisplayDate.isoString(date, in: zone), timeZone: tz)
                        }
                        .disabled(DisplayDate.isoString(date, in: zone) == couple?.startedOnIso)
                    }
                }
            }
        }
        .presentationDetents([.large])
        .onAppear {
            model.dismissError()
            if let iso = couple?.startedOnIso, let d = Self.parse(iso, in: zone) { date = d }
        }
        // Close once the server accepted the change (new version, no error).
        .onChange(of: couple?.version) { _, _ in if submitted && model.state.error == nil { dismiss() } }
    }

    private static func parse(_ iso: String, in zone: TimeZone) -> Date? {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = zone
        f.dateFormat = "yyyy-MM-dd"
        return f.date(from: iso).map { $0.addingTimeInterval(12 * 3600) } // noon avoids DST edge days
    }
}

/// P1 daily reminder (D-014): on/off and time, stored on this device only.
private struct ReminderSection: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL

    var body: some View {
        Section {
            Toggle("Nhắc mỗi ngày", isOn: Binding(get: { model.reminder.enabled }, set: { model.setReminderEnabled($0) }))
                .accessibilityIdentifier("reminder.toggle")
            if model.reminder.enabled {
                DatePicker("Giờ nhắc", selection: time, displayedComponents: .hourAndMinute)
                    .accessibilityIdentifier("reminder.time")
            }
            if model.reminderBlocked {
                Button("Mở Cài đặt để bật thông báo") {
                    if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                }
            }
        } header: {
            Text("Nhắc nhở")
        } footer: {
            Text(model.reminderBlocked
                 ? "Thông báo của Ourverse đang tắt trong Cài đặt."
                 : "Một thông báo mỗi ngày nhắc bạn ghé câu hỏi hôm nay. Không hiện tên, nhật ký hay câu trả lời. Chỉ lưu trên máy này.")
        }
    }

    private var time: Binding<Date> {
        Binding(
            get: {
                Calendar.current.date(from: DateComponents(hour: Int(model.reminder.hour), minute: Int(model.reminder.minute))) ?? .now
            },
            set: { date in
                let c = Calendar.current.dateComponents([.hour, .minute], from: date)
                model.setReminderTime(hour: c.hour ?? 20, minute: c.minute ?? 0)
            }
        )
    }
}
