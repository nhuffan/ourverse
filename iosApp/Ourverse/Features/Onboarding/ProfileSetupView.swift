import SwiftUI
import UIKit
import Shared

/// AUTH-02: display name before pairing.
struct ProfileSetupView: View {
    @Environment(AppModel.self) private var model
    @State private var name = ""

    var body: some View {
        OnboardingScreen(title: "Bạn tên là gì?", subtitle: "Người ấy sẽ thấy tên này.", onSignOut: model.signOut) {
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

