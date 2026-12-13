import SwiftUI
import Shared

/// Routes on the shared root state (spec §3): Loading / SignedOut / NeedsProfile / Unpaired /
/// WaitingPartner / NeedsRelationshipSetup / Ready.
struct RootView: View {
    @Environment(AppModel.self) private var model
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
        .tint(Theme.accent)
        .animation(.smooth, value: model.state.root)
        .onOpenURL { model.open($0) }
        .onChange(of: scenePhase, initial: true) { _, phase in
            // Spec §8: bootstrap on foreground; realtime signals and the refresh timer run only while active.
            model.setForeground(phase == .active)
            if phase == .active { model.refreshReminderPermission() }
            if phase == .active, model.state.root != .loading, model.state.root != .signedout { model.refresh() }
        }
    }

    @ViewBuilder private var content: some View {
        switch model.state.root {
        case .signedout: SignInView()
        case .needsprofile: ProfileSetupView()
        case .unpaired: PairView()
        case .waitingpartner: InviteView()
        case .needsrelationshipsetup: RelationshipSetupView()
        case .ready: MainTabs()
        default: ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
