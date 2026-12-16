import AppKit
import SwiftUI

struct DashboardView: View {
    @EnvironmentObject var model: StatusModel

    var body: some View {
        VStack(spacing: 24) {
            header
            VStack(spacing: 12) {
                HStack(spacing: 12) {
                    SessionsTile(sessions: model.sessions, now: model.now)
                    MeetingTile(meetings: model.meetings, access: model.calendarAccess, now: model.now)
                        .onTapGesture { AppActivator.activate(bundleIDs: AppActivator.outlookIDs) }
                }
                HStack(spacing: 12) {
                    MessagesTile(slack: model.slack, teams: model.teams, trusted: model.accessibilityTrusted,
                                 slackConversations: model.slackUnread, slackLiveState: model.slackLiveState)
                        .modifier(PersonMessageGlow(active: model.personMessageWaiting))
                    FlipCard(flipped: model.showHackerNews) {
                        GitHubTile(result: model.gitHub, error: model.gitHubError, now: model.now)
                    } back: {
                        HackerNewsTile(stories: model.hackerNews, error: model.hackerNewsError)
                    }
                }
            }
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // Sits inside the top padding, so the tiles do not move when it appears.
        .overlay(alignment: .top) {
            if model.personMessageWaiting {
                PersonMessageBand()
                    .frame(height: 28)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.6), value: model.personMessageWaiting)
        .background(Theme.background)
        .foregroundStyle(.white)
        .preferredColorScheme(.dark)
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 24) {
            Spacer()
            Text(model.now, format: .dateTime.weekday(.wide).month(.wide).day())
                .font(.system(size: 28, weight: .medium))
                .foregroundStyle(.secondary)
            Text(model.now, format: .dateTime.hour().minute())
                .font(.system(size: 56, weight: .semibold, design: .rounded))
                .monospacedDigit()
        }
    }
}

private struct Tile<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(title.uppercased())
                .font(.system(size: 20, weight: .semibold))
                .tracking(2)
                .foregroundStyle(.secondary)
            content
            Spacer(minLength: 0)
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 24).fill(Theme.tile))
        .contentShape(RoundedRectangle(cornerRadius: 24))
    }
}

/// Band across the top edge of the window while a Slack message from a person
/// is unread: soft colour blobs that drift left to right and slowly change hue.
private struct PersonMessageBand: View {
    private struct Blob {
        let start: Double      // starting position, fraction of the width
        let speed: Double      // widths per second
        let radius: Double     // fraction of the width
        let hue: Double        // starting hue, 0...1
        let hueSpeed: Double   // hue turns per second
        let height: Double     // vertical position, 0...1
    }

    // @State keeps one random set for the life of the view.
    @State private var blobs: [Blob] = (0..<7).map { _ in
        Blob(start: .random(in: 0..<1.4), speed: .random(in: 0.035...0.085),
             radius: .random(in: 0.18...0.43), hue: .random(in: 0..<1),
             hueSpeed: .random(in: 0.02...0.09), height: .random(in: 0...1))
    }

    var body: some View {
        TimelineView(.animation) { context in
            Canvas { canvas, size in
                let t = context.date.timeIntervalSinceReferenceDate
                let rect = Path(CGRect(origin: .zero, size: size))
                canvas.blendMode = .plusLighter
                for blob in blobs {
                    let x = ((blob.start + t * blob.speed).truncatingRemainder(dividingBy: 1.4) - 0.2) * size.width
                    let hue = (blob.hue + t * blob.hueSpeed).truncatingRemainder(dividingBy: 1)
                    let color = Color(hue: hue, saturation: 0.8, brightness: 0.9)
                    let center = CGPoint(x: x, y: size.height * (0.3 + 0.4 * blob.height))
                    canvas.fill(rect, with: .radialGradient(Gradient(colors: [color.opacity(0.8), color.opacity(0)]),
                                                            center: center, startRadius: 0,
                                                            endRadius: blob.radius * size.width))
                }
            }
        }
        .allowsHitTesting(false)
    }
}

/// Soft orange halo around a tile, pulsing slowly, while a Slack message from a
/// person is unread.
private struct PersonMessageGlow: ViewModifier {
    let active: Bool
    private let period = 4.0

    func body(content: Content) -> some View {
        if active {
            TimelineView(.animation) { context in
                let t = context.date.timeIntervalSinceReferenceDate
                let pulse = (sin(t * 2 * .pi / period) + 1) / 2
                content
                    .shadow(color: Theme.orange.opacity(0.1 + 0.25 * pulse), radius: 7 * pulse)
            }
        } else {
            content
        }
    }
}

/// Slack and Teams side by side in one tile. Tapping a column activates that app.
private struct MessagesTile: View {
    let slack: DockBadgeReader.Badge
    let teams: DockBadgeReader.Badge
    let trusted: Bool
    let slackConversations: [SlackUnread]
    let slackLiveState: SlackLiveClient.State

    var body: some View {
        Tile(title: "Messages") {
            if !trusted {
                Message("Grant Accessibility access in System Settings > Privacy & Security > Device Control and Data Access.")
            } else {
                HStack(alignment: .top, spacing: 32) {
                    BadgeColumn(title: "Slack", badge: slack, conversations: slackConversations,
                                liveState: slackLiveState)
                        .onTapGesture { AppActivator.activate(bundleIDs: StatusModel.slackIDs) }
                    Divider().overlay(Color.white.opacity(0.15))
                    BadgeColumn(title: "Teams", badge: teams)
                        .onTapGesture { AppActivator.activate(bundleIDs: StatusModel.teamsIDs) }
                }
            }
        }
    }
}

private struct BadgeColumn: View {
    let title: String
    let badge: DockBadgeReader.Badge
    var conversations: [SlackUnread] = []
    var liveState: SlackLiveClient.State = .notConfigured

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.system(size: 28, weight: .semibold))
            switch badge {
            case .notRunning:
                Message("Not running")
            case .none:
                BigText("0", color: Theme.green)
            case .label(let text):
                BigText(text == "•" ? "New" : text, color: Theme.orange)
                ForEach(conversations.prefix(3)) { conversation in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(conversation.title)
                            .font(.system(size: 22, weight: .medium))
                            .lineLimit(1)
                        Spacer(minLength: 0)
                        Text(shortTime(conversation.latest))
                            .font(.system(size: 18))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                }
            }
            if case .failed(let reason) = liveState {
                Message("Slack live events: \(reason)")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .contentShape(Rectangle())
    }
}

/// Shows `front`, or `back` after a 180° turn around the vertical axis.
private struct FlipCard<Front: View, Back: View>: View {
    let flipped: Bool
    @ViewBuilder let front: Front
    @ViewBuilder let back: Back

    var body: some View {
        ZStack {
            front
                .opacity(flipped ? 0 : 1)
                .allowsHitTesting(!flipped)
            back
                .rotation3DEffect(.degrees(180), axis: (x: 0, y: 1, z: 0))
                .opacity(flipped ? 1 : 0)
                .allowsHitTesting(flipped)
        }
        .rotation3DEffect(.degrees(flipped ? 180 : 0), axis: (x: 0, y: 1, z: 0), perspective: 0.3)
    }
}

/// Open GitHub pull requests: review requested from the user, authored by the
/// user, and assigned to the user (when not already listed). Shows as many rows
/// as fit; clicking a row opens the pull request in the default browser.
private struct GitHubTile: View {
    let result: GitHubReader.Result?
    let error: String?
    let now: Date
    private let headerHeight: CGFloat = 40
    private let rowHeight: CGFloat = 40

    private enum Line: Identifiable {
        case header(String, Int)
        case empty(String)
        case pullRequest(GitHubReader.PullRequest)

        var id: String {
            switch self {
            case .header(let title, _): return "header " + title
            case .empty(let section): return "empty " + section
            case .pullRequest(let pr): return pr.url.absoluteString
            }
        }
    }

    var body: some View {
        Tile(title: "GitHub") {
            if let result {
                GeometryReader { geometry in
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(fitting(lines(result), height: geometry.size.height)) { line in
                            view(line)
                        }
                    }
                }
                if let error { Message("GitHub: \(error)") }
            } else {
                Message(error.map { "GitHub: \($0)" } ?? "Loading…")
            }
        }
    }

    private func lines(_ result: GitHubReader.Result) -> [Line] {
        var lines: [Line] = []
        func section(_ title: String, _ prs: [GitHubReader.PullRequest], showWhenEmpty: Bool) {
            guard showWhenEmpty || !prs.isEmpty else { return }
            lines.append(.header(title, prs.count))
            lines.append(contentsOf: prs.isEmpty ? [.empty(title)] : prs.map(Line.pullRequest))
        }
        section("Review requested", result.reviewRequested, showWhenEmpty: true)
        section("Mine", result.authored, showWhenEmpty: true)
        section("Assigned", result.assigned, showWhenEmpty: false)
        return lines
    }

    /// Lines that fit in `height`. A section header is not shown without at least one line under it.
    private func fitting(_ lines: [Line], height: CGFloat) -> [Line] {
        var used: CGFloat = 0
        var shown: [Line] = []
        for line in lines {
            let size: CGFloat
            if case .header = line { size = headerHeight + rowHeight } else { size = rowHeight }
            if used + size > height { break }
            if case .header = line { used += headerHeight } else { used += rowHeight }
            shown.append(line)
        }
        return shown
    }

    @ViewBuilder
    private func view(_ line: Line) -> some View {
        switch line {
        case .header(let title, let count):
            Text("\(title) · \(count)")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(height: headerHeight, alignment: .bottomLeading)
        case .empty:
            Text("None")
                .font(.system(size: 22))
                .foregroundStyle(.secondary)
                .frame(height: rowHeight)
        case .pullRequest(let pr):
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(pr.reference)
                    .font(.system(size: 18))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .fixedSize()
                Text(pr.title)
                    .font(.system(size: 22, weight: .medium))
                    .lineLimit(1)
                Spacer(minLength: 0)
                if let status = pr.status {
                    StatusPill(label(status), fill: color(status), size: 16)
                        .fixedSize()
                }
                Text(age(pr.updated))
                    .font(.system(size: 18))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .frame(width: 44, alignment: .trailing)
            }
            .frame(height: rowHeight)
            .contentShape(Rectangle())
            .onTapGesture { NSWorkspace.shared.open(pr.url) }
        }
    }

    private func label(_ status: GitHubReader.PullRequest.Status) -> String {
        switch status {
        case .draft: return "Draft"
        case .checksFailing: return "Checks failing"
        case .changesRequested: return "Changes requested"
        case .conflict: return "Conflict"
        case .reviewRequired: return "Review required"
        case .approved: return "Approved"
        }
    }

    private func color(_ status: GitHubReader.PullRequest.Status) -> Color {
        switch status {
        case .draft: return Theme.gray
        case .checksFailing, .changesRequested: return Theme.red
        case .conflict, .reviewRequired: return Theme.orange
        case .approved: return Theme.green
        }
    }

    /// Time since the last update, e.g. "5m", "3h", "2d".
    private func age(_ date: Date) -> String {
        let s = Int(now.timeIntervalSince(date))
        if s < 3600 { return "\(max(s, 0) / 60)m" }
        if s < 86400 { return "\(s / 3600)h" }
        return "\(s / 86400)d"
    }
}

/// Hacker News top 10 of the past 24 hours, most points first. The title opens the
/// Hacker News discussion; the source opens the article.
private struct HackerNewsTile: View {
    let stories: [HackerNewsReader.Story]
    let error: String?
    private let rowHeight: CGFloat = 46

    var body: some View {
        Tile(title: "Hacker News") {
            if stories.isEmpty {
                Message(error.map { "Hacker News: \($0)" } ?? "Loading…")
            } else {
                GeometryReader { geometry in
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(stories.prefix(max(1, Int(geometry.size.height / rowHeight)))) { story in
                            row(story)
                        }
                    }
                }
            }
        }
    }

    private func row(_ story: HackerNewsReader.Story) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(story.title)
                .font(.system(size: 22, weight: .medium))
                .lineLimit(1)
                .onTapGesture { NSWorkspace.shared.open(story.discussionURL) }
            if let source = story.source, let url = story.url {
                Text(source)
                    .font(.system(size: 16))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .layoutPriority(-1)
                    .onTapGesture { NSWorkspace.shared.open(url) }
            }
            Spacer(minLength: 0)
            Text("\(story.points)/\(story.comments)")
                .font(.system(size: 18))
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .fixedSize()
        }
        .frame(height: rowHeight)
    }
}

private struct MeetingTile: View {
    let meetings: [CalendarReader.Meeting]
    let access: CalendarReader.Access
    let now: Date

    var body: some View {
        Tile(title: "Next meetings") {
            switch access {
            case .unknown:
                Message("Requesting calendar access…")
            case .denied:
                Message("Grant Calendar access in System Settings > Privacy & Security > Calendars.")
            case .granted:
                if let meeting = meetings.first {
                    Text(meeting.title)
                        .font(.system(size: 44, weight: .semibold))
                        .lineLimit(2)
                    Text(when(meeting))
                        .font(.system(size: 32, weight: .medium))
                        .monospacedDigit()
                    if let relative = relative(meeting) {
                        StatusPill(relative, fill: color(meeting), size: 28)
                    }
                    ForEach(Array(meetings.dropFirst().enumerated()), id: \.offset) { _, later in
                        Divider().overlay(Color.white.opacity(0.15))
                        VStack(alignment: .leading, spacing: 4) {
                            Text(later.title)
                                .font(.system(size: 26, weight: .medium))
                                .lineLimit(1)
                            Text(when(later))
                                .font(.system(size: 20))
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                    }
                } else {
                    Message("No meetings in the next 7 days")
                }
            }
        }
    }

    /// e.g. "Monday 9:30 - 10:20".
    private func when(_ m: CalendarReader.Meeting) -> String {
        "\(m.start.formatted(.dateTime.weekday(.wide))) \(time(m.start)) - \(time(m.end))"
    }

    private func time(_ date: Date) -> String { shortTime(date) }

    /// Countdown for meetings in progress or later today; nil for other days.
    private func relative(_ m: CalendarReader.Meeting) -> String? {
        if m.start <= now { return "Now" }
        let minutes = Int(m.start.timeIntervalSince(now) / 60)
        if minutes < 60 { return "in \(minutes) min" }
        if !Calendar.current.isDate(m.start, inSameDayAs: now) { return nil }
        return "in \(minutes / 60) h \(minutes % 60) min"
    }

    private func color(_ m: CalendarReader.Meeting) -> Color {
        let seconds = m.start.timeIntervalSince(now)
        if seconds <= 0 { return Theme.red }
        if seconds <= 10 * 60 { return Theme.orange }
        return Theme.green
    }
}

private struct SessionsTile: View {
    let sessions: [ClaudeSessionReader.Session]
    let now: Date

    var body: some View {
        Tile(title: "Claude") {
            if sessions.isEmpty {
                Message("No active sessions")
            } else {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(sessions.prefix(8)) { session in
                        HStack(spacing: 14) {
                            Circle().fill(color(session.state)).frame(width: 18, height: 18)
                            Text(session.name)
                                .font(.system(size: 28, weight: .medium))
                                .lineLimit(1)
                            Spacer()
                            StatusPill(label(session.state), fill: color(session.state), size: 22)
                            Text(age(session.updated))
                                .font(.system(size: 20))
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                                .frame(width: 80, alignment: .trailing)
                        }
                        .contentShape(Rectangle())
                        .onTapGesture { AppActivator.activate(appPath: session.appPath) }
                    }
                    if sessions.count > 8 {
                        Message("+\(sessions.count - 8) more")
                    }
                }
            }
        }
    }

    private func label(_ state: String) -> String {
        switch state {
        case "waiting": return "Needs input"
        case "working": return "Working"
        case "idle": return "Idle"
        case "error": return "Error"
        default: return state
        }
    }

    private func color(_ state: String) -> Color {
        switch state {
        case "waiting": return Theme.orange
        case "working": return Theme.blue
        case "error": return Theme.red
        default: return Theme.gray
        }
    }

    private func age(_ date: Date) -> String {
        let s = Int(now.timeIntervalSince(date))
        if s < 60 { return "\(s)s" }
        if s < 3600 { return "\(s / 60)m" }
        return "\(s / 3600)h"
    }
}

private struct BigText: View {
    let text: String
    let color: Color
    init(_ text: String, color: Color) { self.text = text; self.color = color }

    var body: some View {
        Text(text)
            .font(.system(size: 96, weight: .bold, design: .rounded))
            .foregroundStyle(color)
            .monospacedDigit()
    }
}

private struct Message: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.system(size: 24))
            .foregroundStyle(.secondary)
    }
}

/// White label on a colored capsule. Used for state colors whose contrast
/// against the navy tile is too low for colored text (red, blue).
private struct StatusPill: View {
    let text: String
    let fill: Color
    let size: CGFloat
    init(_ text: String, fill: Color, size: CGFloat) { self.text = text; self.fill = fill; self.size = size }

    var body: some View {
        Text(text)
            .font(.system(size: size, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, size * 0.6)
            .padding(.vertical, size * 0.2)
            .background(Capsule().fill(fill))
    }
}

/// Hour and minute without leading zero or AM/PM, e.g. "9:30".
/// Uses the 12- or 24-hour clock of the current locale.
private func shortTime(_ date: Date) -> String {
    shortTimeFormatter.string(from: date)
}

private let shortTimeFormatter: DateFormatter = {
    let uses12Hour = DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: .current)?.contains("a") ?? false
    let formatter = DateFormatter()
    formatter.dateFormat = uses12Hour ? "h:mm" : "H:mm"
    return formatter
}()
