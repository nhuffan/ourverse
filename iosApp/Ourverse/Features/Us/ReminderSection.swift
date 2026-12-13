import SwiftUI
import Shared

/// P1 daily reminder (D-014): on/off and time, stored on this device only.
struct ReminderSection: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL

    var body: some View {
        Section {
            Toggle("Nhắc mỗi ngày", isOn: Binding(get: { model.reminder.enabled }, set: { model.setReminderEnabled($0) }))
                .accessibilityIdentifier("reminder.toggle")
            if model.reminder.enabled {
                DatePicker("Giờ nhắc", selection: time, displayedComponents: .hourAndMinute)
                    .accessibilityIdentifier("reminder.time")
            }
            if model.reminderBlocked {
                Button("Mở Cài đặt để bật thông báo") {
                    if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                }
            }
        } header: {
            Text("Nhắc nhở")
        } footer: {
            Text(model.reminderBlocked
                 ? "Thông báo của Ourverse đang tắt trong Cài đặt."
                 : "Một thông báo mỗi ngày nhắc bạn ghé câu hỏi hôm nay. Không hiện tên, nhật ký hay câu trả lời. Chỉ lưu trên máy này.")
        }
    }

    private var time: Binding<Date> {
        Binding(
            get: {
                Calendar.current.date(from: DateComponents(hour: Int(model.reminder.hour), minute: Int(model.reminder.minute))) ?? .now
            },
            set: { date in
                let c = Calendar.current.dateComponents([.hour, .minute], from: date)
                model.setReminderTime(hour: c.hour ?? 20, minute: c.minute ?? 0)
            }
        )
    }
}
