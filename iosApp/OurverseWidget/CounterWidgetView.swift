import OurverseCore
import SwiftUI
import WidgetKit

/// Widget views (concept C "Hai vì sao"; static, no animation).
struct CounterWidgetView: View {
    let model: CounterModel
    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            if model.placeholder {
                PlaceholderView()
            } else if family == .systemMedium {
                MediumCounter(model: model)
            } else {
                SmallCounter(model: model)
            }
        }
        .foregroundStyle(.white)
        .widgetURL(WidgetShared.homeURL)
        .containerBackground(for: .widget) {
            LinearGradient(colors: [Color(red: 0x2B / 255, green: 0x23 / 255, blue: 0x70 / 255),
                                    Color(red: 0x6D / 255, green: 0x2A / 255, blue: 0x66 / 255)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }
}

private struct SmallCounter: View {
    let model: CounterModel
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Label(model.names.isEmpty ? "Ourverse" : model.names, systemImage: "heart.fill")
                .font(.caption2.weight(.semibold)).lineLimit(1).opacity(0.85)
            Spacer(minLength: 0)
            Text(DisplayDate.number(model.days))
                .font(.system(size: 40, weight: .light)).minimumScaleFactor(0.5).lineLimit(1)
                .widgetAccentable()
            Text(celebration ?? "ngày bên nhau").font(.caption.weight(.semibold)).opacity(0.85).lineLimit(1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(model.days) ngày bên nhau")
    }

    private var celebration: String? {
        if model.celebratingYears > 0 { return String(localized: "Tròn \(model.celebratingYears) năm 🎉") }
        if model.celebratingDays > 0 { return String(localized: "Tròn \(model.celebratingDays) ngày 🎉") }
        return nil
    }
}

private struct MediumCounter: View {
    let model: CounterModel
    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 1) {
                Text(model.names.isEmpty ? String(localized: "Bên nhau") : model.names).font(.caption.weight(.semibold)).opacity(0.8).lineLimit(1)
                Text(DisplayDate.number(model.days))
                    .font(.system(size: 38, weight: .light)).minimumScaleFactor(0.5).lineLimit(1)
                    .widgetAccentable()
                Text("ngày · từ \(DisplayDate.short(model.startedOn))").font(.caption2).opacity(0.8).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Rectangle().fill(.white.opacity(0.3)).frame(width: 1)
            VStack(alignment: .leading, spacing: 2) {
                Text(model.celebratingYears > 0 ? "Hôm nay" : "Kỷ niệm tới").font(.caption.weight(.semibold)).opacity(0.8)
                Text("Tròn \(model.celebratingYears > 0 ? model.celebratingYears : model.nextYears) năm")
                    .font(.subheadline.bold())
                Text(model.celebratingYears > 0 ? "Chúc mừng kỷ niệm 🎉"
                                                : "\(DisplayDate.short(model.nextDate)) · còn \(model.daysUntilNext) ngày")
                    .font(.caption2).opacity(0.85).lineLimit(1).minimumScaleFactor(0.8)
                ProgressView(value: min(max(model.progress, 0), 1))
                    .tint(.white).padding(.top, 6)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct PlaceholderView: View {
    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: "heart.fill").font(.title3)
            Text("Ourverse").font(.footnote.weight(.semibold))
            Text("Mở ứng dụng\nđể đồng bộ").font(.caption2).multilineTextAlignment(.center).opacity(0.8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
