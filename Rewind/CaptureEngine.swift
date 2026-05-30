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

    private var captureTask: Task<Void, Never>?
    private var lastFrameHash: UInt64 = 0

    // MARK: - Permission

    func checkPermission() async {
        do {
            _ = try await SCShareableContent.current
            hasPermission = true
        } catch {
            hasPermission = false
        }
    }

    func requestPermission() async {
        // Attempting SCShareableContent triggers the system permission dialog.
        await checkPermission()
    }

    // MARK: - Lifecycle

    func startCapture() {
        guard hasPermission, !isCapturing else { return }
        isCapturing = true
        captureTask = Task.detached(priority: .background) { [weak self] in
            await self?.captureLoop()
        }
    }

    func stopCapture() {
        isCapturing = false
        captureTask?.cancel()
        captureTask = nil
    }

    // MARK: - Capture Loop

    private func captureLoop() async {
        while !Task.isCancelled {
            do {
                try await captureFrame()
            } catch {
                // Permission revoked or error — back off
                try? await Task.sleep(for: .seconds(10))
            }
            try? await Task.sleep(for: .seconds(2))
        }
    }

    private func captureFrame() async throws {
        let privacy = PrivacyManager.shared
        guard !privacy.isPaused else { return }

        let frontApp = NSWorkspace.shared.frontmostApplication
        let bundleID = frontApp?.bundleIdentifier ?? ""

        guard !privacy.shouldExclude(bundleID: bundleID) else { return }

        let content = try await SCShareableContent.current
        guard let display = content.displays.first else { return }

        let excluded = content.applications.filter { app in
            privacy.shouldExclude(bundleID: app.bundleIdentifier)
        }

        let filter = SCContentFilter(display: display, excludingApplications: excluded, exceptingWindows: [])
        let config = SCStreamConfiguration()
        config.width = display.width
        config.height = display.height
        config.scalesToFit = true

        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)

        let hash = perceptualHash(image)
        guard hash != lastFrameHash else { return }
        lastFrameHash = hash

        let metadata = captureMetadata(frontApp: frontApp, content: content)

        guard !privacy.shouldExclude(url: metadata.browserURL) else { return }
        guard !(privacy.excludePrivateBrowsing && metadata.isPrivateBrowsing) else { return }

        await processAndStore(image: image, metadata: metadata)
    }

    // MARK: - Processing

    private func processAndStore(image: CGImage, metadata: CaptureMetadata) async {
        let id = UUID()
        let now = Date()

        let db = Database.shared
        let imagesDir = await db.screenshotsDir()

        let imagePath = imagesDir.appendingPathComponent("\(id.uuidString).jpg").path
        let thumbPath = imagesDir.appendingPathComponent("thumb_\(id.uuidString).jpg").path

        guard saveJPEG(image, to: imagePath, quality: 0.85) else { return }
        let thumb = thumbnail(from: image, maxDimension: 320)
        saveJPEG(thumb ?? image, to: thumbPath, quality: 0.7)

        async let ocrText = OCREngine.extractText(from: image)
        async let embedding = ImageEmbeddingEngine.featurePrint(for: image)

        let (text, fp) = await (ocrText, embedding)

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

        await db.insert(screenshot: screenshot, featurePrint: fp)
        captureCount += 1
        lastCaptureTime = now
    }

    // MARK: - Metadata

    private func captureMetadata(frontApp: NSRunningApplication?, content: SCShareableContent) -> CaptureMetadata {
        let appName = frontApp?.localizedName ?? ""
        let bundleID = frontApp?.bundleIdentifier ?? ""

        var windowTitle = ""
        let browserURL: String? = nil
        var tabName: String? = nil
        let isPrivate = false

        if let pid = frontApp?.processIdentifier {
            let options = CGWindowListOption.optionOnScreenOnly
            if let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] {
                for win in list {
                    if (win[kCGWindowOwnerPID as String] as? Int32) == pid {
                        windowTitle = win[kCGWindowName as String] as? String ?? ""
                        break
                    }
                }
            }

            // Extract URL from browser windows via window title heuristics
            if isBrowser(bundleID: bundleID), windowTitle.contains(" - ") {
                let parts = windowTitle.components(separatedBy: " - ")
                tabName = parts.first
            }
        }

        return CaptureMetadata(
            activeApp: appName,
            bundleID: bundleID,
            windowTitle: windowTitle,
            browserURL: browserURL,
            tabName: tabName,
            displayNumber: 0,
            isPrivateBrowsing: isPrivate
        )
    }

    private func isBrowser(bundleID: String) -> Bool {
        let browsers = ["com.apple.Safari", "com.google.Chrome", "org.mozilla.firefox",
                        "com.microsoft.edgemac", "com.brave.Browser", "com.operasoftware.Opera"]
        return browsers.contains(bundleID)
    }

    // MARK: - Image Utilities

    private func perceptualHash(_ image: CGImage) -> UInt64 {
        let size = 8
        let colorSpace = CGColorSpaceCreateDeviceGray()
        var pixels = [UInt8](repeating: 0, count: size * size)
        guard let ctx = CGContext(
            data: &pixels, width: size, height: size,
            bitsPerComponent: 8, bytesPerRow: size,
            space: colorSpace, bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else { return 0 }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: size, height: size))

        let avg = Double(pixels.reduce(0, { $0 + Int($1) })) / Double(pixels.count)
        var hash: UInt64 = 0
        for (i, p) in pixels.enumerated() {
            if Double(p) > avg { hash |= (1 << i) }
        }
        return hash
    }

    @discardableResult
    private func saveJPEG(_ image: CGImage, to path: String, quality: Double) -> Bool {
        let url = URL(fileURLWithPath: path)
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.jpeg" as CFString, 1, nil) else {
            return false
        }
        let opts: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: quality]
        CGImageDestinationAddImage(dest, image, opts as CFDictionary)
        return CGImageDestinationFinalize(dest)
    }

    private func thumbnail(from image: CGImage, maxDimension: Int) -> CGImage? {
        let w = image.width, h = image.height
        let scale = Double(maxDimension) / Double(max(w, h))
        let tw = Int(Double(w) * scale)
        let th = Int(Double(h) * scale)

        let cs = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil, width: tw, height: th,
            bitsPerComponent: 8, bytesPerRow: 0,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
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
