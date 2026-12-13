import SwiftUI
import Shared

/// Four-tab shell. On iOS 26 the system TabView renders the floating Liquid Glass tab bar.
struct MainTabs: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        TabView(selection: $model.selectedTab) {
            // `.tabItem` keeps iOS 17 support; iOS 26 still renders the Liquid Glass tab bar.
            HomeView().tabItem { Label("Hôm nay", systemImage: "house.fill") }.tag(AppModel.Tab.home)
            DiaryView().tabItem { Label("Nhật ký", systemImage: "book.closed") }.tag(AppModel.Tab.diary)
            QuestionsView().tabItem { Label("Câu hỏi", systemImage: "questionmark.bubble") }.tag(AppModel.Tab.questions)
            UsView().tabItem { Label("Chúng mình", systemImage: "heart") }.tag(AppModel.Tab.us)
        }
    }
}
