import SwiftUI

/// Generic home-screen placeholder when there is no usable snapshot (WID-02: no names or counts).
struct PlaceholderView: View {
    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: "heart.fill").font(.title3)
            Text("Ourverse").font(.footnote.weight(.semibold))
            // One line: a wrapped caption here was laid out as two lines but drawn as one, truncated.
            Text("Mở ứng dụng để đồng bộ").font(.caption2).lineLimit(1).minimumScaleFactor(0.8).opacity(0.8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
