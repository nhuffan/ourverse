import SwiftUI
import Shared

/// LOVE-01 edit: optimistic version check on the server; a conflict surfaces as an error banner.
struct EditStartDateSheet: View {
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
