import SwiftUI
import UIKit
import Shared

/// LOVE-01: start date and shared time zone.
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
