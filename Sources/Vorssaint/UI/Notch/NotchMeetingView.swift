// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// The Meeting page: the line to say now, big, with the engine's `now` line
/// above it; earlier cards dimmed below, corrections first; the call brief;
/// and the questions to raise and next steps along the bottom.
struct NotchMeetingView: View {
    let size: CGSize
    @ObservedObject private var client = CallCoachClient.shared
    @AppStorage(DefaultsKey.notchMeetingHidesFromCaptures) private var hidesFromCaptures = true

    private var meeting: CallCoachMeeting { client.meeting }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            statusRow
            if showsProblem {
                problemLine
            }
            if let current = meeting.current {
                currentCard(current)
            } else if let brief = meeting.brief, !brief.isEmpty, client.connection == .connected {
                briefHero(brief)
            } else {
                waiting
            }
            if meeting.current != nil {
                HStack(alignment: .top, spacing: 12) {
                    earlierCards
                    briefColumn.frame(width: min(220, size.width * 0.34))
                }
                .frame(maxHeight: .infinity, alignment: .top)
                bottomRow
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
            if client.isLive && hidesFromCaptures {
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
        client.connection == .connected && meeting.status.isError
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
        switch client.connection {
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
        switch client.connection {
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

    // MARK: Current line

    private func currentCard(_ card: CallCoachCard) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                kindTag(card)
                Text(verbatim: card.at).font(.system(size: 10).monospacedDigit()).foregroundStyle(.white.opacity(0.5))
            }
            Text(verbatim: card.say)
                .font(.system(size: 21, weight: .semibold))
                .lineSpacing(2)
                .lineLimit(4)
                .minimumScaleFactor(0.7)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            if !card.note.isEmpty {
                Text(verbatim: card.note).font(.system(size: 11)).foregroundStyle(.white.opacity(0.6)).lineLimit(2)
            }
        }
        .id(card.id)
        .transition(.opacity)
        .animation(.easeOut(duration: 0.2), value: card.id)
    }

    private var waiting: some View {
        VStack(spacing: 6) {
            Spacer(minLength: 0)
            Image(systemName: client.connection == .engineOff ? "powerplug" : "person.wave.2").font(.title2)
                .foregroundStyle(standingBy ? .white.opacity(0.5) : .white)
            Text(waitingMessage).font(.system(size: 13, weight: .medium)).multilineTextAlignment(.center)
                .foregroundStyle(standingBy ? .white.opacity(0.55) : .white)
            if client.connection == .engineOff || client.connection == .off {
                Text(verbatim: CallCoachSupport.baseURL(from: UserDefaults.standard.string(forKey: DefaultsKey.notchMeetingStreamURL))?.absoluteString ?? "")
                    .font(.system(size: 10).monospaced()).foregroundStyle(.white.opacity(0.45))
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity)
    }

    /// Before the first card the brief is what Steven needs, so it takes the
    /// place of the waiting message; the status message stays, small.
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

    /// The always-on engine runs, but no call is being recorded.
    private var standingBy: Bool {
        client.connection == .connected && meeting.status.isIdle
    }

    private var waitingMessage: String {
        switch client.connection {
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

    // MARK: Earlier cards

    private var earlierCards: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(meeting.corrections) { card in row(card, flagged: true) }
                ForEach(meeting.earlier) { card in row(card, flagged: false) }
                if meeting.corrections.isEmpty && meeting.earlier.isEmpty {
                    Text("Earlier lines collect here.").font(.system(size: 11)).foregroundStyle(.white.opacity(0.4))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func row(_ card: CallCoachCard, flagged: Bool) -> some View {
        let replaced = meeting.replacedIDs.contains(card.id)
        return HStack(alignment: .firstTextBaseline, spacing: 6) {
            if flagged {
                Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 10)).foregroundStyle(.orange)
            }
            Text(verbatim: card.at).font(.system(size: 10).monospacedDigit()).foregroundStyle(.white.opacity(0.4))
            Text(verbatim: card.say.isEmpty ? card.note : card.say)
                .font(.system(size: 12, weight: flagged ? .semibold : .regular))
                .strikethrough(replaced)
                .lineLimit(2)
        }
        .opacity(flagged ? 0.95 : replaced ? 0.35 : 0.55)
    }

    // MARK: Brief

    @ViewBuilder
    private var briefColumn: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Brief").font(.system(size: 10, weight: .semibold)).foregroundStyle(.white.opacity(0.5))
            if let brief = meeting.brief, !brief.isEmpty {
                if let title = brief.title, !title.isEmpty {
                    Text(verbatim: title).font(.system(size: 12, weight: .semibold)).lineLimit(2).help(title)
                }
                if let people = brief.people, !people.isEmpty {
                    Label(people.joined(separator: " · "), systemImage: "person.2").font(.system(size: 11)).lineLimit(2)
                        .help(people.joined(separator: " · "))
                }
                if let goal = brief.goal, !goal.isEmpty {
                    Label(goal, systemImage: "target").font(.system(size: 11)).lineLimit(2).help(goal)
                }
                ForEach(Array((brief.open ?? []).prefix(3).enumerated()), id: \.offset) { _, item in
                    Text(verbatim: "• " + item).font(.system(size: 11)).foregroundStyle(.white.opacity(0.75)).lineLimit(1)
                        .help(item)
                }
            } else {
                Text("No pack for this call, so no brief.")
                    .font(.system(size: 11)).foregroundStyle(.white.opacity(0.4))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    // MARK: Asks and next steps

    @ViewBuilder
    private var bottomRow: some View {
        let items = Array(meeting.asksAndNextSteps.prefix(2))
        if !items.isEmpty {
            HStack(alignment: .top, spacing: 8) {
                ForEach(items) { card in
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Image(systemName: card.kind == CallCoachCard.ask ? "questionmark.bubble" : "arrow.right.circle")
                            .font(.system(size: 10)).foregroundStyle(kindColor(card.kind))
                        Text(verbatim: card.say.isEmpty ? card.note : card.say).font(.system(size: 11)).lineLimit(2)
                    }
                    .padding(.horizontal, 8).padding(.vertical, 5)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(kindColor(card.kind).opacity(0.14), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
            }
        }
    }

    // MARK: Kinds

    private func kindTag(_ card: CallCoachCard) -> some View {
        Text(kindLabel(card.kind))
            .font(.system(size: 9, weight: .bold))
            .padding(.horizontal, 5).padding(.vertical, 1.5)
            .background(kindColor(card.kind).opacity(0.85), in: Capsule())
            .foregroundStyle(.black)
    }

    private func kindLabel(_ kind: String) -> String {
        switch kind {
        case "answer": return "ANSWER"
        case CallCoachCard.ask: return "ASK"
        case CallCoachCard.warn: return "CAREFUL"
        case CallCoachCard.nextStep: return "NEXT STEP"
        case CallCoachCard.correction: return "CORRECTION"
        default: return kind.uppercased()
        }
    }

    private func kindColor(_ kind: String) -> Color {
        switch kind {
        case "answer": return Color(red: 0.45, green: 0.72, blue: 1)
        case CallCoachCard.ask: return Color(red: 0.4, green: 0.85, blue: 0.8)
        case CallCoachCard.warn: return .orange
        case CallCoachCard.nextStep: return Color(red: 0.5, green: 0.85, blue: 0.5)
        case CallCoachCard.correction: return Color(red: 1, green: 0.45, blue: 0.4)
        default: return .gray
        }
    }
}

/// The Meeting row in Notch settings: on or off, the engine's address, and
/// whether the island hides from captures while a meeting is live.
struct NotchMeetingSettingsControls: View {
    @AppStorage(DefaultsKey.notchMeetingEnabled) private var enabled = false
    @AppStorage(DefaultsKey.notchMeetingStreamURL) private var address = CallCoachSupport.defaultStreamAddress
    @AppStorage(DefaultsKey.notchMeetingHidesFromCaptures) private var hides = true
    @State private var draft = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle("Meeting", isOn: $enabled)
            Text("Live call help from the call-coach engine: the line to say next, earlier lines and next steps. While a meeting is live, hovering the notch opens this page.")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if enabled {
                HStack {
                    Text("Engine address")
                    TextField(CallCoachSupport.defaultStreamAddress, text: $draft)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit(save)
                    Button("Save", action: save)
                        .disabled(CallCoachSupport.baseURL(from: draft) == nil || draft == address)
                }
                if CallCoachSupport.baseURL(from: draft) == nil {
                    Text("Use an http or https address, like http://127.0.0.1:4747.")
                        .font(.caption).foregroundStyle(.orange)
                }
                Toggle("Hide the island from captures during meetings", isOn: $hides)
                Text("Screenshots, recordings and screen shares leave the island out while a meeting is live, whatever the general capture choice.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onAppear { draft = address }
        .onChange(of: enabled) { NotchService.shared.syncWithPreferences() }
        .onChange(of: hides) { NotchService.shared.meetingLiveChanged() }
    }

    private func save() {
        guard let url = CallCoachSupport.baseURL(from: draft) else { return }
        address = url.absoluteString
        draft = address
    }
}
