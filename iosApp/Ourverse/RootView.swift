import SwiftUI

/// Four-tab shell. On iOS 26 the system TabView renders the floating Liquid Glass tab bar.
struct RootView: View {
    var body: some View {
        TabView {
            // `.tabItem` keeps iOS 17 support; iOS 26 still renders the Liquid Glass tab bar.
            HomeView().tabItem { Label("Hôm nay", systemImage: "house.fill") }
            ComingSoonView(title: "Nhật ký").tabItem { Label("Nhật ký", systemImage: "book.closed") }
            ComingSoonView(title: "Câu hỏi").tabItem { Label("Câu hỏi", systemImage: "questionmark.bubble") }
            ComingSoonView(title: "Chúng mình").tabItem { Label("Chúng mình", systemImage: "heart") }
        }
        .tint(Theme.accent)
    }
}

private struct ComingSoonView: View {
    let title: String
    var body: some View {
        NavigationStack {
            ContentUnavailableView("Sắp có", systemImage: "sparkles")
                .navigationTitle(title)
        }
    }
}
