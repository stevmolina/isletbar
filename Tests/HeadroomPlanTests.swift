// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum HeadroomPlanTests {
    static let now = Date(timeIntervalSince1970: 1_800_000_000)
    static let day: TimeInterval = 86_400

    /// A window `elapsed` of the way through.
    static func window(_ used: Double, days: Double = 7, elapsed: Double, label: String = "") -> HeadroomPlan.Window {
        let length = days * day
        return .init(label: label, used: used, length: length, resetsAt: now.addingTimeInterval(length * (1 - elapsed)))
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
        suite.expect(plan("Quiet", [window(0.35, elapsed: 0.07)]).projected == nil, "pace waits until a tenth of the window")
        suite.expect(plan("Open", [window(0.20, elapsed: 0.10)]).projected != nil, "pace starts at a tenth of the window")
        suite.expect(plan("Out", [window(1, elapsed: 0.5)]).status == .out, "a spent plan is out")
        let untouched = plan("Untouched", [.init(label: "", used: 0, length: 7 * day, resetsAt: nil)])
        suite.expect(untouched.status == .untouched && untouched.projected == nil, "an unused plan without a reset is untouched")
        suite.expect(HeadroomPlan(id: "", provider: nil, name: "", detail: nil, windows: [], now: now) == nil, "no windows, no plan")

        let month = plan("Month", [window(0.01, elapsed: 0.2), window(0.9, days: 30, elapsed: 0.76)])
        suite.expect(month.status == .hot && month.left < 0.11, "a month about to end decides over a fresh week")
        let week = plan("Week", [window(0.6, elapsed: 0.3, label: "Weekly"), window(0.2, days: 30, elapsed: 0.5, label: "Monthly")])
        suite.expect(week.status == .hot && week.main.label == "Monthly" && week.shortWarning?.label == "Weekly",
                     "a hot week warns beside a calm month, and the month stays the plan")
        let session = plan("Session", [window(0.95, days: 5.0 / 24, elapsed: 0.3, label: "5h"), window(0.1, elapsed: 0.5, label: "Weekly")])
        suite.expect(session.main.label == "Weekly" && session.status == .hot && session.shortWarning?.label == "5h",
                     "a hot session warns beside the week, and the week stays the plan")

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
        warningSelection(suite)
        readings(suite)
        tabs(suite)
    }

    /// Live shapes that the old "whichever window ends first" rule got wrong.
    private static func readings(_ suite: TestSuite) {
        // Halfway through a 5h window, 99.09% used is a 1.98 pace. The week
        // at 40.85% over the same share of its time is the plan.
        let gemini = plan("Gemini", [
            window(0.9909, days: 5.0 / 24, elapsed: 0.5, label: "5h"),
            window(0.4085, elapsed: 0.5, label: "Weekly"),
        ])
        suite.expect(gemini.main.label == "Weekly" && abs(gemini.main.used - 0.4085) < 0.0001,
                     "Gemini's week stays the plan when the 5h window is nearly full")
        suite.expect(gemini.status == .hot && gemini.shortWarning?.label == "5h",
                     "the 5h window warns on its own, and the plan is not used up")
        suite.expectClose(gemini.projected ?? 0, 0.4085 / 0.5, "the week's own pace stays the projection", tol: 0.001)
        suite.expect(HeadroomPlan.pick([gemini]) == nil, "a blown 5h window is not the plan to use next")
        let fiveHours = 5.0 / 24 * day
        suite.expectClose(gemini.runsOut?.timeIntervalSince(now) ?? 0, (1 - 0.9909) * 0.5 * fiveHours / 0.9909,
                          "the 5h run-out uses its own pace", tol: 1)

        let codex = plan("Codex", [window(0.35, elapsed: 0.109, label: "Weekly")])
        suite.expect(codex.status == .hot && codex.shortWarning == nil, "35% used after 10.9% of the week is already too fast")
        suite.expectClose(codex.projected ?? 0, 2.5, "the shown pace stops at two and a half", tol: 0.001)
        let weekLength = 7 * day
        let real = (1 - 0.35) * 0.109 * weekLength / 0.35
        let capped = (1 - 0.35) * weekLength / 2.5
        suite.expectClose(codex.runsOut?.timeIntervalSince(now) ?? 0, real, "the run-out date keeps the real pace", tol: 1)
        suite.expect(abs((codex.runsOut?.timeIntervalSince(now) ?? 0) - capped) > 3600,
                     "capping the shown pace does not move the run-out date")
        suite.expect(HeadroomPlan.pick([codex]) == nil, "a week that fast is not the one to use next")

        let grok = plan("Grok", [window(0.20, elapsed: 0.42, label: "Weekly")])
        suite.expect(grok.status == .spare && grok.shortWarning == nil && grok.runsOut == nil,
                     "20% used after 42% of the week still has room")
        suite.expectClose(grok.projected ?? 0, 0.20 / 0.42, "Grok's pace is what it has used over the time gone", tol: 0.001)
        suite.expect(HeadroomPlan.pick([grok, codex, gemini])?.name == "Grok", "the calm plan is the one to use next")

        let late = plan("Late", [window(0.99, days: 5.0 / 24, elapsed: 0.98, label: "5h"),
                                 window(0.20, elapsed: 0.42, label: "Weekly")])
        suite.expect(late.status == .hot && late.shortWarning?.label == "5h" && HeadroomPlan.pick([late]) == nil,
                     "a nearly spent session warns even when it will reset before running out")
        let cached = HeadroomPlan(id: "cached", provider: nil, name: "Cached", detail: nil,
                                  windows: codex.windows, now: now.addingTimeInterval(300), observedAt: now)
        suite.expect(cached?.runsOut == codex.runsOut, "a cached reading keeps the same runout date")
        suite.expectClose(window(0.15, elapsed: 0.10).projected(now) ?? 0, 1.5, "the forecast starts at exactly ten percent")
        let raw = AgentLimits(provider: .codex, windows: [
            AgentLimitWindow(id: "5h", kind: .session, minutes: 300, scope: nil, usedPercent: 99.09,
                             resetsAt: now.addingTimeInterval(fiveHours * 0.5)),
            AgentLimitWindow(id: "week", kind: .weekly, minutes: nil, scope: nil, usedPercent: 40.85,
                             resetsAt: now.addingTimeInterval(weekLength * 0.5)),
        ], observedAt: now, source: .account)
        let named = HeadroomPlan(raw, id: "codex", account: nil, now: now)
        suite.expect(named?.main.label == "Weekly" && named?.shortWarning?.label == "5h",
                     "a session limit is labeled 5h when it is the one in danger")
    }

    private static func warningSelection(_ suite: TestSuite) {
        let weekly = window(0.2, elapsed: 0.5, label: "Weekly")
        let tied = plan("Tied", [weekly, window(0.97, elapsed: 0.5, label: "Sonnet")])
        suite.expect(tied.main == weekly && tied.shortWarning?.label == "Sonnet" && tied.status == .hot,
                     "a separate model quota warns without replacing the weekly headline")
        let windows = [window(0.8, days: 5.0 / 24, elapsed: 0.5, label: "5h"),
                       window(0.6, elapsed: 0.4, label: "Weekly"),
                       window(0.2, days: 30, elapsed: 0.5, label: "Monthly")]
        func cached(_ seconds: Double) -> HeadroomPlan? {
            HeadroomPlan(id: "cache", provider: nil, name: "Cache", detail: nil,
                         windows: windows, now: now.addingTimeInterval(seconds), observedAt: now)
        }
        suite.expect(cached(900)?.shortWarning?.label == "5h", "time alone cannot switch the warning")
        suite.expect(cached(900)?.runsOut == now.addingTimeInterval(2250), "the original countdown stays fixed")
        suite.expect(cached(2300)?.runsOut == nil, "an expired countdown is hidden")
        for (minutes, label) in [(60, "1h"), (90, "90m"), (300, "5h"), (720, "12h")] {
            let limit = AgentLimitWindow(id: "session", kind: .session, minutes: minutes, scope: nil,
                                         usedPercent: 80, resetsAt: now.addingTimeInterval(Double(minutes) * 30))
            let limits = AgentLimits(provider: .codex, windows: [limit], observedAt: now, source: .account)
            suite.expect(HeadroomPlan(limits, id: "c", account: nil, now: now)?.main.label == label,
                         "session label matches its duration of \(minutes) minutes")
        }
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
