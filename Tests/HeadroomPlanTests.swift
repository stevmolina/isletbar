// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum HeadroomPlanTests {
    static let now = Date(timeIntervalSince1970: 1_800_000_000)
    static let day: TimeInterval = 86_400

    /// A window `elapsed` of the way through.
    static func window(_ used: Double, days: Double = 7, elapsed: Double) -> HeadroomPlan.Window {
        let length = days * day
        return .init(label: "", used: used, length: length, resetsAt: now.addingTimeInterval(length * (1 - elapsed)))
    }
    static func plan(_ name: String, _ windows: [HeadroomPlan.Window], detail: String? = nil) -> HeadroomPlan {
        HeadroomPlan(id: name + (detail ?? ""), provider: nil, name: name, detail: detail, windows: windows, now: now)!
    }

    static func run(_ suite: TestSuite) {
        let spare = plan("Spare", [window(0.19, elapsed: 0.34)])
        suite.expect(spare.status == .spare && abs((spare.unused ?? 0) - 0.44) < 0.01, "a slow week says how much would go unused")
        let hot = plan("Hot", [window(0.48, elapsed: 0.32)])
        suite.expect(hot.status == .hot, "a fast week runs out early")
        suite.expectClose(hot.runsOut?.timeIntervalSince(now) ?? 0, 0.52 * 0.32 * 7 * day / 0.48,
                          "it runs out when the rest is spent at the same pace", tol: 1)
        suite.expect(plan("Early", [window(0.02, elapsed: 0.02)]).status == .early, "the first hours of a week forecast nothing")
        suite.expect(plan("Out", [window(1, elapsed: 0.5)]).status == .out, "a spent plan is out")
        let untouched = plan("Untouched", [.init(label: "", used: 0, length: 7 * day, resetsAt: nil)])
        suite.expect(untouched.status == .untouched && untouched.projected == nil, "an unused plan without a reset is untouched")
        suite.expect(HeadroomPlan(id: "", provider: nil, name: "", detail: nil, windows: [], now: now) == nil, "no windows, no plan")

        let month = plan("Month", [window(0.01, elapsed: 0.2), window(0.9, days: 30, elapsed: 0.76)])
        suite.expect(month.status == .hot && month.left < 0.11, "a month about to end decides over a fresh week")
        let week = plan("Week", [window(0.6, elapsed: 0.3), window(0.2, days: 30, elapsed: 0.5)])
        suite.expect(week.status == .hot && week.main.used == 0.6, "a week about to end decides over a calm month")
        let session = plan("Session", [window(0.95, days: 5 / 24, elapsed: 0.3), window(0.1, elapsed: 0.5)])
        suite.expect(session.status == .spare, "a session never decides while a week is known")

        suite.expect(HeadroomPlan.pick([hot, untouched, spare])?.name == "Spare", "room that would expire goes first")
        suite.expect(HeadroomPlan.pick([hot, session, untouched])?.name == "Untouched", "a plan with a spent session is not next")
        suite.expect(HeadroomPlan.pick([hot]) == nil, "a plan about to run out is never next")
        suite.expect(HeadroomPlan.easeOff([spare, month, hot])?.name == (hot.runsOut! < month.runsOut! ? "Hot" : "Month"),
                     "the plan that ends first is the one to ease off")
        let two = HeadroomPlan.ranked([plan("A", [window(0.1, elapsed: 0.5)], detail: "x"), plan("A", [window(0.2, elapsed: 0.5)], detail: "y"),
                                       plan("B", [window(0.3, elapsed: 0.5)], detail: "z")])
        suite.expect(two.map(\.detail) == ["x", "y", nil], "accounts show only when a provider has two")
        suite.expect(HeadroomPlan.short("me@gmail.com") == "me" && HeadroomPlan.short("me@acme.com") == "Acme",
                     "an account reads as one word")
        tabs(suite)
    }

    private static func tabs(_ suite: TestSuite) {
        let all = NotchAgentSupport.tiles(cards: NotchAgentCard.allCases, providers: [.claude, .codex])
        suite.expect(NotchAgentSupport.tabs(all) == [.limits, .usage, .pace], "every view shows by default")
        let split = NotchAgentTab.allCases.flatMap { NotchAgentSupport.rows(all, tab: $0, ordered: false, width: 520).joined().map(\.id) }
        suite.expect(Set(split) == Set(all.filter { $0.card != .models }.map(\.id)) && split.count == Set(split).count,
                     "each card lives in exactly one view")
        suite.expect(NotchAgentSupport.rows(all, tab: .usage, ordered: false, width: 520).first?.first?.card == .trend,
                     "the trend leads Usage until the person orders the cards")
        let noLimits = all.filter { $0.card != .limits && $0.card != .live && $0.card != .resets }
        suite.expect(NotchAgentSupport.tabs(noLimits) == [.usage] && NotchAgentSupport.tab(.pace, tiles: noLimits) == .usage,
                     "hidden limits take Limits and Pace with them")
        suite.expect(NotchAgentSupport.pageHeight([], tab: .limits, ordered: false, width: 520) == 0, "no cards, no page")
        suite.expect(NotchAgentSupport.pageHeight(all, tab: .pace, ordered: false, width: 520) == 24 + 160 + 62 + 20,
                     "Pace is as tall as its two cards")
    }
}
