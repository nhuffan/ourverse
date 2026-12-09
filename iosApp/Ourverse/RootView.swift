import SwiftUI
import Shared

/// Routes on the shared root state (spec §3): Loading / SignedOut / NeedsProfile / Unpaired /
/// WaitingPartner / NeedsRelationshipSetup / Ready.
struct RootView: View {
    @State private var model = AppModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            if model.configurationMissing {
                ContentUnavailableView("Thiếu cấu hình máy chủ", systemImage: "wrench.and.screwdriver",
                                       description: Text("Chạy scripts/local-config.sh rồi build lại."))
            } else {
                content
            }
        }
        .environment(model)
        .tint(Theme.accent)
        .animation(.smooth, value: model.state.root)
        .onChange(of: scenePhase) { _, phase in
            // Spec §8: bootstrap on foreground.
            if phase == .active, model.state.root != .loading, model.state.root != .signedout { model.refresh() }
        }
    }

    @ViewBuilder private var content: some View {
        switch model.state.root {
        case .signedout:
            if let email = model.state.otpEmail { OtpView(email: email) } else { SignInView() }
        case .needsprofile: ProfileSetupView()
        case .unpaired: PairView()
        case .waitingpartner: InviteView()
        case .needsrelationshipsetup: RelationshipSetupView()
        case .ready: MainTabs()
        default: ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// Four-tab shell. On iOS 26 the system TabView renders the floating Liquid Glass tab bar.
struct MainTabs: View {
    var body: some View {
        TabView {
            // `.tabItem` keeps iOS 17 support; iOS 26 still renders the Liquid Glass tab bar.
            HomeView().tabItem { Label("Hôm nay", systemImage: "house.fill") }
            ComingSoonView(title: "Nhật ký").tabItem { Label("Nhật ký", systemImage: "book.closed") }
            ComingSoonView(title: "Câu hỏi").tabItem { Label("Câu hỏi", systemImage: "questionmark.bubble") }
            UsView().tabItem { Label("Chúng mình", systemImage: "heart") }
        }
    }
}

private struct ComingSoonView: View {
    let title: LocalizedStringKey
    var body: some View {
        NavigationStack {
            ContentUnavailableView("Sắp có", systemImage: "sparkles").navigationTitle(title)
        }
    }
}
