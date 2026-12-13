import SwiftUI
import UIKit
import Shared

/// AUTH-01: sign in or create an account with email + password (D-007).
struct SignInView: View {
    enum Mode: Hashable { case signIn, signUp }

    @Environment(AppModel.self) private var model
    @State private var mode = Mode.signIn
    @State private var email = ""
    @State private var password = ""
    @FocusState private var focus: Field?
    private enum Field { case email, password }

    var body: some View {
        OnboardingScreen(title: "Ourverse", subtitle: "Vũ trụ nhỏ chỉ dành cho hai người.") {
            MiniOrbit().frame(maxWidth: .infinity).padding(.vertical, 16)
            Picker("Chế độ", selection: $mode) {
                Text("Đăng nhập").tag(Mode.signIn)
                Text("Tạo tài khoản").tag(Mode.signUp)
            }
            .pickerStyle(.segmented)
            .padding(.bottom, 12)
            VStack(spacing: 10) {
                FieldBox {
                    TextField("Email", text: $email).accessibilityIdentifier("auth.email")
                        .textContentType(.username)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.next)
                        .focused($focus, equals: .email)
                        .onSubmit { focus = .password }
                }
                FieldBox {
                    SecureField(mode == .signUp ? "Mật khẩu (ít nhất 8 ký tự)" : "Mật khẩu", text: $password)
                        .accessibilityIdentifier("auth.password")
                        .textContentType(mode == .signUp ? .newPassword : .password)
                        .submitLabel(.go)
                        .focused($focus, equals: .password)
                        .onSubmit(submit)
                }
            }
            if let error = model.state.error { ErrorBanner(error: error, onDismiss: model.dismissError).padding(.top, 12) }
        } actions: {
            PrimaryButton(title: mode == .signUp ? "Tạo tài khoản" : "Đăng nhập", busy: model.state.busy,
                          disabled: email.isEmpty || password.isEmpty, action: submit)
                .accessibilityIdentifier("auth.submit")
            Text("Miễn phí · Không quảng cáo · Không chia sẻ công khai")
                .font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity)
        }
        .onChange(of: mode) { model.dismissError() }
    }

    private func submit() {
        focus = nil
        switch mode {
        case .signIn: model.signIn(email: email, password: password)
        case .signUp: model.signUp(email: email, password: password)
        }
    }
}

