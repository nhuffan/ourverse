import SwiftUI
import Shared

/// Primary action: Liquid Glass prominent button on iOS 26, bordered prominent before.
struct PrimaryButton: View {
    let title: LocalizedStringKey
    var systemImage: String?
    var busy = false
    var disabled = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if busy { ProgressView().tint(.white) }
                else if let systemImage { Image(systemName: systemImage) }
                Text(title).fontWeight(.semibold)
            }
            .frame(maxWidth: .infinity, minHeight: 34)
        }
        .modifier(ProminentStyle())
        .tint(Theme.accent)
        .disabled(busy || disabled)
    }
}

struct SecondaryButton: View {
    let title: LocalizedStringKey
    var systemImage: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label { Text(title).fontWeight(.semibold) } icon: {
                if let systemImage { Image(systemName: systemImage) }
            }
            .frame(maxWidth: .infinity, minHeight: 34)
        }
        .modifier(GlassStyle())
    }
}

private struct ProminentStyle: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) { content.buttonStyle(.glassProminent).controlSize(.large) }
        else { content.buttonStyle(.borderedProminent).controlSize(.large) }
    }
}

private struct GlassStyle: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) { content.buttonStyle(.glass).controlSize(.large) }
        else { content.buttonStyle(.bordered).controlSize(.large) }
    }
}
