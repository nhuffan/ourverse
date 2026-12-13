import SwiftUI
import WidgetKit

/// "Next moment" home-screen style (P1.4): a countdown to the sooner of the next day milestone and the
/// next anniversary. Static, no animation; same privacy rules as the counter (names only if allowed).
struct NextMomentView: View {
    let model: CounterModel

    var body: some View {
        Group {
            if model.placeholder {
                PlaceholderView()
            } else {
                content
            }
        }
        .foregroundStyle(.white)
        .widgetURL(WidgetShared.homeURL)
        .containerBackground(for: .widget) {
            LinearGradient(colors: [Color(red: 0x6D / 255, green: 0x2A / 255, blue: 0x66 / 255),
                                    Color(red: 0xC2 / 255, green: 0x4E / 255, blue: 0x6E / 255)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 0) {
            Label(model.celebration == nil ? String(localized: "Mốc tới") : String(localized: "Hôm nay"),
                  systemImage: "sparkles")
                .font(.caption2.weight(.semibold)).lineLimit(1).opacity(0.85)
            Spacer(minLength: 0)
            if let celebration = model.celebration {
                Text(celebration).font(.title3.bold()).lineLimit(2).minimumScaleFactor(0.7)
                Text("Chúc mừng hai bạn").font(.caption).opacity(0.85).lineLimit(1)
            } else {
                Text(model.momentTitle).font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.8)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(DisplayDate.number(model.moment.daysUntil))
                        .font(.system(size: 34, weight: .light)).lineLimit(1).minimumScaleFactor(0.5)
                        .widgetAccentable()
                    Text("ngày nữa").font(.caption.weight(.semibold)).opacity(0.85).lineLimit(1)
                }
                ProgressView(value: model.moment.progress).tint(.white).padding(.top, 4)
                Text(DisplayDate.short(model.moment.date)).font(.caption2).opacity(0.8).lineLimit(1).padding(.top, 3)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
