import SwiftUI

private struct DayGroup: Identifiable {
    let id: String
    let label: String
    let screenshots: [Screenshot]
}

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
                let fmt = DateFormatter()
                fmt.dateStyle = .medium
                fmt.timeStyle = .none
                key = fmt.string(from: ss.timestamp)
            }
            if dict[key] == nil { order.append(key) }
            dict[key, default: []].append(ss)
        }

        return order.compactMap { key -> DayGroup? in
            guard let items = dict[key] else { return nil }
            return DayGroup(id: key, label: key, screenshots: items)
        }
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                ForEach(groups) { group in
                    Section {
                        timelineStrip(items: group.screenshots)
                            .padding(.bottom, 12)
                    } header: {
                        sectionHeader(group.label)
                    }
                }
            }
        }
    }

    private func sectionHeader(_ label: String) -> some View {
        Text(label)
            .font(.headline)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.regularMaterial)
    }

    private func timelineStrip(items: [Screenshot]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(items) { ss in
                    timelineCard(ss)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
    }

    private func timelineCard(_ ss: Screenshot) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            AsyncImage(url: URL(fileURLWithPath: ss.thumbnailPath)) { phase in
                switch phase {
                case .success(let img):
                    img.resizable().aspectRatio(contentMode: .fill)
                default:
                    Rectangle().fill(Color.secondary.opacity(0.1))
                        .overlay(ProgressView().scaleEffect(0.5))
                }
            }
            .frame(width: 160, height: 100)
            .clipped()
            .cornerRadius(8)

            Text(timeLabel(ss.timestamp))
                .font(.caption2)
                .foregroundStyle(.secondary)

            Text(ss.activeApp)
                .font(.caption2.weight(.medium))
                .lineLimit(1)
        }
        .frame(width: 160)
        .onTapGesture { selected = ss }
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(selected?.id == ss.id ? Color.accentColor : Color.clear, lineWidth: 2)
        )
    }

    private func timeLabel(_ date: Date) -> String {
        let fmt = DateFormatter()
        fmt.dateStyle = .none
        fmt.timeStyle = .short
        return fmt.string(from: date)
    }
}
