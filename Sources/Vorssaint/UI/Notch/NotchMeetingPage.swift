// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

struct NotchMeetingPage: View {
    let size: CGSize
    let meeting: CallCoachMeeting
    let connection: CallCoachConnection
    let isLive: Bool
    let hidesFromCaptures: Bool
    let address: String

    private let mint = Color(red: 0.53, green: 0.96, blue: 0.79)
    private let secondary = Color.white.opacity(0.68)
    private let topAnchor = "meeting-live"

    var body: some View {
        let content = NotchMeetingContent(meeting: meeting, showsAdvice: connection == .connected && isLive && !meeting.status.isError)
        ScrollViewReader { proxy in
            VStack(alignment: .leading, spacing: size.height < 220 ? 4 : 9) {
                statusRow(showsBackButton: isLive && content.hasContent) {
                    withAnimation(.easeOut(duration: 0.2)) {
                        proxy.scrollTo(topAnchor, anchor: .top)
                    }
                }
                ScrollView {
                    Color.clear.frame(height: 1).id(topAnchor)
                    meetingContent(content)
                        .padding(.trailing, size.width < 300 ? 4 : 10)
                        .padding(.bottom, 8)
                }
                .scrollIndicators(.automatic)
                if isLive, connection == .connected, let id = meeting.session, !id.isEmpty,
                   address == CallCoachSupport.defaultStreamAddress || address == "http://localhost:4747" {
                    MeetingComposer(session: id)
                        .id(id)
                }
            }
            .onChange(of: meeting.session ?? meeting.status.session) { _, _ in
                proxy.scrollTo(topAnchor, anchor: .top)
            }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func statusRow(showsBackButton: Bool, backToLive: @escaping () -> Void) -> some View {
        HStack(spacing: 7) {
            Circle().fill(connectionColor).frame(width: 6, height: 6)
                .accessibilityHidden(true)
            Text(connectionLabel)
                .font(.system(size: 11, weight: .semibold))
                .lineLimit(1)
            if let time = NotchMeetingContent.nonempty(meeting.now?.at), connection == .connected {
                Text(verbatim: time)
                    .font(.system(size: 12).monospacedDigit())
                    .foregroundStyle(secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            if isLive && hidesFromCaptures {
                Image(systemName: "eye.slash")
                    .font(.system(size: 10))
                    .foregroundStyle(secondary)
                    .help("Hidden from captures")
                    .accessibilityLabel("Hidden from captures")
            }
            if showsBackButton {
                Button(action: backToLive) {
                    ViewThatFits(in: .horizontal) {
                        Label("Back to live", systemImage: "arrow.up").fixedSize()
                        Image(systemName: "arrow.up").fixedSize()
                    }
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(mint)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 4)
                    .background(mint.opacity(0.12), in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Back to live")
            }
        }
    }

    private func meetingContent(_ content: NotchMeetingContent) -> some View {
        VStack(alignment: .leading, spacing: size.height < 220 ? 12 : 20) {
            if connection == .connected && meeting.status.isError {
                Label {
                    fullText(NotchMeetingContent.nonempty(meeting.status.problem) ?? "The call coach hit a problem. Run coach doctor.")
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill")
                }
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.orange)
            }
            if let topic = content.topic {
                fullText(topic)
                    .font(.system(size: size.width < 340 ? 18 : 23, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
            }
            let urgent = content.advice.map { ["answer", "warn", "correction"].contains($0.kind) } ?? false
            if urgent, let advice = content.advice { advicePanel(advice) }
            if !content.points.isEmpty {
                pointList(Array(content.points.prefix(2)))
            }
            if !urgent, let advice = content.advice {
                advicePanel(advice)
            }
            if let next = content.next {
                section("Next step") {
                    fullText(NotchMeetingContent.cardText(next) ?? "")
                        .font(.system(size: 13))
                }
            }
            if content.points.count > 2 {
                section("More from the call") {
                    pointList(Array(content.points.dropFirst(2)))
                }
            }
            if content.hasPack {
                section("Call brief") { briefPack(content) }
            }
            if !content.timeline.isEmpty {
                section("Timeline") {
                    ForEach(content.timeline.reversed()) { entry in
                        timeRow(entry.time) {
                            fullText(entry.text).font(.system(size: 15))
                        }
                    }
                }
            }
            if !content.history.isEmpty {
                section("Earlier cards") {
                    ForEach(content.history) { card in
                        timeRow(card.at) {
                            VStack(alignment: .leading, spacing: 3) {
                                cardKind(card)
                                fullText(NotchMeetingContent.cardText(card) ?? "")
                                    .font(.system(size: 13))
                                    .foregroundStyle(secondary)
                            }
                        }
                    }
                }
            }
            if !content.hasContent || connection != .connected {
                waiting
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func advicePanel(_ card: CallCoachCard) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(card.kind == "warn" ? "Watch out" : card.kind == "correction" ? "Correction" : "What to say")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(mint)
                    .accessibilityAddTraits(.isHeader)
            }
            fullText(NotchMeetingContent.cardText(card) ?? "")
                .font(.system(size: size.width < 340 ? 16 : 19, weight: .semibold))
        }
        .padding(.horizontal, size.width < 340 ? 12 : 17)
        .padding(.vertical, 15)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(mint.opacity(0.09), in: RoundedRectangle(cornerRadius: 15))
        .overlay {
            RoundedRectangle(cornerRadius: 15).strokeBorder(mint.opacity(0.18))
                .allowsHitTesting(false)
        }
    }

    private func cardKind(_ card: CallCoachCard) -> some View {
        Text(verbatim: NotchMeetingKinds.cardLabel(card.kind))
            .font(.system(size: 9, weight: .semibold))
            .foregroundStyle(NotchMeetingKinds.cardColor(card.kind))
    }

    private func pointList(_ points: [CallCoachPoint]) -> some View {
        VStack(alignment: .leading, spacing: 13) {
            ForEach(Array(points.enumerated()), id: \.offset) { _, point in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(verbatim: point.tag.lowercased().capitalized)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(point.kind == "risk" ? Color.orange : secondary)
                        .frame(width: size.width < 370 ? 70 : 83, alignment: .leading)
                    fullText(point.text).font(.system(size: 16))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    private func briefPack(_ content: NotchMeetingContent) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if let title = content.packTitle {
                fullText(title).font(.system(size: 14, weight: .semibold))
            }
            ForEach(Array(content.people.enumerated()), id: \.offset) { _, person in
                Label { fullText(person) } icon: { Image(systemName: "person") }
            }
            if let goal = content.goal {
                Label { fullText(goal) } icon: { Image(systemName: "target") }
            }
            ForEach(Array(content.openItems.enumerated()), id: \.offset) { _, item in
                Label { fullText(item) } icon: { Image(systemName: "circle.dotted") }
            }
        }
        .font(.system(size: 13))
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Divider().opacity(0.6).padding(.bottom, 6)
            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(secondary)
                .accessibilityAddTraits(.isHeader)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func timeRow<Content: View>(_ time: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(verbatim: time)
                .font(.system(size: 12).monospacedDigit())
                .foregroundStyle(secondary)
                .fixedSize()
                .frame(minWidth: 29, alignment: .leading)
            content()
        }
    }

    private func fullText(_ text: String) -> some View {
        Text(verbatim: text)
            .fixedSize(horizontal: false, vertical: true)
            .textSelection(.enabled)
    }

    private var waiting: some View {
        VStack(alignment: .leading, spacing: 5) {
            fullText(waitingMessage).font(.system(size: 13))
            if connection == .off || connection == .engineOff {
                fullText(address).font(.system(size: 10).monospaced())
            }
        }
        .foregroundStyle(secondary)
    }

    private var waitingMessage: String {
        switch connection {
        case .off: return "Turn on the Meeting page in Notch settings."
        case .engineOff: return "Engine not running. Run coach doctor."
        case .connecting, .reconnecting: return "Reaching the call coach…"
        case .connected where meeting.status.isIdle:
            return NotchMeetingContent.nonempty(meeting.status.message) ?? "Coach on, waiting for a call."
        case .connected where meeting.status.isEnded: return "The coach had no lines for this call."
        case .connected where meeting.status.isError: return "Lines show here again once the coach is back."
        case .connected:
            return NotchMeetingContent.nonempty(meeting.status.message) ?? "Listening. Lines show here when the coach has one."
        }
    }

    private var connectionLabel: String {
        switch connection {
        case .off: return "Meeting page is off"
        case .connecting: return "Connecting"
        case .reconnecting: return "Reconnecting"
        case .engineOff: return "Engine off"
        case .connected where meeting.status.isEnded:
            let message = meeting.status.message.trimmingCharacters(in: .whitespacesAndNewlines)
            return message.hasPrefix("Last call") ? message : "Call ended"
        case .connected where meeting.status.isIdle: return "Standing by"
        case .connected where meeting.status.isError: return "Coach problem"
        case .connected: return isLive ? "Live" : "Coach connected"
        }
    }

    private var connectionColor: Color {
        switch connection {
        case .connected where meeting.status.isError: return .orange
        case .connected where isLive: return mint
        case .connecting, .reconnecting: return .yellow
        default: return .gray
        }
    }
}

private struct NotchMeetingContent {
    struct TimelineEntry: Identifiable {
        let time: String
        let text: String

        var id: String { "\(time) \(text)" }

        init?(_ value: String) {
            guard let stamp = value.range(
                of: #"^(?:\[[0-9]+:[0-5][0-9]\]|[0-9]+:[0-5][0-9])(?=\s|[-–—]|$)"#,
                options: .regularExpression
            ) else { return nil }
            let separator = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "-–—"))
            let text = value[stamp.upperBound...].trimmingCharacters(in: separator)
            guard !text.isEmpty else { return nil }
            self.time = value[stamp].trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
            self.text = text
        }
    }

    let topic: String?
    let points: [CallCoachPoint]
    let advice: CallCoachCard?
    let next: CallCoachCard?
    let history: [CallCoachCard]
    let packTitle: String?
    let people: [String]
    let goal: String?
    let openItems: [String]
    let timeline: [TimelineEntry]

    var hasPack: Bool { packTitle != nil || !people.isEmpty || goal != nil || !openItems.isEmpty }
    var hasContent: Bool {
        topic != nil || !points.isEmpty || advice != nil || next != nil || hasPack || !timeline.isEmpty || !history.isEmpty
    }

    init(meeting: CallCoachMeeting, showsAdvice: Bool) {
        topic = Self.nonempty(meeting.now?.text)
        points = meeting.points
        let replaced = meeting.replacedIDs
        let activeCards = meeting.cards.filter { !replaced.contains($0.id) && Self.cardText($0) != nil }
        let newest = activeCards.last { $0.kind != CallCoachCard.nextStep }
        var selected: CallCoachCard?
        if showsAdvice, let newest {
            let recentCards = activeCards.reversed().prefix { $0.at == newest.at || $0.kind == CallCoachCard.nextStep }
            selected = recentCards.first { Self.priority($0.kind) == 0 }
                ?? recentCards.first { Self.priority($0.kind) == 1 }
                ?? newest
        }
        advice = selected

        // Next steps from older moments belong to history.
        let nextCandidate = showsAdvice ? activeCards.reversed().prefix {
            $0.kind == CallCoachCard.nextStep || $0.at == newest?.at
        }.first { $0.kind == CallCoachCard.nextStep } : nil

        var shownLines = Set<String>()
        if let selected, let text = Self.cardText(selected) { shownLines.insert(Self.key(text)) }
        if let nextCandidate, let text = Self.cardText(nextCandidate),
           shownLines.insert(Self.key(text)).inserted {
            next = nextCandidate
        } else {
            next = nil
        }
        history = activeCards.reversed().filter { card in
            guard card.id != selected?.id, card.id != nextCandidate?.id,
                  let text = Self.cardText(card) else { return false }
            return shownLines.insert(Self.key(text)).inserted
        }

        let title = Self.nonempty(meeting.brief?.title)
        let briefGoal = Self.nonempty(meeting.brief?.goal)
        let briefOpen = (meeting.brief?.open ?? []).compactMap(Self.nonempty)
        var seenEntries = Set<String>()
        timeline = ([title, briefGoal].compactMap { $0 } + briefOpen)
            .compactMap(TimelineEntry.init)
            .filter { seenEntries.insert($0.id).inserted }
        packTitle = title.flatMap { TimelineEntry($0) == nil ? $0 : nil }
        people = (meeting.brief?.people ?? []).compactMap(Self.nonempty)
        goal = briefGoal.flatMap { TimelineEntry($0) == nil ? $0 : nil }
        openItems = briefOpen.filter { TimelineEntry($0) == nil }
    }

    static func nonempty(_ value: String?) -> String? {
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }

    static func cardText(_ card: CallCoachCard) -> String? {
        nonempty(card.say)
    }

    static func key(_ value: String) -> String {
        value.split(whereSeparator: \.isWhitespace).joined(separator: " ").lowercased()
    }

    private static func priority(_ kind: String) -> Int {
        switch kind {
        case CallCoachCard.correction: return 0
        case "answer", CallCoachCard.warn: return 1
        default: return 2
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

import Foundation
import Combine
import SwiftUI

@MainActor
struct MeetingComposer: View {
    private static let focusRequest = Notification.Name("MeetingComposer.focus")

    @ObservedObject private var model: MeetingComposerModel
    @FocusState private var fieldFocused: Bool

    private let mint = Color(red: 0.53, green: 0.96, blue: 0.79)

    init(session: String) {
        model = MeetingComposerModel.shared(for: session)
    }

    static func reset() { MeetingComposerModel.reset() }

    static func requestFocus() {
        NotificationCenter.default.post(name: focusRequest, object: nil)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if model.showsChat, !model.turns.isEmpty {
                chat
            }
            HStack(spacing: 5) {
                HStack(spacing: 1) {
                    modeButton(.ask, title: "Ask AI")
                    modeButton(.thought, title: "Add thought")
                }
                .padding(2)
                .background(.white.opacity(0.06), in: Capsule())
                Spacer(minLength: 0)

                if let feedback = model.feedback {
                    Text(verbatim: feedback)
                        .foregroundStyle(model.failed ? Color.orange : mint)
                        .lineLimit(1)
                        .help(feedback)
                }

                Label("Private", systemImage: "lock")
                    .foregroundStyle(.white.opacity(0.65))
                    .help("Sent to Claude for this call. Thoughts guide future suggestions.")
                    .fixedSize()

                if !model.turns.isEmpty {
                    Button {
                        model.showsChat.toggle()
                    } label: {
                        Image(systemName: model.showsChat ? "chevron.down" : "chevron.up")
                            .frame(width: 20, height: 18)
                    }
                    .buttonStyle(.plain)
                    .help(model.showsChat ? "Hide chat" : "Show chat")
                    .accessibilityLabel(model.showsChat ? "Hide chat" : "Show chat")
                }
            }
            .font(.system(size: 11, weight: .medium))

            HStack(spacing: 6) {
                TextField(
                    model.mode == .ask ? "Ask about this call…" : "Add a private thought…",
                    text: $model.draft
                )
                .textFieldStyle(.plain)
                .focused($fieldFocused)
                .onSubmit { model.submit() }
                .font(.system(size: 14))
                .disabled(model.ended)

                if model.sending {
                    ProgressView().controlSize(.mini)
                        .accessibilityLabel("Sending")
                } else if !fieldFocused, model.draft.isEmpty {
                    Button("⇧⌘K") { fieldFocused = !model.ended }
                        .buttonStyle(.plain)
                        .help("Focus private input")
                        .accessibilityLabel("Focus private input")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.5))
                }

                Button(action: model.submit) {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 10, weight: .semibold))
                        .frame(width: 18, height: 18)
                        .background(mint.opacity(0.16), in: Circle())
                        .foregroundStyle(mint)
                }
                .buttonStyle(.plain)
                .disabled(!model.canSubmit)
                .opacity(model.canSubmit ? 1 : 0.45)
                .accessibilityLabel("Send private message")
            }
            .padding(.horizontal, 7)
            .frame(height: 31)
            .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
            .overlay {
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(mint.opacity(fieldFocused ? 0.6 : 0.12))
                    .allowsHitTesting(false)
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .background(.black, in: RoundedRectangle(cornerRadius: 10))
        .foregroundStyle(.white)
        .background {
            Button("Focus private input") { fieldFocused = !model.ended }
                .keyboardShortcut("k", modifiers: [.command, .shift])
                .frame(width: 0, height: 0)
                .opacity(0)
                .accessibilityHidden(true)
        }
        .onReceive(NotificationCenter.default.publisher(for: Self.focusRequest)) { _ in
            fieldFocused = !model.ended
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func modeButton(_ mode: MeetingComposerModel.Mode, title: String) -> some View {
        let selected = model.mode == mode
        return Button {
            model.mode = mode
            fieldFocused = !model.ended
        } label: {
            Text(title)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .foregroundStyle(selected ? mint : .white.opacity(0.68))
                .background(selected ? mint.opacity(0.14) : Color.clear, in: Capsule())
        }
        .buttonStyle(.plain)
        .disabled(model.sending)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var chat: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    ForEach(model.turns) { turn in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(verbatim: turn.question)
                                .foregroundStyle(mint)
                            Text(verbatim: turn.reply.isEmpty ? "Thinking…" : turn.reply)
                                .textSelection(.enabled)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    Color.clear.frame(height: 1).id("private-chat-bottom")
                }
                .font(.system(size: 14))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(8)
            }
            .frame(height: 112)
            .background(.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 8))
            .onChange(of: model.turns.last, initial: true) { _, _ in
                proxy.scrollTo("private-chat-bottom", anchor: .bottom)
            }
        }
    }
}

@MainActor
private final class MeetingComposerModel: ObservableObject {
    enum Mode: String { case ask, thought }

    struct Turn: Identifiable, Equatable {
        let id = UUID()
        let question: String
        var reply = ""
    }

    @Published var mode = Mode.ask { didSet { feedback = nil } }
    @Published var draft = ""
    @Published var showsChat = true
    @Published private(set) var turns: [Turn] = []
    @Published private(set) var feedback: String?
    @Published private(set) var failed = false
    @Published private(set) var sending = false
    @Published private(set) var ended = false

    private static var current: MeetingComposerModel?
    private let session: String
    private var submission: Task<Void, Never>?

    private var lifecycle: AnyCancellable?

    private init(session: String) {
        self.session = session
        lifecycle = CallCoachClient.shared.$meeting.dropFirst().sink { [weak self] value in
            guard let self, Self.current === self else { return }
            if value.session != session || value.status.isEnded || value.status.isIdle {
                Self.reset()
            }
        }
    }

    static func shared(for session: String) -> MeetingComposerModel {
        if let current, current.session == session { return current }
        reset()
        let model = MeetingComposerModel(session: session)
        current = model
        return model
    }

    static func reset() {
        guard let current else { return }
        current.lifecycle?.cancel()
        current.submission?.cancel()
        current.submission = nil
        current.turns = []
        current.draft = ""
        current.feedback = nil
        current.sending = false
        current.ended = true
        Self.current = nil
    }

    var canSubmit: Bool {
        !session.isEmpty && !ended && !sending && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func submit() {
        guard canSubmit else { return }
        let submittedDraft = draft
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        let submittedMode = mode
        feedback = nil
        failed = false
        sending = true
        if submittedMode == .ask {
            turns.append(Turn(question: text))
            showsChat = true
        }

        submission = Task { [weak self] in
            guard let self else { return }
            do {
                try await MeetingComposerTransport.send(session: session, mode: submittedMode, text: text) { delta in
                    guard submittedMode == .ask, let last = self.turns.indices.last else { return }
                    self.turns[last].reply += delta
                }
                try Task.checkCancellation()
                if submittedMode == .ask, turns.last?.reply.isEmpty == true {
                    throw MeetingComposerTransport.Failure.emptyReply
                }
                if draft == submittedDraft, mode == submittedMode { draft = "" }
                if submittedMode == .thought { feedback = "Thought added" }
            } catch {
                guard !Task.isCancelled else { return }
                if submittedMode == .ask { turns.removeLast() }
                failed = true
                switch error {
                case MeetingComposerTransport.Failure.ended:
                    ended = true
                    feedback = "Call ended"
                case MeetingComposerTransport.Failure.token:
                    feedback = "Private chat unavailable"
                case MeetingComposerTransport.Failure.emptyReply:
                    feedback = "No reply. Retry"
                default:
                    feedback = "Send failed. Retry"
                }
            }
            sending = false
            submission = nil
        }
    }
}

@MainActor
private enum MeetingComposerTransport {
    enum Failure: Error { case ended, token, response, emptyReply }

    private struct Input: Encodable {
        let session: String
        let mode: String
        let text: String
    }

    private struct Line: Decodable {
        let delta: String?
        let done: Bool?
        let error: String?
    }

    static func send(
        session: String,
        mode: MeetingComposerModel.Mode,
        text: String,
        onDelta: (String) -> Void
    ) async throws {
        try Task.checkCancellation()
        let tokenURL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/call-coach/private-token")
        guard let token = try? String(contentsOf: tokenURL, encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines),
            !token.isEmpty, !token.contains(where: { $0.isNewline }) else {
            throw Failure.token
        }

        var request = URLRequest(url: URL(string: "http://127.0.0.1:4747/private")!)
        request.httpMethod = "POST"
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/x-ndjson", forHTTPHeaderField: "Accept")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONEncoder().encode(Input(session: session, mode: mode.rawValue, text: text))

        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.urlCredentialStorage = nil
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.connectionProxyDictionary = [:]
        configuration.timeoutIntervalForResource = 180
        let client = URLSession(configuration: configuration, delegate: MeetingComposerNoRedirect(), delegateQueue: nil)
        defer { client.invalidateAndCancel() }

        let (bytes, response) = try await client.bytes(for: request)
        guard let http = response as? HTTPURLResponse else { throw Failure.response }
        if http.statusCode == 409 { throw Failure.ended }
        guard http.statusCode == 200, http.mimeType == "application/x-ndjson" else { throw Failure.response }

        let decoder = JSONDecoder()
        for try await rawLine in bytes.lines {
            try Task.checkCancellation()
            let line = try decoder.decode(Line.self, from: Data(rawLine.utf8))
            if line.error != nil { throw Failure.response }
            if let delta = line.delta { onDelta(delta) }
            if line.done == true { return }
        }
        throw Failure.response
    }
}

private final class MeetingComposerNoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}
