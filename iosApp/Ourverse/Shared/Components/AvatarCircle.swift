import Shared
import SwiftUI

/// Profile photo in a circle (AUTH-02, D-017), with the initial on a gradient while there is no photo,
/// while it loads, or when it cannot be read (e.g. offline).
struct AvatarCircle: View {
    @Environment(AppModel.self) private var model
    let name: String?
    let path: String?
    let colors: [Color]
    var size: CGFloat = 56
    var ring: CGFloat = 3

    @State private var image: UIImage?

    var body: some View {
        let url = path.flatMap { model.state.avatarUrls[$0] }.flatMap(URL.init(string:))
        ZStack {
            Circle().fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
            if let shown = image ?? path.flatMap(AvatarImageCache.image(for:)) {
                Image(uiImage: shown).resizable().scaledToFill()
            } else {
                Text(String((name ?? "?").prefix(1)).uppercased())
                    .font(.system(size: size * 0.4, weight: .bold)).foregroundStyle(.white)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(Circle().stroke(Color(.systemBackground), lineWidth: ring))
        .accessibilityHidden(true)
        .onAppear { if path != nil { model.loadAvatars() } }
        .onChange(of: path) { image = nil }
        .task(id: url) {
            guard let path, let url else { return }
            if let cached = AvatarImageCache.image(for: path) { image = cached; return }
            image = await AvatarImageCache.load(path: path, from: url)
        }
    }
}

/// In-memory only, keyed by Storage path (a new photo always gets a new path). Cleared on sign-out.
@MainActor
enum AvatarImageCache {
    private static let cache = NSCache<NSString, UIImage>()

    static func image(for path: String) -> UIImage? { cache.object(forKey: path as NSString) }

    static func load(path: String, from url: URL) async -> UIImage? {
        var request = URLRequest(url: url)
        request.cachePolicy = .reloadIgnoringLocalCacheData // signed URLs: nothing kept in URLCache
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let image = UIImage(data: data)
        else { return nil }
        cache.setObject(image, forKey: path as NSString)
        return image
    }

    static func removeAll() { cache.removeAllObjects() }
}
