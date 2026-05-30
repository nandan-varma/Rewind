import Foundation
import AppKit

enum BrowserExtractor {
    private static let scriptQueue = DispatchQueue(label: "com.rewind.applescript", qos: .userInitiated)

    struct BrowserInfo {
        let url: String?
        let isPrivate: Bool
    }

    static func info(bundleID: String) async -> BrowserInfo {
        guard let appName = scriptingName(for: bundleID) else { return BrowserInfo(url: nil, isPrivate: false) }

        return await withCheckedContinuation { continuation in
            scriptQueue.async {
                let rawURL = executeScript(urlScript(appName: appName, isSafari: bundleID == "com.apple.Safari"))
                let url = rawURL?.trimmingCharacters(in: .whitespacesAndNewlines)
                    .nilIfEmpty

                var isPrivate = false
                if supportsIncognitoQuery(bundleID: bundleID) {
                    let mode = executeScript(modeScript(appName: appName))
                        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    isPrivate = mode == "incognito"
                }

                continuation.resume(returning: BrowserInfo(url: url, isPrivate: isPrivate))
            }
        }
    }

    // MARK: - Scripts

    private static func urlScript(appName: String, isSafari: Bool) -> String {
        if isSafari {
            return """
            tell application "Safari"
                try
                    return URL of current tab of front window
                on error
                    return ""
                end try
            end tell
            """
        }
        return """
        tell application "\(appName)"
            try
                return URL of active tab of front window
            on error
                return ""
            end try
        end tell
        """
    }

    private static func modeScript(appName: String) -> String {
        """
        tell application "\(appName)"
            try
                return mode of front window
            on error
                return "normal"
            end try
        end tell
        """
    }

    private static func executeScript(_ source: String) -> String? {
        var error: NSDictionary?
        return NSAppleScript(source: source)?.executeAndReturnError(&error).stringValue
    }

    // MARK: - Metadata

    private static func scriptingName(for bundleID: String) -> String? {
        switch bundleID {
        case "com.apple.Safari":                return "Safari"
        case "com.google.Chrome":               return "Google Chrome"
        case "com.brave.Browser":               return "Brave Browser"
        case "com.microsoft.edgemac":           return "Microsoft Edge"
        case "company.thebrowser.Browser":      return "Arc"
        default:                                return nil
        }
    }

    private static func supportsIncognitoQuery(bundleID: String) -> Bool {
        switch bundleID {
        case "com.google.Chrome", "com.brave.Browser",
             "com.microsoft.edgemac", "company.thebrowser.Browser":
            return true
        default:
            return false
        }
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
