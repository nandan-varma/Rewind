import Foundation

struct Screenshot: Identifiable, Sendable {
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
    var app: String?
    var bundleID: String?
    var urlContains: String?
    var startDate: Date?
    var endDate: Date?
}
