import SwiftUI

/// Generic home-screen placeholder when there is no usable snapshot (WID-02: no names or counts).
struct PlaceholderView: View {
    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: "heart.fill").font(.title3)
            Text("Ourverse").font(.footnote.weight(.semibold))
            Text("Mở ứng dụng\nđể đồng bộ").font(.caption2).multilineTextAlignment(.center).opacity(0.8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
