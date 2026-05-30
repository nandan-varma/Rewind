import AppKit

@MainActor
final class AppIconCache {
    static let shared = AppIconCache()

    private var cache: [String: NSImage] = [:]

    func icon(for bundleID: String) -> NSImage? {
        if let img = cache[bundleID] { return img }
        guard !bundleID.isEmpty,
              let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
        else { return nil }
        let img = NSWorkspace.shared.icon(forFile: url.path)
        cache[bundleID] = img
        return img
    }

    func prefetch(bundleIDs: [String]) {
        for bid in bundleIDs where cache[bid] == nil {
            _ = icon(for: bid)
        }
    }
}
