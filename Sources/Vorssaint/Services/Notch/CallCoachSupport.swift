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
    /// waiting, listening, idle, ended or error. Kept as text so a state a
    /// newer engine adds still decodes; an unknown state is not live.
    var state: String
    var message: String
    /// What to run to fix an error, like "Run: coach doctor". Older engines
    /// send none.
    var hint: String? = nil
    /// The call this status belongs to. Older engines send none.
    var session: String? = nil

    static let waiting = CallCoachStatus(state: "waiting", message: "")

    static let stateWaiting = "waiting"
    static let stateListening = "listening"
    /// The always-on engine runs, but no Wispr recording is live: between calls.
    static let stateIdle = "idle"
    static let stateEnded = "ended"
    static let stateError = "error"

    var isError: Bool { state == Self.stateError }
    var isIdle: Bool { state == Self.stateIdle }
    var isEnded: Bool { state == Self.stateEnded }

    /// The error line the page shows: the message, then the hint.
    var problem: String {
        [message, hint ?? ""].map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }.joined(separator: ". ")
    }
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

/// One important point of the call so far, a few words in the call's
/// language: what was decided, asked, left open, a risk, what we owe, or a
/// number someone gave. The engine keeps at most six and sends the whole
/// list each time it changes.
struct CallCoachPoint: Codable, Equatable {
    /// decided, asked, open, risk, owe or number. Kept as text so a kind the
    /// engine adds later still shows, with a neutral tag.
    var kind: String
    var text: String

    static let decided = "decided"
    static let asked = "asked"
    static let open = "open"
    static let risk = "risk"
    static let owe = "owe"
    static let number = "number"
    static let knownKinds = [decided, asked, open, risk, owe, number]

    /// The most points the page shows; the engine sends no more than this.
    static let shownLimit = 6

    init(kind: String, text: String) {
        self.kind = kind
        self.text = text
    }

    /// A point with no kind still shows; one with no text is dropped by the
    /// meeting, not by the decoder, so one bad point never loses the list.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        kind = (try? container.decodeIfPresent(String.self, forKey: .kind)) ?? ""
        text = (try? container.decodeIfPresent(String.self, forKey: .text)) ?? ""
    }

    /// The tiny tag the page shows before the point.
    var tag: String { Self.tag(for: kind) }

    static func tag(for kind: String) -> String {
        switch kind.lowercased() {
        case decided: return "DECIDED"
        case asked: return "ASKED"
        case open: return "OPEN"
        case risk: return "RISK"
        case owe: return "WE OWE"
        case number: return "NUMBER"
        default:
            let trimmed = kind.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            return trimmed.isEmpty ? "NOTE" : String(trimmed.prefix(8))
        }
    }

    /// Whether this build knows the kind; an unknown one gets a neutral tag.
    var isKnownKind: Bool { Self.knownKinds.contains(kind.lowercased()) }
}

struct CallCoachSnapshot: Codable, Equatable {
    var now: CallCoachNow?
    var status: CallCoachStatus
    var cards: [CallCoachCard]
    var brief: CallCoachBrief?
    /// The call these cards belong to. The always-on engine runs many calls,
    /// and card ids restart at c_1 for each. Older engines send none.
    var session: String? = nil
    /// The call's important points so far. Older engines send none.
    var points: [CallCoachPoint]? = nil
}

extension CallCoachSnapshot {
    /// Points the island cannot read never cost it the cards: the snapshot
    /// still decodes, with no points.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        now = try container.decodeIfPresent(CallCoachNow.self, forKey: .now)
        status = try container.decode(CallCoachStatus.self, forKey: .status)
        cards = try container.decode([CallCoachCard].self, forKey: .cards)
        brief = try container.decodeIfPresent(CallCoachBrief.self, forKey: .brief)
        session = try container.decodeIfPresent(String.self, forKey: .session)
        points = try? container.decodeIfPresent([CallCoachPoint].self, forKey: .points)
    }
}

enum CallCoachEvent: Equatable {
    case card(CallCoachCard)
    case now(CallCoachNow)
    case status(CallCoachStatus)
    case brief(CallCoachBrief)
    /// The whole list of points, which replaces the one the island holds.
    case points([CallCoachPoint])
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
        case "points": return (try? decoder.decode([CallCoachPoint].self, from: json)).map(CallCoachEvent.points)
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
    /// The engine's call the cards belong to, from the last snapshot.
    var session: String?
    /// The call's important points, as the engine last sent them.
    var points: [CallCoachPoint] = []

    mutating func apply(_ event: CallCoachEvent) {
        switch event {
        case .card(let card): append(card)
        case .now(let now): self.now = now
        case .status(let status): self.status = status
        case .brief(let brief): self.brief = brief
        case .points(let points): self.points = Self.kept(points)
        }
    }

    /// Points with something to say, at most as many as the page shows.
    private static func kept(_ points: [CallCoachPoint]) -> [CallCoachPoint] {
        Array(points.filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .prefix(CallCoachPoint.shownLimit))
    }

    /// A snapshot is the whole meeting so far. A new call (another session)
    /// or a new engine run starts its ids again from c_1, so a snapshot from
    /// another session, or one that does not extend what the island holds,
    /// replaces it instead of merging two calls. A new session with no cards
    /// yet clears the old call.
    mutating func apply(_ snapshot: CallCoachSnapshot) {
        let sameSession = snapshot.session == session
        let continues = sameSession && zip(cards, snapshot.cards).allSatisfy { $0.id == $1.id }
        if !continues { cards = [] }
        session = snapshot.session
        for card in snapshot.cards { append(card) }
        now = snapshot.now
        status = snapshot.status
        brief = snapshot.brief
        // The snapshot holds the whole list; a new session starts with none.
        points = Self.kept(snapshot.points ?? [])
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

    /// A meeting is live while the stream answers and the engine is waiting
    /// for, following or failing on a call. Idle (between calls), ended and
    /// any state this build does not know are not live. Only a live meeting
    /// makes hover open the page and the island hide from captures.
    static func isLive(connection: CallCoachConnection, status: CallCoachStatus) -> Bool {
        guard connection == .connected else { return false }
        return [CallCoachStatus.stateWaiting, CallCoachStatus.stateListening, CallCoachStatus.stateError]
            .contains(status.state)
    }

    /// The call just ended and the engine still holds its cards: for 15
    /// minutes it says "Last call, ended 17:42", then goes idle and clears
    /// them. The page stays one hover away meanwhile, but captures are no
    /// longer kept out: the call is over.
    static func showsLastCall(connection: CallCoachConnection, status: CallCoachStatus) -> Bool {
        connection == .connected && status.isEnded
    }

    /// While the Meeting page is off, the client still asks the engine this
    /// often whether a call is live, so it can say why the page is missing.
    static let hiddenPollInterval: TimeInterval = 30

    static let clientHeaderName = "X-Coach-Client"

    /// Sent on every request, so the engine can list who follows it and
    /// `coach doctor` can check the island is connected and shows the page.
    static func clientHeader(commit: String?, meetingShown: Bool) -> String {
        let trimmed = (commit ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return "isletbar; commit=\(trimmed.isEmpty ? "unknown" : trimmed); meeting=\(meetingShown ? "shown" : "hidden")"
    }

    /// The source commit build.sh stamps into every bundle, release included.
    static let sourceCommitInfoKey = "IsletbarSourceCommit"

    static func sourceCommit(info: [String: Any]?) -> String? {
        guard let value = info?[sourceCommitInfoKey] as? String,
              !value.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        return value
    }
}

/// Decides when to tell the user a call is live while the Meeting page does
/// not show: once per engine run. A failed check (the engine went away) starts
/// a new run, so the next live call after a restart says it again.
struct CallCoachHiddenLiveNotice {
    private(set) var shown = false

    /// Pass the engine's status, or nil when it did not answer. True means
    /// show the notice now.
    mutating func see(_ status: CallCoachStatus?) -> Bool {
        guard let status else { shown = false; return false }
        guard !shown, CallCoachSupport.isLive(connection: .connected, status: status) else { return false }
        shown = true
        return true
    }
}

/// Watches UserDefaults keys with KVO. Unlike UserDefaults.didChangeNotification,
/// KVO also fires when another process writes the key (`defaults write` from a
/// terminal), so the island follows those too. The handler can run on any thread.
final class CallCoachDefaultsObserver: NSObject {
    private let defaults: UserDefaults
    private let keys: [String]
    private let handler: (String) -> Void

    init(defaults: UserDefaults = .standard, keys: [String], handler: @escaping (String) -> Void) {
        self.defaults = defaults
        self.keys = keys
        self.handler = handler
        super.init()
        for key in keys { defaults.addObserver(self, forKeyPath: key, options: [.new], context: nil) }
    }

    deinit {
        for key in keys { defaults.removeObserver(self, forKeyPath: key) }
    }

    override func observeValue(forKeyPath keyPath: String?, of object: Any?,
                               change: [NSKeyValueChangeKey: Any]?, context: UnsafeMutableRawPointer?) {
        guard let keyPath, keys.contains(keyPath) else { return }
        handler(keyPath)
    }
}
