import SwiftUI
import UIKit
import Shared

/// PAIR-01: share the invite code while waiting for the partner.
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
                ShareLink(item: String(localized: "Mã Ourverse của mình: \(code)")) {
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


enum ISO8601Parse {
    static func date(_ s: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: s) ?? ISO8601DateFormatter().date(from: s)
    }
}
