// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// The call-coach engine's card, as its shared card module defines it. The
/// engine reads a live call transcript and proposes one line to say at a time;
/// the island only shows what the engine sends.
struct CallCoachCard: Codable, Equatable, Identifiable {
    var id: String
    /// Call time of the line that triggered the card, "m:ss".
    var at: String
    /// answer, ask, warn, next-step or correction. Kept as text so a kind the
    /// engine adds later still shows instead of dropping the whole card.
    var kind: String
    var say: String
    var note: String
    var source: String?
    var replaces: String?

    static let nextStep = "next-step"
    static let ask = "ask"
    static let correction = "correction"
    static let warn = "warn"
}

struct CallCoachNow: Codable, Equatable {
    var at: String
    var text: String
}

struct CallCoachStatus: Codable, Equatable {
    /// waiting, listening, ended or error.
    var state: String
    var message: String

    static let waiting = CallCoachStatus(state: "waiting", message: "")
}

/// Who is on the call, the goal and the open items, from the context pack the
/// engine was started with. It comes in the snapshot and as a `brief` stream
/// event; an engine with no pack for the call sends none, and the page shows
/// its empty state.
struct CallCoachBrief: Codable, Equatable {
    var title: String?
    var people: [String]?
    var goal: String?
    var open: [String]?

    var isEmpty: Bool {
        (title ?? "").isEmpty && (people ?? []).isEmpty && (goal ?? "").isEmpty && (open ?? []).isEmpty
    }
}

struct CallCoachSnapshot: Codable, Equatable {
    var now: CallCoachNow?
    var status: CallCoachStatus
    var cards: [CallCoachCard]
    var brief: CallCoachBrief?
}

enum CallCoachEvent: Equatable {
    case card(CallCoachCard)
    case now(CallCoachNow)
    case status(CallCoachStatus)
    case brief(CallCoachBrief)
}

/// Reads a server-sent event stream one line at a time. Comments (the
/// engine's `: ping` heartbeat) and unknown event names are skipped.
struct CallCoachEventParser {
    private var event = ""
    private var data: [String] = []

    mutating func feed(_ rawLine: String) -> CallCoachEvent? {
        let line = rawLine.hasSuffix("\r") ? String(rawLine.dropLast()) : rawLine
        if line.isEmpty { return dispatch() }
        if line.hasPrefix(":") { return nil }
        let field: Substring, value: Substring
        if let colon = line.firstIndex(of: ":") {
            field = line[..<colon]
            let rest = line[line.index(after: colon)...]
            value = rest.hasPrefix(" ") ? rest.dropFirst() : rest
        } else {
            field = Substring(line); value = ""
        }
        switch field {
        case "event": event = String(value)
        case "data": data.append(String(value))
        default: break
        }
        return nil
    }

    private mutating func dispatch() -> CallCoachEvent? {
        defer { event = ""; data = [] }
        guard !data.isEmpty, let json = data.joined(separator: "\n").data(using: .utf8) else { return nil }
        let decoder = JSONDecoder()
        switch event {
        case "card": return (try? decoder.decode(CallCoachCard.self, from: json)).map(CallCoachEvent.card)
        case "now": return (try? decoder.decode(CallCoachNow.self, from: json)).map(CallCoachEvent.now)
        case "status": return (try? decoder.decode(CallCoachStatus.self, from: json)).map(CallCoachEvent.status)
        case "brief": return (try? decoder.decode(CallCoachBrief.self, from: json)).map(CallCoachEvent.brief)
        default: return nil
        }
    }
}

/// How the island reaches the engine right now.
enum CallCoachConnection: Equatable {
    /// The Meeting page is turned off, so nothing listens.
    case off
    case connecting
    case connected
    /// The stream dropped after it had worked; it is coming back.
    case reconnecting
    /// Nothing answers at the stream address.
    case engineOff
}

/// One meeting as the island knows it: every card the engine sent, in order,
/// and the latest `now` line and status. Cards are append-only, so a card
/// seen twice (a snapshot after a stream) keeps its first copy.
struct CallCoachMeeting: Equatable {
    var cards: [CallCoachCard] = []
    var now: CallCoachNow?
    var status: CallCoachStatus = .waiting
    var brief: CallCoachBrief?

    mutating func apply(_ event: CallCoachEvent) {
        switch event {
        case .card(let card): append(card)
        case .now(let now): self.now = now
        case .status(let status): self.status = status
        case .brief(let brief): self.brief = brief
        }
    }

    /// A snapshot is the whole meeting so far. A new engine run starts its ids
    /// again from c_1, so a snapshot that does not extend what the island holds
    /// replaces it instead of merging two calls.
    mutating func apply(_ snapshot: CallCoachSnapshot) {
        let continues = zip(cards, snapshot.cards).allSatisfy { $0.id == $1.id }
        if !continues { cards = [] }
        for card in snapshot.cards { append(card) }
        now = snapshot.now
        status = snapshot.status
        brief = snapshot.brief
    }

    private mutating func append(_ card: CallCoachCard) {
        guard !cards.contains(where: { $0.id == card.id }) else { return }
        cards.append(card)
    }

    /// The line to read now: the newest card with something to say, other
    /// than a next step, which waits for the end of the topic.
    var current: CallCoachCard? {
        cards.last { $0.kind != CallCoachCard.nextStep && !$0.say.isEmpty }
    }

    /// Corrections other than the current card, newest first: they sit above
    /// the earlier cards so a wrong line is never missed.
    var corrections: [CallCoachCard] {
        cards.reversed().filter { $0.kind == CallCoachCard.correction && $0.id != current?.id }
    }

    /// Everything else already said, newest first.
    var earlier: [CallCoachCard] {
        cards.reversed().filter {
            $0.id != current?.id && $0.kind != CallCoachCard.correction
                && $0.kind != CallCoachCard.nextStep && $0.kind != CallCoachCard.ask
        }
    }

    /// Questions to raise and next steps, newest first, for the bottom row.
    var asksAndNextSteps: [CallCoachCard] {
        cards.reversed().filter {
            ($0.kind == CallCoachCard.ask || $0.kind == CallCoachCard.nextStep) && $0.id != current?.id
        }
    }

    /// Ids of cards a later correction replaced, so the page can strike them.
    var replacedIDs: Set<String> {
        Set(cards.compactMap { $0.kind == CallCoachCard.correction ? $0.replaces : nil })
    }

    /// The lines the prompter scrolls when it follows the meeting, oldest first.
    var sayLines: [String] {
        cards.filter { $0.kind != CallCoachCard.nextStep && !$0.say.isEmpty }.map(\.say)
    }
}

enum CallCoachSupport {
    static let defaultStreamAddress = "http://127.0.0.1:4747"

    /// The setting is the engine's address; the stream and snapshot hang off it.
    /// A bare host gets http://, a trailing slash or a pasted /cards path goes.
    static func baseURL(from setting: String?) -> URL? {
        var text = (setting ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { text = defaultStreamAddress }
        if !text.contains("://") { text = "http://" + text }
        for suffix in ["/cards/stream", "/cards"] where text.hasSuffix(suffix) { text.removeLast(suffix.count) }
        while text.hasSuffix("/") { text.removeLast() }
        guard let url = URL(string: text), let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https", url.host?.isEmpty == false else { return nil }
        return url
    }

    static func streamURL(from setting: String?) -> URL? {
        baseURL(from: setting)?.appendingPathComponent("cards").appendingPathComponent("stream")
    }

    static func snapshotURL(from setting: String?) -> URL? {
        baseURL(from: setting)?.appendingPathComponent("cards")
    }

    /// Waits between tries: quick at first, then every ten seconds while the
    /// engine stays off, so a closed engine costs almost nothing.
    static func reconnectDelay(attempt: Int) -> TimeInterval {
        min(10, 0.5 * pow(2, Double(max(0, attempt))))
    }

    /// A meeting is live while the stream answers and the engine has not said
    /// the call ended. Only then does hover open the page and the island hide
    /// from captures.
    static func isLive(connection: CallCoachConnection, status: CallCoachStatus) -> Bool {
        connection == .connected && status.state != "ended"
    }
}
