// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// The Meeting page as it draws one moment of a call, from values only, so
/// tests can render it without the engine. Top to bottom: the status row,
/// the engine's problem if any, the line to say (two lines at most), the
/// call's important points in two columns, the brief when a pack exists,
/// and one dimmed line each for the newest earlier card and next step.
struct NotchMeetingPage: View {
    let size: CGSize
    let meeting: CallCoachMeeting
    let connection: CallCoachConnection
    let isLive: Bool
    let hidesFromCaptures: Bool
    /// The engine's address, shown while nothing answers there.
    let address: String

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            statusRow
            if showsProblem {
                problemLine
            }
            if let current = meeting.current {
                sayLine(current)
            } else if meeting.points.isEmpty {
                if let brief = meeting.brief, !brief.isEmpty, connection == .connected {
                    briefHero(brief)
                } else {
                    waiting
                }
            }
            if !meeting.points.isEmpty {
                pointsGrid
            }
            if meeting.current != nil || !meeting.points.isEmpty {
                // What is left below the points: the brief, then the newest
                // earlier line and next step, dropped from the bottom up
                // where the island has no room for them.
                ViewThatFits(in: .vertical) {
                    footer(earlier: true, next: true)
                    footer(earlier: true, next: false)
                    footer(earlier: false, next: false)
                    Color.clear.frame(height: 0)
                }
                .frame(maxHeight: .infinity, alignment: .top)
            }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    // MARK: Status

    private var statusRow: some View {
        HStack(spacing: 6) {
            Circle().fill(connectionColor).frame(width: 7, height: 7)
            Text(connectionLabel).font(.system(size: 11, weight: .semibold))
            if let now = meeting.now {
                Text(verbatim: "\(now.at)  \(now.text)")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.6))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            Spacer(minLength: 4)
            if isLive && hidesFromCaptures {
                Label("Hidden from captures", systemImage: "eye.slash")
                    .labelStyle(.titleAndIcon)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.white.opacity(0.55))
                    .help("Screenshots, recordings and screen shares leave the island out while the meeting is live.")
            }
        }
    }

    /// The engine said something went wrong: it stays above the cards, even
    /// while a line is up, until the engine says otherwise.
    private var showsProblem: Bool {
        connection == .connected && meeting.status.isError
    }

    private var problemLine: some View {
        let text = meeting.status.problem.isEmpty ? "The call coach hit a problem. Run: coach doctor" : meeting.status.problem
        return HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 11))
            Text(verbatim: text).font(.system(size: 12, weight: .semibold)).lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
                .help(text)
        }
        .foregroundStyle(.orange)
        .padding(.horizontal, 8).padding(.vertical, 5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.orange.opacity(0.14), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
    }

    private var connectionLabel: String {
        switch connection {
        case .off: return "Meeting page is off"
        case .connecting: return "Connecting to the coach"
        case .connected:
            switch meeting.status.state {
            case CallCoachStatus.stateEnded: return "Call ended"
            case CallCoachStatus.stateIdle: return "Standing by"
            case CallCoachStatus.stateError: return "Coach problem"
            default: return "Live"
            }
        case .reconnecting: return "Reconnecting"
        case .engineOff: return "Engine off"
        }
    }

    private var connectionColor: Color {
        switch connection {
        case .connected:
            switch meeting.status.state {
            case CallCoachStatus.stateEnded, CallCoachStatus.stateIdle: return .gray
            case CallCoachStatus.stateError: return .orange
            default: return .green
            }
        case .connecting, .reconnecting: return .yellow
        case .engineOff, .off: return .gray
        }
    }

    // MARK: The line to say

    /// The tag and time lead the line, so the line itself starts at the top.
    private func sayLine(_ card: CallCoachCard) -> some View {
        HStack(alignment: .top, spacing: 7) {
            VStack(alignment: .leading, spacing: 2) {
                NotchMeetingTag(text: NotchMeetingKinds.cardLabel(card.kind), color: NotchMeetingKinds.cardColor(card.kind))
                Text(verbatim: card.at).font(.system(size: 9).monospacedDigit()).foregroundStyle(.white.opacity(0.45))
            }
            .frame(width: NotchMeetingTag.columnWidth, alignment: .leading)
            .padding(.top, 3)
            Text(verbatim: card.say)
                .font(.system(size: 15, weight: .semibold))
                .lineLimit(2)
                .truncationMode(.tail)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
                .help(card.note.isEmpty ? card.say : card.say + "\n\n" + card.note)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .id(card.id)
        .transition(.opacity)
        .animation(.easeOut(duration: 0.2), value: card.id)
    }

    private var waiting: some View {
        VStack(spacing: 6) {
            Spacer(minLength: 0)
            Image(systemName: connection == .engineOff ? "powerplug" : "person.wave.2").font(.title2)
                .foregroundStyle(standingBy ? .white.opacity(0.5) : .white)
            Text(waitingMessage).font(.system(size: 13, weight: .medium)).multilineTextAlignment(.center)
                .foregroundStyle(standingBy ? .white.opacity(0.55) : .white)
            if connection == .engineOff || connection == .off {
                Text(verbatim: address)
                    .font(.system(size: 10).monospaced()).foregroundStyle(.white.opacity(0.45))
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// The always-on engine runs, but no call is being recorded.
    private var standingBy: Bool {
        connection == .connected && meeting.status.isIdle
    }

    private var waitingMessage: String {
        switch connection {
        case .off: return "Turn on the Meeting page in Notch settings."
        case .engineOff: return "Engine not running. Run: coach doctor"
        case .connecting, .reconnecting: return "Reaching the call coach…"
        case .connected where meeting.status.isIdle:
            return meeting.status.message.isEmpty ? "Coach on, waiting for a call" : meeting.status.message
        case .connected where meeting.status.isError:
            // The problem line above already carries the message.
            return "Lines show here again once the coach is back."
        case .connected:
            return meeting.status.message.isEmpty ? "Listening. Lines show here when the coach has one." : meeting.status.message
        }
    }

    // MARK: Points

    /// Two dense columns, filled row by row in the engine's order.
    private var pointsGrid: some View {
        let points = Array(meeting.points.prefix(CallCoachPoint.shownLimit))
        return LazyVGrid(columns: [GridItem(.flexible(), spacing: 12, alignment: .topLeading),
                                   GridItem(.flexible(), spacing: 12, alignment: .topLeading)],
                         alignment: .leading, spacing: 5) {
            ForEach(Array(points.enumerated()), id: \.offset) { _, point in
                pointRow(point)
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 6)
        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private func pointRow(_ point: CallCoachPoint) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            NotchMeetingTag(text: point.tag, color: NotchMeetingKinds.pointColor(point.kind))
                .frame(width: NotchMeetingTag.columnWidth, alignment: .leading)
            Text(verbatim: point.text)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.white.opacity(0.92))
                .lineLimit(2)
                .truncationMode(.tail)
                .fixedSize(horizontal: false, vertical: true)
                .help(point.text)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: Brief

    /// Before the first card or point the brief is what Steven needs, so it
    /// takes the place of the waiting message; the status message stays, small.
    private func briefHero(_ brief: CallCoachBrief) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if let title = brief.title, !title.isEmpty {
                Text(verbatim: title).font(.system(size: 18, weight: .semibold)).lineLimit(2)
                    .help(title)
            }
            // One line each: the engine's people can be whole sentences.
            let people = brief.people ?? []
            ForEach(Array(people.prefix(3).enumerated()), id: \.offset) { index, person in
                Label(person, systemImage: "person").font(.system(size: 13)).lineLimit(1)
                    .opacity(index == 0 ? 1 : 0.85).help(person)
            }
            if people.count > 3 {
                Text(verbatim: "+\(people.count - 3) more").font(.system(size: 11)).foregroundStyle(.white.opacity(0.5))
                    .help(people.dropFirst(3).joined(separator: "\n"))
            }
            if let goal = brief.goal, !goal.isEmpty {
                Label(goal, systemImage: "target")
                    .font(.system(size: 13)).lineLimit(3).help(goal)
            }
            let open = brief.open ?? []
            ForEach(Array(open.prefix(4).enumerated()), id: \.offset) { _, item in
                Text(verbatim: "• " + item).font(.system(size: 12)).foregroundStyle(.white.opacity(0.8))
                    .lineLimit(1).help(item)
            }
            if open.count > 4 {
                Text(verbatim: "+\(open.count - 4) more").font(.system(size: 11)).foregroundStyle(.white.opacity(0.5))
                    .help(open.dropFirst(4).joined(separator: "\n"))
            }
            Spacer(minLength: 0)
            Text(waitingMessage).font(.system(size: 10)).foregroundStyle(.white.opacity(0.45)).lineLimit(1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// The brief once the call is running: who and what, one line each.
    private func briefStrip(_ brief: CallCoachBrief) -> some View {
        let people = (brief.people ?? []).joined(separator: " · ")
        let head = [brief.title ?? "", people].filter { !$0.isEmpty }.joined(separator: "  ·  ")
        let open = (brief.open ?? []).joined(separator: " · ")
        return VStack(alignment: .leading, spacing: 2) {
            if !head.isEmpty {
                Label { Text(verbatim: head).lineLimit(1) } icon: { Image(systemName: "person.2") }
                    .help(head)
            }
            if let goal = brief.goal, !goal.isEmpty {
                Label { Text(verbatim: goal).lineLimit(1) } icon: { Image(systemName: "target") }
                    .help(goal)
            }
            if !open.isEmpty {
                Label { Text(verbatim: open).lineLimit(1) } icon: { Image(systemName: "circle.dotted") }
                    .help((brief.open ?? []).joined(separator: "\n"))
            }
        }
        .font(.system(size: 10.5))
        .foregroundStyle(.white.opacity(0.62))
        .labelStyle(NotchMeetingCompactLabelStyle())
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Earlier cards and next steps

    /// The brief when a pack exists, then the newest earlier card, a
    /// correction first so a wrong line is never missed, and the newest
    /// question or next step: one dimmed line each.
    private func footer(earlier showsEarlier: Bool, next showsNext: Bool) -> some View {
        let earlier = showsEarlier ? meeting.corrections.first ?? meeting.earlier.first : nil
        let next = showsNext ? meeting.asksAndNextSteps.first : nil
        return VStack(alignment: .leading, spacing: 7) {
            if let brief = meeting.brief, !brief.isEmpty {
                briefStrip(brief)
            }
            if earlier != nil || next != nil {
                VStack(alignment: .leading, spacing: 3) {
                    if let earlier { oneLine(earlier, flagged: earlier.kind == CallCoachCard.correction) }
                    if let next { oneLine(next, flagged: false) }
                }
            }
        }
    }

    private func oneLine(_ card: CallCoachCard, flagged: Bool) -> some View {
        let replaced = meeting.replacedIDs.contains(card.id)
        let text = card.say.isEmpty ? card.note : card.say
        return HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(verbatim: NotchMeetingKinds.cardLabel(card.kind))
                .font(.system(size: 8.5, weight: .bold))
                .foregroundStyle(NotchMeetingKinds.cardColor(card.kind))
                .frame(width: NotchMeetingTag.columnWidth, alignment: .leading)
            Text(verbatim: card.at).font(.system(size: 9.5).monospacedDigit()).foregroundStyle(.white.opacity(0.45))
            Text(verbatim: text)
                .font(.system(size: 11, weight: flagged ? .semibold : .regular))
                .strikethrough(replaced)
                .lineLimit(1)
                .truncationMode(.tail)
                .help(text)
        }
        .opacity(flagged ? 0.9 : replaced ? 0.35 : 0.55)
    }
}

/// A tiny colored tag before a line or a point.
struct NotchMeetingTag: View {
    /// Wide enough for the longest point tag, so the points line up.
    static let columnWidth: CGFloat = 50
    let text: String
    let color: Color

    var body: some View {
        Text(verbatim: text)
            .font(.system(size: 8.5, weight: .heavy))
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 4).padding(.vertical, 1.5)
            .background(color.opacity(0.88), in: RoundedRectangle(cornerRadius: 3, style: .continuous))
            .foregroundStyle(.black)
    }
}

/// Icon and text close together, the icon in a fixed column.
private struct NotchMeetingCompactLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            configuration.icon.frame(width: 12)
            configuration.title
        }
    }
}

/// Names and colors for the engine's card and point kinds.
enum NotchMeetingKinds {
    static func cardLabel(_ kind: String) -> String {
        switch kind {
        case "answer": return "ANSWER"
        case CallCoachCard.ask: return "ASK"
        case CallCoachCard.warn: return "CAREFUL"
        case CallCoachCard.nextStep: return "NEXT"
        case CallCoachCard.correction: return "FIX"
        default: return kind.uppercased()
        }
    }

    static func cardColor(_ kind: String) -> Color {
        switch kind {
        case "answer": return Color(red: 0.45, green: 0.72, blue: 1)
        case CallCoachCard.ask: return Color(red: 0.4, green: 0.85, blue: 0.8)
        case CallCoachCard.warn: return .orange
        case CallCoachCard.nextStep: return Color(red: 0.5, green: 0.85, blue: 0.5)
        case CallCoachCard.correction: return Color(red: 1, green: 0.45, blue: 0.4)
        default: return .gray
        }
    }

    static func pointColor(_ kind: String) -> Color {
        switch kind.lowercased() {
        case CallCoachPoint.decided: return Color(red: 0.42, green: 0.86, blue: 0.5)
        case CallCoachPoint.asked: return Color(red: 0.45, green: 0.75, blue: 1)
        case CallCoachPoint.open: return Color(red: 1, green: 0.85, blue: 0.35)
        case CallCoachPoint.risk: return Color(red: 1, green: 0.5, blue: 0.42)
        case CallCoachPoint.owe: return Color(red: 0.8, green: 0.6, blue: 1)
        case CallCoachPoint.number: return Color(red: 0.4, green: 0.88, blue: 0.85)
        default: return Color(white: 0.7)
        }
    }
}

/// One chip of the row under the closed island: a symbol and a name, white
/// when chosen. The Meeting chip adds a green dot while a call is live.
struct NotchActivityChipLabel: View {
    let symbol: String
    let title: String
    let chosen: Bool
    var live = false

    var body: some View {
        HStack(spacing: 6) {
            if live {
                Circle().fill(Color.green).frame(width: 6, height: 6)
            }
            Image(systemName: symbol)
            Text(title).lineLimit(1).minimumScaleFactor(0.8)
        }
        .font(.system(size: 12, weight: .medium))
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity)
        .frame(height: NotchActivityPickerLayout.rowHeight)
        .foregroundStyle(chosen ? Color.black : Color.white)
    }
}
