// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

// MARK: - Bridge API Models

struct PokebotAgent: Codable, Equatable {
    var id: String
    var name: String
    var title: String?
    var model: String?
    var serverName: String?
}

struct PokebotWorking: Codable, Equatable {
    var deliveryId: String
    var status: String
    var task: String?
}

struct PokebotMessage: Codable, Equatable, Identifiable {
    var id: String
    var text: String
    var createdAt: String?
    var author: String
}

struct PokebotPromptOption: Codable, Equatable {
    var label: String
    var description: String?
}

struct PokebotPromptQuestion: Codable, Equatable, Identifiable {
    var id: String
    var header: String?
    var question: String
    var options: [PokebotPromptOption]?
}

struct PokebotPrompt: Codable, Equatable, Identifiable {
    var requestId: String
    var requiresOpenBot: Bool
    var questions: [PokebotPromptQuestion]

    var id: String { requestId }
}

struct PokebotApproval: Codable, Equatable, Identifiable {
    var requestId: String
    var kind: String?
    var command: String?
    var cwd: String?
    var reason: String?

    var id: String { requestId }
}

struct PokebotBrowserTakeover: Codable, Equatable, Identifiable {
    var requestId: String
    var requiresOpenBot: Bool

    var id: String { requestId }
}

struct PokebotPending: Codable, Equatable {
    var prompts: [PokebotPrompt]
    var approvals: [PokebotApproval]
    var browserTakeovers: [PokebotBrowserTakeover]

    init(prompts: [PokebotPrompt] = [], approvals: [PokebotApproval] = [],
         browserTakeovers: [PokebotBrowserTakeover] = []) {
        self.prompts = prompts
        self.approvals = approvals
        self.browserTakeovers = browserTakeovers
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        prompts = try container.decodeIfPresent([PokebotPrompt].self, forKey: .prompts) ?? []
        approvals = try container.decodeIfPresent([PokebotApproval].self, forKey: .approvals) ?? []
        browserTakeovers = try container.decodeIfPresent([PokebotBrowserTakeover].self, forKey: .browserTakeovers) ?? []
    }
}

enum PokebotMode: String, Codable, Equatable {
    case idle
    case working
    case message
    case approval
    case question
    case takeover
}

struct PokebotState: Codable, Equatable {
    var agent: PokebotAgent
    var mode: PokebotMode
    var automationReady: Bool
    var working: PokebotWorking?
    var latestMessage: PokebotMessage?
    var pending: PokebotPending
    var chatUrl: String?

    init(agent: PokebotAgent, mode: PokebotMode, automationReady: Bool = true,
         working: PokebotWorking? = nil, latestMessage: PokebotMessage? = nil,
         pending: PokebotPending = PokebotPending(), chatUrl: String? = nil) {
        self.agent = agent
        self.mode = mode
        self.automationReady = automationReady
        self.working = working
        self.latestMessage = latestMessage
        self.pending = pending
        self.chatUrl = chatUrl
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        agent = try container.decode(PokebotAgent.self, forKey: .agent)
        let rawMode = try container.decodeIfPresent(String.self, forKey: .mode) ?? PokebotMode.idle.rawValue
        mode = PokebotMode(rawValue: rawMode) ?? .idle
        automationReady = try container.decodeIfPresent(Bool.self, forKey: .automationReady) ?? false
        working = try container.decodeIfPresent(PokebotWorking.self, forKey: .working)
        latestMessage = try container.decodeIfPresent(PokebotMessage.self, forKey: .latestMessage)
        pending = try container.decodeIfPresent(PokebotPending.self, forKey: .pending) ?? PokebotPending()
        chatUrl = try container.decodeIfPresent(String.self, forKey: .chatUrl)
    }
}

struct PokebotDeliverySummary: Codable, Equatable, Identifiable {
    var id: String
    var recipientAgentId: String?
    var status: String
    var position: Int?
}

struct PokebotSendResponse: Codable, Equatable {
    var messageId: String
    var deliveries: [PokebotDeliverySummary]
}

struct PokebotDelivery: Codable, Equatable, Identifiable {
    var id: String
    var status: String
    var turnId: String?
    var error: String?
    var answer: String?

    var isTerminal: Bool {
        switch status.lowercased() {
        case "completed", "failed", "interrupted", "cancelled", "canceled":
            return true
        default:
            return false
        }
    }

    var isActive: Bool { !isTerminal }
}

// MARK: - Connection & Strip Badge

enum PokebotConnection: Equatable {
    case off
    case unconfigured
    case connecting
    case connected
    case unauthorized
    case offline(String?)
}

enum PokebotStripBadge: Equatable {
    case working
    case approval
    case question
    case takeover
    case message

    var label: String {
        switch self {
        case .working: return "Working"
        case .approval: return "Approval"
        case .question: return "Question"
        case .takeover: return "Needs you"
        case .message: return "Message"
        }
    }
}

// MARK: - Pure Support Logic

enum PokebotSupport {
    static let defaultBridgeAddress = "https://pokebot-bridge.stevmolina.com"
    static let defaultChatURL = "https://app.pokebots.xyz/app"
    static let stripWingRange: ClosedRange<CGFloat> = 84...142

    static func isEnabled(in defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: DefaultsKey.notchPokebotEnabled)
    }

    /// Normalizes a bridge URL from settings. Bare domains default to https://
    /// (localhost / 127.0.0.1 default to http://), and pasted /v1/pokebot paths
    /// or trailing slashes are stripped.
    static func baseURL(from setting: String?) -> URL? {
        var text = (setting ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { text = defaultBridgeAddress }
        if !text.contains("://") {
            let lower = text.lowercased()
            let local = lower.hasPrefix("localhost") || lower.hasPrefix("127.0.0.1") || lower.hasPrefix("[::1]")
            text = (local ? "http://" : "https://") + text
        }
        while text.hasSuffix("/") { text.removeLast() }
        for suffix in ["/v1/pokebot/state", "/v1/pokebot/messages", "/v1/pokebot/avatar", "/v1/pokebot"]
        where text.lowercased().hasSuffix(suffix) {
            text.removeLast(suffix.count)
        }
        while text.hasSuffix("/") { text.removeLast() }
        guard let url = URL(string: text),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              url.host?.isEmpty == false
        else { return nil }
        return url
    }

    static func stateURL(from setting: String?) -> URL? {
        baseURL(from: setting)?.appendingPathComponent("v1").appendingPathComponent("pokebot")
            .appendingPathComponent("state")
    }

    static func avatarURL(from setting: String?) -> URL? {
        baseURL(from: setting)?.appendingPathComponent("v1").appendingPathComponent("pokebot")
            .appendingPathComponent("avatar")
    }

    static func messagesURL(from setting: String?) -> URL? {
        baseURL(from: setting)?.appendingPathComponent("v1").appendingPathComponent("pokebot")
            .appendingPathComponent("messages")
    }

    static func deliveryURL(from setting: String?, id: String) -> URL? {
        guard !id.isEmpty else { return nil }
        return baseURL(from: setting)?.appendingPathComponent("v1").appendingPathComponent("pokebot")
            .appendingPathComponent("deliveries").appendingPathComponent(id)
    }

    static func approvalRespondURL(from setting: String?, requestId: String) -> URL? {
        guard !requestId.isEmpty else { return nil }
        return baseURL(from: setting)?.appendingPathComponent("v1").appendingPathComponent("pokebot")
            .appendingPathComponent("approvals").appendingPathComponent(requestId)
            .appendingPathComponent("respond")
    }

    static func promptAnswerURL(from setting: String?, requestId: String) -> URL? {
        guard !requestId.isEmpty else { return nil }
        return baseURL(from: setting)?.appendingPathComponent("v1").appendingPathComponent("pokebot")
            .appendingPathComponent("prompts").appendingPathComponent(requestId)
            .appendingPathComponent("answer")
    }

    static func clearContextURL(from setting: String?) -> URL? {
        baseURL(from: setting)?.appendingPathComponent("v1").appendingPathComponent("pokebot")
            .appendingPathComponent("context").appendingPathComponent("clear")
    }

    /// Resolves the UI mode with strict priority so urgent human-in-the-loop
    /// states (approval, question, takeover) always surface ahead of working
    /// or message states.
    static func effectiveMode(state: PokebotState, activeDelivery: PokebotDelivery? = nil) -> PokebotMode {
        if !state.pending.approvals.isEmpty { return .approval }
        if !state.pending.prompts.isEmpty { return .question }
        if !state.pending.browserTakeovers.isEmpty { return .takeover }
        if state.working != nil { return .working }
        if let delivery = activeDelivery, delivery.isActive { return .working }
        if state.mode == .working { return .working }
        if let msg = state.latestMessage, !msg.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return .message
        }
        return .idle
    }

    /// Which closed-island badge Pokebot claims, or nil when idle / already read.
    static func stripBadge(mode: PokebotMode, hasUnread: Bool) -> PokebotStripBadge? {
        switch mode {
        case .approval: return .approval
        case .question: return .question
        case .takeover: return .takeover
        case .working: return .working
        case .message: return hasUnread ? .message : nil
        case .idle: return nil
        }
    }

    /// Identity line status word beside "Pokebot".
    static func statusWord(for mode: PokebotMode) -> String {
        switch mode {
        case .approval: return "needs approval"
        case .question: return "asks"
        case .takeover: return "needs you"
        case .working: return "working"
        case .message: return "replied"
        case .idle: return "ready"
        }
    }

    static func parseISO8601(_ value: String?) -> Date? {
        guard let value, !value.isEmpty else { return nil }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = fractional.date(from: value) { return date }
        let standard = ISO8601DateFormatter()
        standard.formatOptions = [.withInternetDateTime]
        return standard.date(from: value)
    }

    /// Quiet relative timestamp ("now", "2m", "3h", "1d").
    static func relativeTime(from iso8601: String?, now: Date = Date()) -> String {
        guard let date = parseISO8601(iso8601) else { return "" }
        let seconds = max(0, Int(now.timeIntervalSince(date)))
        if seconds < 45 { return "now" }
        let minutes = seconds / 60
        if minutes < 60 { return "\(max(1, minutes))m" }
        let hours = minutes / 60
        if hours < 24 { return "\(hours)h" }
        let days = hours / 24
        return "\(days)d"
    }

    /// A finished delivery's answer as a reply to show, or nil when it carried none.
    static func answerMessage(for delivery: PokebotDelivery, now: Date = Date()) -> PokebotMessage? {
        guard delivery.isTerminal,
              let answer = delivery.answer?.trimmingCharacters(in: .whitespacesAndNewlines), !answer.isEmpty
        else { return nil }
        let stamp = ISO8601DateFormatter().string(from: now)
        return PokebotMessage(id: "delivery-\(delivery.id)", text: answer, createdAt: stamp, author: "assistant")
    }

    /// Whether two reply texts are the same message, ignoring outer whitespace.
    static func sameReply(_ lhs: String, _ rhs: String) -> Bool {
        lhs.trimmingCharacters(in: .whitespacesAndNewlines) == rhs.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func pollInterval(mode: PokebotMode, failureCount: Int) -> TimeInterval {
        if failureCount > 0 {
            return min(15, 2.0 * pow(2.0, Double(min(failureCount - 1, 4))))
        }
        return mode == .working ? 1.5 : 5.0
    }
}
