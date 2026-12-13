import SwiftUI
import WidgetKit

/// Second home-screen style (P1.4): countdown to the next milestone or anniversary.
struct NextMomentWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetShared.momentKind, provider: CounterProvider()) { entry in
            NextMomentView(model: entry.model)
                .environment(\.locale, AppLocale.current)
        }
        .configurationDisplayName("Mốc tới")
        .description("Đếm ngược tới mốc ngày hoặc kỷ niệm gần nhất.")
        .supportedFamilies([.systemSmall])
    }
}
