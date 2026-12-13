import SwiftUI
import WidgetKit

/// Lock-screen counter (P1.4): circular gauge, rectangular and inline. Never shows names, even when
/// they are allowed on the home screen, because a lock screen is visible to anyone holding the phone.
struct LockScreenCounterView: View {
    let model: CounterModel
    @Environment(\.widgetFamily) private var family

    var body: some View {
        content
            .widgetURL(WidgetShared.homeURL)
            .containerBackground(for: .widget) { Color.clear }
    }

    @ViewBuilder private var content: some View {
        switch family {
        case .accessoryCircular: circular
        case .accessoryInline: inline
        default: rectangular
        }
    }

    private var circular: some View {
        ZStack {
            AccessoryWidgetBackground()
            if model.placeholder {
                Image(systemName: "heart.fill").font(.title3)
                    .accessibilityLabel("Ourverse")
            } else {
                Gauge(value: model.moment.progress) {
                    Image(systemName: "heart.fill")
                } currentValueLabel: {
                    Text(DisplayDate.number(model.days)).minimumScaleFactor(0.4)
                }
                .gaugeStyle(.accessoryCircular)
                .widgetAccentable()
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(String(localized: "\(model.days) ngày bên nhau"))
            }
        }
    }

    private var inline: some View {
        Label {
            Text(model.placeholder ? "Ourverse" : String(localized: "\(model.days) ngày bên nhau"))
        } icon: {
            Image(systemName: "heart.fill")
        }
    }

    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 1) {
            if model.placeholder {
                Label("Ourverse", systemImage: "heart.fill").font(.headline)
                Text("Mở ứng dụng để đồng bộ").font(.caption).lineLimit(2)
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Image(systemName: "heart.fill").font(.caption)
                    Text(DisplayDate.number(model.days)).font(.headline).widgetAccentable()
                    Text("ngày bên nhau").font(.caption)
                }
                .lineLimit(1)
                if let celebration = model.celebration {
                    Text(celebration).font(.caption).lineLimit(1)
                } else {
                    Text("\(model.momentTitle) · còn \(model.moment.daysUntil) ngày").font(.caption).lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                Gauge(value: model.moment.progress) { EmptyView() }
                    .gaugeStyle(.accessoryLinearCapacity)
                    .widgetAccentable()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
