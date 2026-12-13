import SwiftUI
import Shared

/// AUTH-02: display name 1–50 characters, own profile only.
struct EditNameSheet: View {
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
