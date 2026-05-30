import Foundation
import ScreenCaptureKit
import AppKit
import CoreGraphics
import ImageIO

@Observable
@MainActor
class CaptureEngine {
    static let shared = CaptureEngine()

    var isCapturing = false
    var hasPermission = false
    var captureCount = 0
    var lastCaptureTime: Date?
    var lastError: String?

    private var captureTask: Task<Void, Never>?
    private var cleanupTask: Task<Void, Never>?
    private var lastFrameHash: UInt64 = 0

    // MARK: - Permission

    func checkPermission() async {
        do {
            _ = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            hasPermission = true
            lastError = nil
        } catch {
            hasPermission = false
        }
    }

    func requestPermission() async {
        await checkPermission()
        if !hasPermission {
            // Fall through to the "Open System Settings" button in PermissionView.
            // On first call, SCShareableContent will show the system prompt automatically.
        }
    }

    // MARK: - Lifecycle

    func startCapture() {
        guard hasPermission, !isCapturing else { return }
        isCapturing = true
        captureTask = Task.detached(priority: .background) { [weak self] in
            await self?.captureLoop()
        }
        cleanupTask = Task.detached(priority: .background) { [weak self] in
            await self?.cleanupLoop()
        }
    }

    func stopCapture() {
        captureTask?.cancel()
        cleanupTask?.cancel()
        captureTask = nil
        cleanupTask = nil
        isCapturing = false
    }

    // MARK: - Capture Loop

    private func cleanupLoop() async {
        while !Task.isCancelled {
            let days = PrivacyManager.shared.retentionDays
            if days > 0 {
                let deleted = await Database.shared.deleteOlderThan(days: days)
                if deleted > 0 { SearchEngine.shared.refresh() }
            }
            try? await Task.sleep(for: .seconds(3600))
        }
    }

    private func captureLoop() async {
        while !Task.isCancelled {
            let interval = PrivacyManager.shared.captureInterval
            do {
                try await captureFrame()
                try? await Task.sleep(for: .seconds(interval))
            } catch {
                await MainActor.run { self.lastError = error.localizedDescription }
                try? await Task.sleep(for: .seconds(max(interval, 10)))
            }
        }
    }

    private func captureFrame() async throws {
        let privacy = PrivacyManager.shared
        guard !privacy.isPaused else { return }

        let frontApp = NSWorkspace.shared.frontmostApplication
        let bundleID = frontApp?.bundleIdentifier ?? ""
        guard !privacy.shouldExclude(bundleID: bundleID) else { return }

        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first else { return }

        let excluded = content.applications.filter { privacy.shouldExclude(bundleID: $0.bundleIdentifier) }
        let filter = SCContentFilter(display: display, excludingApplications: excluded, exceptingWindows: [])

        let config = SCStreamConfiguration()
        config.width = display.width
        config.height = display.height
        config.scalesToFit = true

        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)

        let hash = perceptualHash(image)
        guard hash != lastFrameHash else { return }
        lastFrameHash = hash

        let metadata = await buildMetadata(frontApp: frontApp)
        guard !privacy.shouldExclude(url: metadata.browserURL) else { return }
        guard !(privacy.excludePrivateBrowsing && metadata.isPrivateBrowsing) else { return }

        await processAndStore(image: image, metadata: metadata)
    }

    // MARK: - Processing

    private func processAndStore(image: CGImage, metadata: CaptureMetadata) async {
        let id = UUID()
        let now = Date()
        let privacy = PrivacyManager.shared

        let imagesDir = await Database.shared.screenshotsDir()
        let imagePath = imagesDir.appendingPathComponent("\(id.uuidString).jpg").path
        let thumbPath = imagesDir.appendingPathComponent("thumb_\(id.uuidString).jpg").path

        guard saveJPEG(image, to: imagePath, quality: privacy.jpegQuality) else { return }
        if let thumb = thumbnail(from: image, maxDimension: privacy.thumbnailMaxDimension) {
            saveJPEG(thumb, to: thumbPath, quality: 0.75)
        }

        async let ocrText = OCREngine.extractText(from: image)
        async let fp = ImageEmbeddingEngine.featurePrint(for: image)
        let (text, featurePrint) = await (ocrText, fp)

        let screenshot = Screenshot(
            id: id,
            timestamp: now,
            imagePath: imagePath,
            thumbnailPath: thumbPath,
            ocrText: text,
            activeApp: metadata.activeApp,
            bundleID: metadata.bundleID,
            windowTitle: metadata.windowTitle,
            browserURL: metadata.browserURL,
            tabName: metadata.tabName,
            displayNumber: metadata.displayNumber
        )

        await Database.shared.insert(screenshot: screenshot, featurePrint: featurePrint)
        captureCount += 1
        lastCaptureTime = now
    }

    // MARK: - Metadata

    private func buildMetadata(frontApp: NSRunningApplication?) async -> CaptureMetadata {
        let appName = frontApp?.localizedName ?? ""
        let bundleID = frontApp?.bundleIdentifier ?? ""
        var windowTitle = ""
        var tabName: String? = nil
        var browserURL: String? = nil
        var isPrivateBrowsing = false

        if let pid = frontApp?.processIdentifier {
            let options = CGWindowListOption.optionOnScreenOnly
            if let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] {
                for win in list {
                    guard (win[kCGWindowOwnerPID as String] as? pid_t) == pid else { continue }
                    guard (win[kCGWindowLayer as String] as? Int) == 0 else { continue }
                    if let title = win[kCGWindowName as String] as? String, !title.isEmpty {
                        windowTitle = title
                        break
                    }
                }
            }
        }

        if isBrowser(bundleID: bundleID) {
            let info = await BrowserExtractor.info(bundleID: bundleID)
            browserURL = info.url
            isPrivateBrowsing = info.isPrivate

            // Strip browser name suffix from window title to get page title
            let knownSuffixes = [" — Safari", " - Safari", " - Google Chrome",
                                 " - Firefox", " - Microsoft Edge", " - Brave Browser",
                                 " - Brave", " - Arc"]
            var pageTitle = windowTitle
            for suffix in knownSuffixes where windowTitle.hasSuffix(suffix) {
                pageTitle = String(windowTitle.dropLast(suffix.count))
                break
            }
            tabName = pageTitle.isEmpty ? nil : pageTitle
        }

        return CaptureMetadata(
            activeApp: appName,
            bundleID: bundleID,
            windowTitle: windowTitle,
            browserURL: browserURL,
            tabName: tabName,
            displayNumber: 0,
            isPrivateBrowsing: isPrivateBrowsing
        )
    }

    private let knownBrowsers: Set<String> = [
        "com.apple.Safari", "com.google.Chrome", "org.mozilla.firefox",
        "com.microsoft.edgemac", "com.brave.Browser", "com.operasoftware.Opera",
        "company.thebrowser.Browser"
    ]

    private func isBrowser(bundleID: String) -> Bool {
        knownBrowsers.contains(bundleID)
    }

    // MARK: - Image Utilities

    private func perceptualHash(_ image: CGImage) -> UInt64 {
        let size = 8
        let colorSpace = CGColorSpaceCreateDeviceGray()
        var pixels = [UInt8](repeating: 0, count: size * size)
        guard let ctx = CGContext(
            data: &pixels, width: size, height: size,
            bitsPerComponent: 8, bytesPerRow: size,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else { return 0 }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: size, height: size))
        let avg = Double(pixels.reduce(0) { $0 + Int($1) }) / Double(pixels.count)
        var hash: UInt64 = 0
        for (i, p) in pixels.enumerated() where Double(p) > avg {
            hash |= 1 << i
        }
        return hash
    }

    @discardableResult
    private func saveJPEG(_ image: CGImage, to path: String, quality: Double) -> Bool {
        let url = URL(fileURLWithPath: path)
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.jpeg" as CFString, 1, nil) else {
            return false
        }
        CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        return CGImageDestinationFinalize(dest)
    }

    private func thumbnail(from image: CGImage, maxDimension: Int) -> CGImage? {
        let w = image.width, h = image.height
        guard w > 0, h > 0 else { return nil }
        let scale = Double(maxDimension) / Double(max(w, h))
        let tw = max(1, Int(Double(w) * scale))
        let th = max(1, Int(Double(h) * scale))
        let cs = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil, width: tw, height: th,
            bitsPerComponent: 8, bytesPerRow: 0,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: tw, height: th))
        return ctx.makeImage()
    }
}

private struct CaptureMetadata {
    let activeApp: String
    let bundleID: String
    let windowTitle: String
    let browserURL: String?
    let tabName: String?
    let displayNumber: Int
    let isPrivateBrowsing: Bool
}
