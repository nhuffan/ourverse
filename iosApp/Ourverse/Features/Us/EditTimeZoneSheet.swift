import SwiftUI
import Shared

/// LOVE-01 timezone: IANA identifiers; the server applies a change from the next local day for questions.
struct EditTimeZoneSheet: View {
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
