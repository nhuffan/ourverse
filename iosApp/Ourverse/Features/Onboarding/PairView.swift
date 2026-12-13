import SwiftUI
import UIKit
import Shared

/// PAIR-01: create a space or join one with an invite code.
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
                            // ASCII keyboard: Vietnamese Telex would turn "ER" into "Ẻ" and break the code.
                            .keyboardType(.asciiCapable)
                            .textInputAutocapitalization(.characters)
                            .autocorrectionDisabled()
                            .onChange(of: code) { _, new in
                                let clean = String(new.uppercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) }.prefix(6))
                                if clean != new { code = clean }
                            }
                            .font(.title3.monospaced().weight(.semibold))
                    }
                }
                if let error = model.state.error { ErrorBanner(error: error, onDismiss: model.dismissError) }
            }
        } actions: {
            if joining {
                PrimaryButton(title: "Tham gia", busy: model.state.busy, disabled: code.count < 6) {
                    // Hide the keyboard so it does not cover the next screen's action button.
                    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                    model.joinSpace(code)
                }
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
