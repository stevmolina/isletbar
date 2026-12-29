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

        /// Forecasts stay quiet until this share of the window has passed.
        static let warmup = 0.10
        /// A shown pace never claims more than two and a half times the allowance.
        static let projectionCap = 2.5

        func elapsed(_ now: Date) -> Double? {
            guard let length, length > 0, let resetsAt, resetsAt > now else { return nil }
            return min(1, max(0, (length - resetsAt.timeIntervalSince(now)) / length))
        }

        /// Share of the allowance this pace would use by the reset.
        /// Nil during the first tenth of the window. The number stops at 2.5.
        func projected(_ now: Date) -> Double? {
            pace(now).map { min(Self.projectionCap, $0) }
        }

        /// When the allowance ends, if that comes before the reset.
        /// The date uses the real pace, so the 2.5 cap cannot move it.
        func runsOut(_ now: Date) -> Date? {
            guard let length, used > 0, used < 1, let pace = pace(now), pace > 1.05 else { return nil }
            return now.addingTimeInterval((1 - used) * length / pace)
        }

        /// Uncapped pace: share used divided by share of the window elapsed.
        fileprivate func pace(_ now: Date) -> Double? {
            guard let elapsed = elapsed(now), elapsed >= Self.warmup else { return nil }
            return used / elapsed
        }

        /// Already spent, or heading past the allowance.
        fileprivate func inDanger(_ now: Date) -> Bool {
            if used >= 0.97 { return true }
            return (pace(now) ?? 0) > 1.05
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
    /// The window that decides: the longest one.
    let main: Window
    /// A secondary quota that is spent, or projected past its allowance.
    let shortWarning: Window?
    let status: Status
    let projected: Double?
    let runsOut: Date?

    var left: Double { 1 - main.used }
    /// What can be spent right now: a full session caps a roomy week.
    var usable: Double { 1 - (windows.map(\.used).max() ?? 0) }
    var unused: Double? { projected.map { max(0, 1 - $0) } }

    init?(id: String, provider: AgentProvider?, name: String, detail: String?, windows: [Window], now: Date, observedAt: Date? = nil) {
        // Match Headroom's first longest quota, keeping same-duration
        // model limits eligible for a separate warning.
        guard let primary = windows.indices.max(by: {
            (windows[$0].length ?? 0) < (windows[$1].length ?? 0)
        }) else { return nil }
        self.id = id; self.provider = provider; self.name = name; self.detail = detail; self.windows = windows
        let main = windows[primary]
        self.main = main
        // A cached reading must keep the same warning and countdown.
        let at = min(observedAt ?? now, now)
        let warning = windows.indices.filter { $0 != primary }
            .map { windows[$0] }.filter { $0.inDanger(at) }
            .max { ($0.pace(at) ?? 0) < ($1.pace(at) ?? 0) }
        self.shortWarning = warning
        projected = main.projected(now)
        runsOut = [main.runsOut(at), warning?.runsOut(at)].compactMap { $0 }.filter { $0 > now }.min()
        if main.used >= 1 { status = .out }
        else if warning != nil || (projected ?? 0) > 1.05 { status = .hot }
        else if let elapsed = main.elapsed(now), elapsed < Window.warmup { status = .early }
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
            let label: String
            if session {
                let minutes = window.minutes ?? 300
                label = minutes.isMultiple(of: 60) ? "\(minutes / 60)h" : "\(minutes)m"
            } else {
                label = window.kind == .weekly ? "Weekly" : ""
            }
            windows.append(Window(label: label, used: window.usedFraction,
                                  length: window.minutes.map { Double($0) * 60 } ?? known, resetsAt: window.resetsAt))
        }
        self.init(id: id, provider: limits.provider, name: limits.provider.displayName,
                  detail: Self.short(account), windows: windows, now: now, observedAt: limits.observedAt)
    }

    /// An online reading's window, from the name it goes by.
    static func length(_ label: String) -> TimeInterval? {
        let raw = label.lowercased()
        if raw.contains("5h") || raw.contains("5 hour") || raw.contains("session") { return 18_000 }
        if raw.contains("day") || raw == "24h" { return 86_400 }
        if raw.contains("week") || ["opus", "sonnet", "fable"].contains(raw) { return 604_800 }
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
