import Shared
import SwiftUI

struct UpcomingCard: View {
    let icon: String
    let title: String
    let date: String?
    let daysLeft: Int

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .frame(width: 42, height: 42)
                .background(Theme.accent.opacity(0.16), in: .rect(cornerRadius: 14))
                .foregroundStyle(Theme.accent)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                if let date { Text(DisplayDate.short(date)).font(.caption).foregroundStyle(.secondary) }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 0) {
                Text(DisplayDate.number(daysLeft)).font(.title2.bold()).foregroundStyle(Theme.accent)
                Text("ngày nữa").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .background(.background.opacity(0.35), in: .rect(cornerRadius: 22))
        .accessibilityElement(children: .combine)
    }
}
