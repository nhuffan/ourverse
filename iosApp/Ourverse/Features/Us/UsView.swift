import SwiftUI
import Shared

/// "Chúng mình" — profile pair, relationship info, sign out, disconnect (SET-01 subset, PAIR-02).
struct UsView: View {
    @Environment(AppModel.self) private var model
    @State private var confirmDisconnect = false
    @State private var editingDate = false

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
                    // LOVE-01: either active member can change it; the partner sees it on next sync.
                    Button { editingDate = true } label: {
                        LabeledContent("Ngày bắt đầu", value: s.couple?.startedOnIso.map(DisplayDate.short) ?? "—")
                    }
                    .tint(.primary)
                    LabeledContent("Múi giờ chung", value: s.couple?.timeZone ?? "—")
                }
                Section {
                    @Bindable var model = model
                    Toggle("Ẩn tên trên widget", isOn: $model.hideWidgetNames)
                } header: {
                    Text("Widget")
                } footer: {
                    Text("Widget chỉ lưu ngày bắt đầu, múi giờ và (nếu bật) tên hai bạn — không có nhật ký hay câu trả lời. Khi đăng xuất hoặc ngắt kết nối, widget trở về trạng thái ẩn.")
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
            .sheet(isPresented: $editingDate) { EditStartDateSheet() }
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
