import Foundation

struct StorageStats: Sendable {
    let screenshotCount: Int
    let totalBytes: Int64

    var formattedSize: String {
        ByteCountFormatter.string(fromByteCount: totalBytes, countStyle: .file)
    }
}

struct Screenshot: Identifiable, Hashable, Sendable {
    let id: UUID
    let timestamp: Date
    let imagePath: String
    let thumbnailPath: String
    let ocrText: String
    let activeApp: String
    let bundleID: String
    let windowTitle: String
    let browserURL: String?
    let tabName: String?
    let displayNumber: Int
}

struct SearchFilter: Sendable {
    var app: String? = nil
    var bundleID: String? = nil
    var urlContains: String? = nil
    var startDate: Date? = nil
    var endDate: Date? = nil
}
