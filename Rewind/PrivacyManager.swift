import Foundation
import Observation
import SwiftUI

@Observable
class PrivacyManager {
    static let shared = PrivacyManager()

    var isPaused: Bool = false {
        didSet { save() }
    }

    var excludedBundleIDs: Set<String> = [
        "com.apple.keychainaccess",
        "com.1password.1password",
        "com.dashlane.dashlanephonefinal",
        "com.bitwarden.desktop",
        "net.openvpn.connect.app"
    ] {
        didSet { save() }
    }

    var excludedURLPatterns: [String] = [
        "bank",
        "chase.com",
        "wellsfargo.com",
        "paypal.com",
        "accounts.google.com",
        "login",
        "signin"
    ] {
        didSet { save() }
    }

    var excludePrivateBrowsing: Bool = true {
        didSet { save() }
    }

    private let defaults = UserDefaults.standard

    init() {
        load()
    }

    func shouldExclude(bundleID: String) -> Bool {
        excludedBundleIDs.contains(bundleID)
    }

    func shouldExclude(url: String?) -> Bool {
        guard let url = url?.lowercased() else { return false }
        return excludedURLPatterns.contains { url.contains($0.lowercased()) }
    }

    func addExcludedApp(bundleID: String) {
        excludedBundleIDs.insert(bundleID)
    }

    func removeExcludedApp(bundleID: String) {
        excludedBundleIDs.remove(bundleID)
    }

    func addExcludedURL(pattern: String) {
        guard !pattern.isEmpty, !excludedURLPatterns.contains(pattern) else { return }
        excludedURLPatterns.append(pattern)
    }

    func removeExcludedURL(at offsets: IndexSet) {
        excludedURLPatterns.remove(atOffsets: offsets)
    }

    private func save() {
        defaults.set(isPaused, forKey: "privacy.isPaused")
        defaults.set(Array(excludedBundleIDs), forKey: "privacy.excludedBundleIDs")
        defaults.set(excludedURLPatterns, forKey: "privacy.excludedURLPatterns")
        defaults.set(excludePrivateBrowsing, forKey: "privacy.excludePrivateBrowsing")
    }

    private func load() {
        isPaused = defaults.bool(forKey: "privacy.isPaused")
        if let ids = defaults.stringArray(forKey: "privacy.excludedBundleIDs") {
            excludedBundleIDs = Set(ids)
        }
        if let patterns = defaults.stringArray(forKey: "privacy.excludedURLPatterns") {
            excludedURLPatterns = patterns
        }
        if defaults.object(forKey: "privacy.excludePrivateBrowsing") != nil {
            excludePrivateBrowsing = defaults.bool(forKey: "privacy.excludePrivateBrowsing")
        }
    }
}
