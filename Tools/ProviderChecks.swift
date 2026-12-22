import Foundation

@main enum ProviderChecks {
    static func main() async throws {
        var invoked = false
        let off = await ProviderSnapshot.fetch(allowed: false) { invoked = true; return nil }
        precondition(!invoked && off.cards.isEmpty)
        let json = #"[{"provider":"Antigravity","account":{"label":"Gemini"},"metrics":[{"label":"5h","remaining_percent":30,"used_percent":70,"resets_at":"2026-12-19T08:00:00.123Z"}]},{"provider":"Antigravity","account":{"label":"Claude/GPT"},"metrics":[]},{"provider":"Cursor","metrics":[],"credit_status":{"balance":"23"}},{"provider":"New","metrics":[]}]"#
        let cards = try Tokscale.decoder.decode([ProviderUsage].self, from: Data(json.utf8))
        let rows = try Tokscale.decoder.decode(SessionsReport.self, from: Data(#"{"sessions":[{"client":"gemini","sessionId":"one","cost":1.25}],"totalCost":1.25}"#.utf8))
        var view = ProviderSnapshot(cards: cards+cards, sessions: rows.sessions+rows.sessions)
        view.normalize()
        precondition(view.cards.count == 4 && view.cards[0].metrics.first?.resetsAt != nil)
        precondition(view.cards[2].credit?.balance == "23")
        precondition(view.sessions.count == 1 && view.sessions.first?.cost == 1.25)
        let claude = ProviderUsage(provider: "Claude", plan: nil, account: nil, email: "a@x.co", metrics: cards[0].metrics, resetCredits: nil)
        var other = claude; other.email = "b@x.co"
        var codex = claude; codex.provider = "Codex"
        let page = ProviderSnapshot(cards: [claude, other, codex] + cards).pageCards(shownClaudeEmail: "A@x.co")
        precondition(page.map(\.provider) == ["Claude", "Antigravity", "Cursor"] && page[0].email == "b@x.co")
        var readAt: [String: Date] = [:]
        let start = Date()
        let full = ProviderSnapshot(cards: [cards[0], cards[1]]).filling(from: nil, readAt: &readAt, now: start)
        let partial = ProviderSnapshot(cards: [cards[1]]).filling(from: full, readAt: &readAt, now: start + 300)
        precondition(partial.cards.count == 2)
        precondition(ProviderSnapshot(cards: [cards[1]]).filling(from: partial, readAt: &readAt, now: start + 1801).cards.count == 1)
        print("PASS: disabled access, usage, groups, resets, credits, unknown client and session deduplication")
        if CommandLine.arguments.count == 2 {
            let cli = Tokscale(executable: URL(fileURLWithPath: CommandLine.arguments[1]))
            let usage = try await cli.usage()
            let sessions = try await cli.sessionsToday()
            print("Clean Mac: \(usage.cards.count) cards, \(sessions.sessions.count) sessions")
        }
    }
}
