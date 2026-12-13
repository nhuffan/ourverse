import SwiftUI
import Shared

/// Screen scaffold with the concept-C sky background and a bottom action area.
struct OnboardingScreen<Content: View, Actions: View>: View {
    @Environment(\.colorScheme) private var scheme
    let title: LocalizedStringKey
    var subtitle: LocalizedStringKey?
    var showsBack = false
    var onBack: (() -> Void)?
    /// Signed-in onboarding steps (profile, pairing, invite, setup) must still offer a way out.
    var onSignOut: (() -> Void)?
    @ViewBuilder var content: Content
    @ViewBuilder var actions: Actions

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if (showsBack && onBack != nil) || onSignOut != nil {
                HStack {
                    if showsBack, let onBack {
                        Button(action: onBack) { Image(systemName: "chevron.left").font(.headline).frame(width: 40, height: 40) }
                            .modifier(GlassCircle())
                            .accessibilityLabel(Text("Quay lại"))
                    }
                    Spacer()
                    if let onSignOut {
                        Menu {
                            Button("Đăng xuất", systemImage: "rectangle.portrait.and.arrow.right", role: .destructive, action: onSignOut)
                        } label: {
                            Image(systemName: "ellipsis").font(.headline).frame(width: 40, height: 40)
                        }
                        .modifier(GlassCircle())
                        .accessibilityLabel(Text("Tuỳ chọn"))
                    }
                }
                .padding(.bottom, 12)
            }
            Text(title).font(.largeTitle.bold())
            if let subtitle { Text(subtitle).foregroundStyle(.secondary).padding(.top, 4) }
            content.padding(.top, 20)
            Spacer(minLength: 16)
            VStack(spacing: 10) { actions }
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.background(scheme))
    }
}

private struct GlassCircle: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) { content.glassEffect(.regular.interactive(), in: .circle) }
        else { content.background(.ultraThinMaterial, in: Circle()) }
    }
}
