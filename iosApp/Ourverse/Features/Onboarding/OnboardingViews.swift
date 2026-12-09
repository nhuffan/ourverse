import SwiftUI
import Shared

// MARK: - Sign in (AUTH-01)

struct SignInView: View {
    @Environment(AppModel.self) private var model
    @State private var email = ""

    var body: some View {
        OnboardingScreen(title: "Ourverse", subtitle: "Vũ trụ nhỏ chỉ dành cho hai người.") {
            MiniOrbit().frame(maxWidth: .infinity).padding(.vertical, 24)
            FieldBox {
                TextField("Email của bạn", text: $email)
                    .textContentType(.emailAddress)
                    .keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.send)
                    .onSubmit { model.sendCode(email) }
            }
            if let error = model.state.error { ErrorBanner(error: error, onDismiss: model.dismissError).padding(.top, 12) }
        } actions: {
            PrimaryButton(title: "Gửi mã đăng nhập", busy: model.state.busy, disabled: email.isEmpty) {
                model.sendCode(email)
            }
            Text("Miễn phí · Không quảng cáo · Không chia sẻ công khai")
                .font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity)
        }
    }
}

struct OtpView: View {
    @Environment(AppModel.self) private var model
    @State private var code = ""
    @FocusState private var focused: Bool
    let email: String

    var body: some View {
        OnboardingScreen(title: "Nhập mã", subtitle: "Mã 6 số đã gửi tới \(email)", showsBack: true, onBack: model.changeEmail) {
            ZStack {
                TextField("", text: $code)
                    .keyboardType(.numberPad)
                    .textContentType(.oneTimeCode)
                    .focused($focused)
                    // Invisible input that drives the six boxes; keep it tiny so its text never shows through.
                    .foregroundStyle(.clear).tint(.clear)
                    .frame(width: 1, height: 1).opacity(0.01)
                    .onChange(of: code) { _, new in
                        code = String(new.filter(\.isNumber).prefix(6))
                        if code.count == 6 { model.verifyCode(code) }
                    }
                    .accessibilityLabel(Text("Mã xác thực"))
                HStack(spacing: 8) {
                    ForEach(0..<6, id: \.self) { i in
                        let chars = Array(code)
                        Text(i < chars.count ? String(chars[i]) : "")
                            .font(.title2.monospacedDigit().weight(.semibold))
                            .frame(width: 44, height: 54)
                            .background(.background.opacity(0.55), in: .rect(cornerRadius: 12))
                            .overlay(RoundedRectangle(cornerRadius: 12)
                                .stroke(i == chars.count ? Theme.accent : .primary.opacity(0.12), lineWidth: i == chars.count ? 2 : 1))
                    }
                }
                .accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
            .onTapGesture { focused = true }
            if let error = model.state.error { ErrorBanner(error: error, onDismiss: model.dismissError).padding(.top, 12) }
        } actions: {
            PrimaryButton(title: "Xác nhận", busy: model.state.busy, disabled: code.count != 6) { model.verifyCode(code) }
        }
        .onAppear { focused = true }
    }
}

// MARK: - Profile (AUTH-02)

struct ProfileSetupView: View {
    @Environment(AppModel.self) private var model
    @State private var name = ""

    var body: some View {
        OnboardingScreen(title: "Bạn tên là gì?", subtitle: "Người ấy sẽ thấy tên này. Ảnh đại diện có thể thêm sau.", onSignOut: model.signOut) {
            Text(String(name.trimmingCharacters(in: .whitespaces).prefix(1)).uppercased())
                .font(.system(size: 44, weight: .bold)).foregroundStyle(.white)
                .frame(width: 112, height: 112)
                .background(LinearGradient(colors: [Color(hex: 0x5AC8FA), Color(hex: 0x3A6DF0)], startPoint: .topLeading, endPoint: .bottomTrailing), in: Circle())
                .frame(maxWidth: .infinity).padding(.vertical, 18)
                .accessibilityHidden(true)
            FieldBox {
                HStack {
                    TextField("Tên hiển thị", text: $name).textContentType(.givenName).submitLabel(.done)
                    Text("\(name.trimmingCharacters(in: .whitespaces).count)/50").font(.caption).foregroundStyle(.secondary)
                }
            }
            if let error = model.state.error { ErrorBanner(error: error, onDismiss: model.dismissError).padding(.top, 12) }
        } actions: {
            PrimaryButton(title: "Tiếp tục", busy: model.state.busy,
                          disabled: name.trimmingCharacters(in: .whitespaces).isEmpty) { model.saveProfile(name) }
        }
    }
}

// MARK: - Pairing (PAIR-01)

struct PairView: View {
    @Environment(AppModel.self) private var model
    @State private var joining = false
    @State private var code = ""

    var body: some View {
        OnboardingScreen(title: "Ghép đôi", subtitle: "Mỗi Ourverse chỉ có đúng hai người.", onSignOut: model.signOut) {
            VStack(spacing: 12) {
                option(selected: !joining, icon: "sparkles", title: "Tạo không gian mới",
                       detail: "Nhận mã mời để gửi cho người ấy") { joining = false }
                option(selected: joining, icon: "person.2", title: "Tôi có mã mời",
                       detail: "Nhập mã 6 ký tự người ấy gửi") { joining = true }
                if joining {
                    FieldBox {
                        TextField("Mã mời", text: $code)
                            .textInputAutocapitalization(.characters)
                            .autocorrectionDisabled()
                            .font(.title3.monospaced().weight(.semibold))
                    }
                }
                if let error = model.state.error { ErrorBanner(error: error, onDismiss: model.dismissError) }
            }
        } actions: {
            if joining {
                PrimaryButton(title: "Tham gia", busy: model.state.busy, disabled: code.count < 6) { model.joinSpace(code) }
            } else {
                PrimaryButton(title: "Tạo không gian", busy: model.state.busy) { model.createSpace() }
            }
            Text("Mã hết hạn sau 24 giờ và chỉ dùng được một lần")
                .font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity)
        }
        .animation(.snappy, value: joining)
    }

    private func option(selected: Bool, icon: String, title: LocalizedStringKey, detail: LocalizedStringKey,
                        action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: icon).frame(width: 42, height: 42)
                    .background(Theme.accent.opacity(0.16), in: .rect(cornerRadius: 14)).foregroundStyle(Theme.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline)
                    Text(detail).font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(14)
            .background(.background.opacity(0.45), in: .rect(cornerRadius: 22))
            .overlay(RoundedRectangle(cornerRadius: 22).stroke(selected ? Theme.accent : .primary.opacity(0.1), lineWidth: selected ? 1.5 : 1))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct InviteView: View {
    @Environment(AppModel.self) private var model
    @State private var confirmCancel = false

    var body: some View {
        let state = model.state
        OnboardingScreen(title: "Mời người ấy", subtitle: "Ngôi sao thứ hai đang chờ. Gửi mã này để cùng vào Ourverse.", onSignOut: model.signOut) {
            MiniOrbit(paired: false).frame(maxWidth: .infinity)
            if let code = state.inviteCode {
                HStack(spacing: 6) {
                    ForEach(Array(code.enumerated()), id: \.offset) { i, ch in
                        if i == 3 { Spacer().frame(width: 6) }
                        Text(String(ch)).font(.title.monospaced().bold())
                            .frame(width: 40, height: 54)
                            .background(.background.opacity(0.55), in: .rect(cornerRadius: 12))
                    }
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text("Mã mời \(code.map(String.init).joined(separator: " "))"))
            } else {
                Text("Vì bảo mật, mã chỉ hiện ngay sau khi tạo. Tạo mã mới để xem lại.")
                    .font(.callout).foregroundStyle(.secondary).frame(maxWidth: .infinity)
            }
            if let expires = state.inviteExpiresAtIso.flatMap(ISO8601Parse.date) {
                Label { Text("Hết hạn \(expires, style: .relative)") } icon: { Image(systemName: "clock") }
                    .font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(.top, 10)
            }
            if let error = state.error { ErrorBanner(error: error, onDismiss: model.dismissError).padding(.top, 12) }
        } actions: {
            if let code = state.inviteCode {
                ShareLink(item: "Mã Ourverse của mình: \(code)") {
                    Label("Chia sẻ mã", systemImage: "square.and.arrow.up").fontWeight(.semibold).frame(maxWidth: .infinity, minHeight: 34)
                }
                .buttonStyle(.borderedProminent).controlSize(.large).tint(Theme.accent)
            }
            SecondaryButton(title: "Tạo mã mới", systemImage: "arrow.clockwise") { model.rotateInvite() }
            HStack {
                Button("Kiểm tra lại") { model.refresh() }
                Spacer()
                Button("Huỷ không gian", role: .destructive) { confirmCancel = true }
            }
            .font(.footnote.weight(.semibold))
        }
        .confirmationDialog("Huỷ không gian đang chờ?", isPresented: $confirmCancel, titleVisibility: .visible) {
            Button("Huỷ không gian", role: .destructive) { model.disconnect() }
        } message: {
            Text("Mã mời sẽ không dùng được nữa. Bạn có thể tạo không gian mới bất cứ lúc nào.")
        }
    }
}

// MARK: - Relationship setup (LOVE-01)

struct RelationshipSetupView: View {
    @Environment(AppModel.self) private var model
    @State private var startedOn = Date()
    @State private var timeZone = TimeZone.current.identifier

    var body: some View {
        OnboardingScreen(title: "Bên nhau từ ngày…", subtitle: "Cả hai đều có thể sửa sau trong “Chúng mình”.", onSignOut: model.signOut) {
            DatePicker("Ngày bắt đầu", selection: $startedOn, in: ...Date(), displayedComponents: .date)
                .datePickerStyle(.graphical)
                .tint(Theme.accent)
                .padding(8)
                .background(.background.opacity(0.45), in: .rect(cornerRadius: 22))
            Picker("Múi giờ chung", selection: $timeZone) {
                ForEach(Self.commonZones(including: timeZone), id: \.self) { Text($0).tag($0) }
            }
            .padding(.top, 8)
            if let partner = model.state.partner {
                Text("Cùng \(partner.displayName)").font(.footnote).foregroundStyle(.secondary)
            }
            if let error = model.state.error { ErrorBanner(error: error, onDismiss: model.dismissError).padding(.top, 8) }
        } actions: {
            PrimaryButton(title: "Bắt đầu đếm", busy: model.state.busy) {
                model.saveRelationship(startedOn: Self.isoDate(startedOn), timeZone: timeZone)
            }
        }
    }

    static func isoDate(_ date: Date) -> String {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .current
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }

    static func commonZones(including current: String) -> [String] {
        var zones = ["Asia/Ho_Chi_Minh", "Asia/Bangkok", "Asia/Singapore", "Asia/Tokyo", "Asia/Seoul",
                     "Australia/Sydney", "Europe/London", "Europe/Paris", "America/New_York", "America/Los_Angeles", "UTC"]
        if !zones.contains(current) { zones.insert(current, at: 0) }
        return zones
    }
}

enum ISO8601Parse {
    static func date(_ s: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: s) ?? ISO8601DateFormatter().date(from: s)
    }
}
