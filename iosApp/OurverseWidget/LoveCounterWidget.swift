import OurverseCore
import SwiftUI
import WidgetKit

struct LoveCounterWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetShared.kind, provider: CounterProvider()) { entry in
            CounterWidgetView(model: entry.model)
        }
        .configurationDisplayName("Bộ đếm ngày yêu")
        .description("Số ngày bên nhau và kỷ niệm sắp tới.")
        // Lock-screen families never show names (LockScreenCounterView).
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}
