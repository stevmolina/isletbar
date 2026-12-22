// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// One plan's allowance and where its pace takes it by the next reset.
struct HeadroomPlan: Identifiable, Equatable {
    struct Window: Equatable {
        let label: String
        let used: Double
        let length: TimeInterval?
        let resetsAt: Date?

        var long: Bool { (length ?? 0) >= 86_400 }

        func elapsed(_ now: Date) -> Double? {
            guard let length, length > 0, let resetsAt, resetsAt > now else { return nil }
            return min(1, max(0, 1 - resetsAt.timeIntervalSince(now) / length))
        }

        /// The share used by the reset if the pace holds. The first hours of
        /// a window say nothing yet.
        func projected(_ now: Date) -> Double? {
            guard let elapsed = elapsed(now), elapsed >= 0.05 else { return nil }
            return used / elapsed
        }

        /// When the allowance ends, if that comes before the reset.
        func runsOut(_ now: Date) -> Date? {
            guard let length, used > 0, used < 1, let elapsed = elapsed(now),
                  let projected = projected(now), projected > 1.05 else { return nil }
            return now.addingTimeInterval((1 - used) * elapsed * length / used)
        }
    }

    /// Best to spend first.
    enum Status: Int { case spare, untouched, steady, early, hot, out }

    let id: String
    let provider: AgentProvider?
    let name: String
    /// Which account or quota group, when the provider has more than one.
    var detail: String?
    let windows: [Window]
    /// The window that decides: the one that ends first, or the longest.
    let main: Window
    let status: Status
    let projected: Double?
    let runsOut: Date?

    var left: Double { 1 - main.used }
    /// What can be spent right now: a full session caps a roomy week.
    var usable: Double { 1 - (windows.map(\.used).max() ?? 0) }
    var unused: Double? { projected.map { max(0, 1 - $0) } }

    init?(id: String, provider: AgentProvider?, name: String, detail: String?, windows: [Window], now: Date) {
        guard !windows.isEmpty else { return nil }
        self.id = id; self.provider = provider; self.name = name; self.detail = detail; self.windows = windows
        // Sessions renew within hours, so they never decide while a longer window is known.
        let long = windows.filter(\.long)
        let deciding = long.isEmpty ? windows : long
        let ending = deciding.filter { $0.runsOut(now) != nil }
            .min { ($0.runsOut(now) ?? .distantFuture) < ($1.runsOut(now) ?? .distantFuture) }
        let main = deciding.first { $0.used >= 0.97 } ?? ending
            ?? deciding.max { ($0.length ?? 0) < ($1.length ?? 0) } ?? windows[0]
        self.main = main
        projected = main.projected(now)
        runsOut = main.runsOut(now)
        if main.used >= 0.97 { status = .out }
        else if runsOut != nil { status = .hot }
        else if main.used < 0.005 { status = .untouched }
        else if let projected { status = projected < 0.7 ? .spare : .steady }
        else { status = .early }
    }

    /// The provider's own limits. A model's separate allowance is left out.
    init?(_ limits: AgentLimits, id: String, account: String?, now: Date) {
        var windows: [Window] = []
        for raw in limits.windows where raw.scope == nil {
            let window = AgentLimitSupport.current(raw, at: now)
            let session = window.kind == .session
            let known: TimeInterval? = session ? 18_000 : window.kind == .weekly ? 604_800 : nil
            windows.append(Window(label: "", used: window.usedFraction,
                                  length: window.minutes.map { Double($0) * 60 } ?? known, resetsAt: window.resetsAt))
        }
        self.init(id: id, provider: limits.provider, name: limits.provider.displayName,
                  detail: Self.short(account), windows: windows, now: now)
    }

    /// An online reading's window, from the name it goes by.
    static func length(_ label: String) -> TimeInterval? {
        let raw = label.lowercased()
        if raw.contains("5h") || raw.contains("session") { return 18_000 }
        if raw.contains("week") { return 604_800 }
        return raw.contains("month") ? 2_592_000 : nil
    }

    /// An email says which account in one word: its company, or its name.
    static func short(_ account: String?) -> String? {
        guard let account else { return nil }
        let parts = account.split(separator: "@")
        guard parts.count == 2 else { return account }
        let domain = parts[1].split(separator: ".").first.map(String.init) ?? ""
        return ["gmail", "icloud", "outlook", "hotmail"].contains(domain.lowercased()) ? String(parts[0]) : domain.capitalized
    }

    /// Room that would expire first, then untouched plans, then the rest.
    /// The account matters only when a provider has more than one.
    static func ranked(_ all: [Self]) -> [Self] {
        all.enumerated().sorted { a, b in
            let x = a.element, y = b.element
            if x.status != y.status { return x.status.rawValue < y.status.rawValue }
            let p = x.unused ?? x.left, q = y.unused ?? y.left
            return p != q ? p > q : a.offset < b.offset
        }.map { entry in
            var plan = entry.element
            if all.filter({ $0.name == plan.name }).count < 2 { plan.detail = nil }
            return plan
        }
    }

    /// The plan to use next, never one about to run out or with a spent session.
    static func pick(_ plans: [Self]) -> Self? {
        ranked(plans).first { $0.status.rawValue <= Status.early.rawValue && $0.usable > 0.15 }
    }

    static func easeOff(_ plans: [Self]) -> Self? {
        plans.filter { $0.status == .hot }.min { ($0.runsOut ?? .distantFuture) < ($1.runsOut ?? .distantFuture) }
    }
}
