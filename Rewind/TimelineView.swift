import SwiftUI

// MARK: - Activity Session

private struct ActivitySession: Identifiable {
    let id: String
    let startTime: Date
    let endTime: Date
    let bundleID: String
    let activeApp: String
    let windowTitle: String
    let browserURL: String?
    let representative: Screenshot
    let count: Int

    var duration: TimeInterval {
        max(endTime.timeIntervalSince(startTime), 0)
    }

    var durationLabel: String {
        let mins = Int(duration / 60)
        guard mins >= 1 else { return "" }
        if mins < 60 { return "\(mins) min" }
        let h = mins / 60, m = mins % 60
        return m == 0 ? "\(h)h" : "\(h)h \(m)m"
    }

    var contextLabel: String {
        if let url = browserURL, !url.isEmpty {
            if let host = URL(string: url)?.host {
                return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
            }
            return url
        }
        return windowTitle
    }
}

// MARK: - Day Group

private struct DayGroup: Identifiable {
    let id: String
    let label: String
    let sessions: [ActivitySession]
}

// MARK: - Formatters

private let sessionTimeFormatter: DateFormatter = {
    let f = DateFormatter()
    f.timeStyle = .short
    f.dateStyle = .none
    return f
}()

private let dayLabelFormatter: DateFormatter = {
    let f = DateFormatter()
    f.dateFormat = "EEEE, MMMM d"
    return f
}()

// MARK: - TimelineView

struct TimelineView: View {
    @Binding var selected: Screenshot?
    let screenshots: [Screenshot]

    private var groups: [DayGroup] { buildGroups(screenshots) }

    var body: some View {
        if screenshots.isEmpty {
            emptyState
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                    ForEach(groups) { group in
                        Section {
                            VStack(spacing: 1) {
                                ForEach(group.sessions) { session in
                                    SessionRow(
                                        session: session,
                                        isSelected: selected?.id == session.representative.id,
                                        onSelect: { selected = session.representative }
                                    )
                                }
                            }
                            .padding(.bottom, 8)
                        } header: {
                            sectionHeader(group.label)
                        }
                    }
                }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "clock.arrow.circlepath")
                .font(.system(size: 40, weight: .light))
                .foregroundStyle(.secondary)
            Text("No activity to display")
                .font(.headline)
            Text("Try adjusting your search or date filter.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(48)
    }

    private func sectionHeader(_ label: String) -> some View {
        Text(label)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.primary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)
            .padding(.vertical, 8)
            .background(.regularMaterial)
    }
}

// MARK: - Session Row

private struct SessionRow: View {
    let session: ActivitySession
    let isSelected: Bool
    let onSelect: () -> Void

    @State private var isHovered = false

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            timeColumn
            card
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
        }
        .padding(.leading, 20)
        .contentShape(Rectangle())
        .onTapGesture { onSelect() }
        .onHover { isHovered = $0 }
    }

    // MARK: Time Column

    private var timeColumn: some View {
        VStack(alignment: .trailing, spacing: 2) {
            Text(sessionTimeFormatter.string(from: session.startTime))
                .font(.caption.weight(.medium))
                .monospacedDigit()
                .foregroundStyle(isSelected ? Color.accentColor : Color.primary)
            if !session.durationLabel.isEmpty {
                Text(session.durationLabel)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
        .frame(width: 66, alignment: .trailing)
        .padding(.top, 12)
    }

    // MARK: Card

    private var card: some View {
        HStack(spacing: 12) {
            appIcon
            VStack(alignment: .leading, spacing: 3) {
                Text(session.activeApp.isEmpty ? "Unknown" : session.activeApp)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
                if !session.contextLabel.isEmpty {
                    Text(session.contextLabel)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                if session.count > 1 {
                    Text("\(session.count) screenshots")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }
            Spacer(minLength: 0)
            thumbnail
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(isSelected ? Color.accentColor : Color.clear, lineWidth: 1.5)
        )
        .shadow(
            color: .black.opacity(isHovered || isSelected ? 0.10 : 0.04),
            radius: isHovered ? 6 : 2, x: 0, y: 1
        )
        .animation(.easeInOut(duration: 0.12), value: isHovered)
    }

    private var cardBackground: Color {
        isHovered
            ? Color(nsColor: .selectedControlColor).opacity(0.25)
            : Color(nsColor: .controlBackgroundColor)
    }

    // MARK: App Icon

    private var appIcon: some View {
        Group {
            if let icon = AppIconCache.shared.icon(for: session.bundleID) {
                Image(nsImage: icon).resizable()
            } else {
                Image(systemName: "app.dashed").resizable().foregroundStyle(.secondary)
            }
        }
        .aspectRatio(contentMode: .fit)
        .frame(width: 28, height: 28)
    }

    // MARK: Thumbnail

    private var thumbnail: some View {
        AsyncImage(url: URL(fileURLWithPath: session.representative.thumbnailPath)) { phase in
            switch phase {
            case .success(let img):
                img.resizable().aspectRatio(contentMode: .fill)
            default:
                Rectangle().fill(Color.secondary.opacity(0.1))
            }
        }
        .frame(width: 88, height: 55)
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }
}

// MARK: - Session Builder

private func makeSession(_ screenshots: [Screenshot]) -> ActivitySession {
    let sorted = screenshots.sorted { $0.timestamp < $1.timestamp }
    let first = sorted.first!
    let last = sorted.last!
    return ActivitySession(
        id: first.id.uuidString,
        startTime: first.timestamp,
        endTime: last.timestamp,
        bundleID: first.bundleID,
        activeApp: first.activeApp,
        windowTitle: last.windowTitle,
        browserURL: last.browserURL,
        representative: last,
        count: sorted.count
    )
}

private func buildGroups(_ screenshots: [Screenshot]) -> [DayGroup] {
    guard !screenshots.isEmpty else { return [] }

    let maxGap: TimeInterval = 300  // 5 min gap = new session
    let cal = Calendar.current
    let chrono = screenshots.sorted { $0.timestamp < $1.timestamp }

    // Cluster into sessions
    var sessions: [ActivitySession] = []
    var bucket: [Screenshot] = []

    for ss in chrono {
        if bucket.isEmpty {
            bucket = [ss]
        } else {
            let prev = bucket.last!
            let gap = ss.timestamp.timeIntervalSince(prev.timestamp)
            if ss.bundleID == prev.bundleID && gap <= maxGap {
                bucket.append(ss)
            } else {
                sessions.append(makeSession(bucket))
                bucket = [ss]
            }
        }
    }
    if !bucket.isEmpty { sessions.append(makeSession(bucket)) }

    // Newest first
    sessions.reverse()

    // Group by day
    var dayMap: [String: [ActivitySession]] = [:]
    var dayOrder: [String] = []

    for session in sessions {
        let key: String
        if cal.isDateInToday(session.startTime) { key = "__today" }
        else if cal.isDateInYesterday(session.startTime) { key = "__yesterday" }
        else { key = dayLabelFormatter.string(from: session.startTime) }

        if dayMap[key] == nil { dayOrder.append(key) }
        dayMap[key, default: []].append(session)
    }

    return dayOrder.compactMap { key -> DayGroup? in
        guard let ss = dayMap[key] else { return nil }
        let label: String
        switch key {
        case "__today":
            label = "Today · \(dayLabelFormatter.string(from: Date()))"
        case "__yesterday":
            let y = cal.date(byAdding: .day, value: -1, to: Date())!
            label = "Yesterday · \(dayLabelFormatter.string(from: y))"
        default:
            label = key
        }
        return DayGroup(id: key, label: label, sessions: ss)
    }
}
