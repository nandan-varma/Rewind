import SwiftUI

private struct DayGroup: Identifiable {
    let id: String
    let label: String
    let screenshots: [Screenshot]
}

private let shortTimeFormatter: DateFormatter = {
    let f = DateFormatter()
    f.timeStyle = .short
    f.dateStyle = .none
    return f
}()

private let mediumDateFormatter: DateFormatter = {
    let f = DateFormatter()
    f.dateStyle = .medium
    f.timeStyle = .none
    return f
}()

struct TimelineView: View {
    @Binding var selected: Screenshot?
    let screenshots: [Screenshot]

    private var groups: [DayGroup] {
        let cal = Calendar.current
        var dict: [String: [Screenshot]] = [:]
        var order: [String] = []

        for ss in screenshots {
            let key: String
            if cal.isDateInToday(ss.timestamp) {
                key = "Today"
            } else if cal.isDateInYesterday(ss.timestamp) {
                key = "Yesterday"
            } else {
                key = mediumDateFormatter.string(from: ss.timestamp)
            }
            if dict[key] == nil { order.append(key) }
            dict[key, default: []].append(ss)
        }

        return order.compactMap { key in
            dict[key].map { DayGroup(id: key, label: key, screenshots: $0) }
        }
    }

    var body: some View {
        if screenshots.isEmpty {
            emptyState
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                    ForEach(groups) { group in
                        Section {
                            timelineStrip(items: group.screenshots)
                                .padding(.bottom, 16)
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
            Image(systemName: "rectangle.grid.1x2")
                .font(.system(size: 40, weight: .light))
                .foregroundStyle(.secondary)
            Text("No screenshots to display")
                .font(.headline)
            Text("Try adjusting your search query or date filter.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(48)
    }

    private func sectionHeader(_ label: String) -> some View {
        HStack {
            Text(label)
                .font(.subheadline.weight(.semibold))
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.regularMaterial)
    }

    private func timelineStrip(items: [Screenshot]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 10) {
                ForEach(items) { ss in
                    TimelineCard(screenshot: ss, isSelected: selected?.id == ss.id)
                        .onTapGesture { selected = ss }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
    }
}

// MARK: - Timeline Card

private struct TimelineCard: View {
    let screenshot: Screenshot
    let isSelected: Bool
    @State private var isHovered = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            AsyncImage(url: URL(fileURLWithPath: screenshot.thumbnailPath)) { phase in
                switch phase {
                case .success(let img):
                    img.resizable().aspectRatio(contentMode: .fill)
                default:
                    Rectangle()
                        .fill(Color.secondary.opacity(0.1))
                        .overlay(ProgressView().scaleEffect(0.5))
                }
            }
            .frame(width: 180, height: 112)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(isSelected ? Color.accentColor : Color.clear, lineWidth: 2)
            )
            .shadow(color: .black.opacity(isHovered ? 0.12 : 0.06), radius: isHovered ? 6 : 2)
            .animation(.easeInOut(duration: 0.12), value: isHovered)

            VStack(alignment: .leading, spacing: 2) {
                Text(shortTimeFormatter.string(from: screenshot.timestamp))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                Text(screenshot.activeApp.isEmpty ? "Unknown" : screenshot.activeApp)
                    .font(.caption2.weight(.medium))
                    .lineLimit(1)
            }
        }
        .frame(width: 180)
        .onHover { isHovered = $0 }
    }
}
