import Foundation
import SwiftUI

@Observable
class PrivacyManager {
    static let shared = PrivacyManager()

    var isPaused: Bool = false
    var excludePrivateBrowsing: Bool = true
    var captureInterval: Double = 2.0      // seconds between capture attempts
    var jpegQuality: Double = 0.85         // 0.0–1.0
    var thumbnailMaxDimension: Int = 400   // px
    var retentionDays: Int = 0             // 0 = keep forever

    var excludedBundleIDs: Set<String> = [
        "com.apple.keychainaccess",
        "com.1password.1password",
        "com.dashlane.dashlanephonefinal",
        "com.bitwarden.desktop",
        "net.openvpn.connect.app",
        "com.apple.dt.Xcode",              // remove if user wants to capture code
    ]

    var excludedURLPatterns: [String] = [
        "chase.com",
        "wellsfargo.com",
        "bankofamerica.com",
        "paypal.com",
        "accounts.google.com",
        "/login",
        "/signin",
        "/password",
    ]

    private let defaults = UserDefaults.standard

    init() {
        loadWithoutSaving()
    }

    // MARK: - Queries

    func shouldExclude(bundleID: String) -> Bool {
        guard !bundleID.isEmpty else { return false }
        return excludedBundleIDs.contains(bundleID)
    }

    func shouldExclude(url: String?) -> Bool {
        guard let url = url?.lowercased() else { return false }
        return excludedURLPatterns.contains { url.contains($0.lowercased()) }
    }

    // MARK: - Mutations (each triggers save)

    func addExcludedApp(bundleID: String) {
        let trimmed = bundleID.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        excludedBundleIDs.insert(trimmed)
        save()
    }

    func removeExcludedApp(bundleID: String) {
        excludedBundleIDs.remove(bundleID)
        save()
    }

    func addExcludedURL(pattern: String) {
        let trimmed = pattern.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, !excludedURLPatterns.contains(trimmed) else { return }
        excludedURLPatterns.append(trimmed)
        save()
    }

    func removeExcludedURL(at offsets: IndexSet) {
        excludedURLPatterns.remove(atOffsets: offsets)
        save()
    }

    func toggle() {
        isPaused.toggle()
        save()
    }

    func saveAll() { save() }

    // MARK: - Persistence

    private func save() {
        defaults.set(isPaused, forKey: "privacy.isPaused")
        defaults.set(excludePrivateBrowsing, forKey: "privacy.excludePrivateBrowsing")
        defaults.set(captureInterval, forKey: "privacy.captureInterval")
        defaults.set(jpegQuality, forKey: "privacy.jpegQuality")
        defaults.set(thumbnailMaxDimension, forKey: "privacy.thumbnailMaxDimension")
        defaults.set(retentionDays, forKey: "privacy.retentionDays")
        defaults.set(Array(excludedBundleIDs), forKey: "privacy.excludedBundleIDs")
        defaults.set(excludedURLPatterns, forKey: "privacy.excludedURLPatterns")
    }

    private func loadWithoutSaving() {
        if defaults.object(forKey: "privacy.isPaused") != nil {
            isPaused = defaults.bool(forKey: "privacy.isPaused")
        }
        if defaults.object(forKey: "privacy.excludePrivateBrowsing") != nil {
            excludePrivateBrowsing = defaults.bool(forKey: "privacy.excludePrivateBrowsing")
        }
        if defaults.object(forKey: "privacy.captureInterval") != nil {
            captureInterval = defaults.double(forKey: "privacy.captureInterval")
        }
        if defaults.object(forKey: "privacy.jpegQuality") != nil {
            jpegQuality = defaults.double(forKey: "privacy.jpegQuality")
        }
        if defaults.object(forKey: "privacy.thumbnailMaxDimension") != nil {
            thumbnailMaxDimension = defaults.integer(forKey: "privacy.thumbnailMaxDimension")
        }
        if defaults.object(forKey: "privacy.retentionDays") != nil {
            retentionDays = defaults.integer(forKey: "privacy.retentionDays")
        }
        if let ids = defaults.stringArray(forKey: "privacy.excludedBundleIDs") {
            excludedBundleIDs = Set(ids)
        }
        if let patterns = defaults.stringArray(forKey: "privacy.excludedURLPatterns") {
            excludedURLPatterns = patterns
        }
    }
}
