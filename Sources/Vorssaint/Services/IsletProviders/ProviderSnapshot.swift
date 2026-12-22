import Foundation

struct ProviderSnapshot {
    var cards: [ProviderUsage] = []
    var sessions: [SessionRow] = []
    var issues: [String] = []

    mutating func normalize() {
        var seen = Set<[String]>()
        cards = cards.filter { card in
            var name = card.provider.lowercased()
            if name == "opencode go" { name = "opencode" }
            let group = name == "antigravity" ? card.account?.label : nil
            let account = card.account?.id ?? card.account?.label ?? ""
            let identity = group ?? card.email ?? account
            return seen.insert([name, identity.lowercased()]).inserted
        }
        seen.removeAll()
        sessions = sessions.filter { seen.insert([$0.client.lowercased(), $0.sessionId]).inserted }
    }

    /// tokscale now and then leaves out a card it gave a moment ago, such as one
    /// Antigravity group. The last reading stands in until `lifetime` passes.
    func filling(from previous: Self?, readAt: inout [String: Date], now: Date, lifetime: TimeInterval = 30 * 60) -> Self {
        var result = self
        let present = Set(cards.map(Self.key))
        for key in present { readAt[key] = now }
        for card in previous?.cards ?? [] {
            let key = Self.key(card)
            if !present.contains(key), let read = readAt[key], now.timeIntervalSince(read) < lifetime { result.cards.append(card) }
        }
        let kept = Set(result.cards.map(Self.key))
        readAt = readAt.filter { kept.contains($0.key) }
        return result
    }

    static func fetch(allowed: Bool, sessions: Bool = true, locate: () -> Tokscale? = { Tokscale.locate(override: nil) }) async -> Self {
        var result = Self()
        guard allowed, !Task.isCancelled else { return result }
        if let cli = locate() {
            do {
                let usage = try await cli.usage()
                result.cards = usage.cards
                if !usage.problems.isEmpty { result.issues.append("Some limits failed. Check sign-in in the provider apps.") }
            } catch { result.issues.append("Limits unavailable. Check tokscale and provider sign-ins.") }
            guard !Task.isCancelled else { return Self() }
            // The session history takes far longer than the limits, so the AI page skips it.
            if sessions {
                _ = await cli.antigravitySync()
                guard !Task.isCancelled else { return Self() }
                do { result.sessions = try await cli.sessionsToday().sessions }
                catch { result.issues.append("Sessions unavailable. Use the bundled tokscale build.") }
            }
        } else { result.issues.append("No tokscale found. Build with Tools/build-tokscale.sh.") }
        guard !Task.isCancelled else { return Self() }
        for i in result.cards.indices where result.cards[i].provider == "Claude" && result.cards[i].email == nil {
            result.cards[i].email = ClaudeExtraAccounts.defaultEmail()
        }
        result.cards += await ClaudeExtraAccounts.readAll()
        guard !Task.isCancelled else { return Self() }
        if let muse = await Muse.read() {
            result.cards.removeAll { $0.provider == "Muse" && (try? muse.get()) != nil }
            result.add(muse, "Muse")
        }
        guard !Task.isCancelled else { return Self() }
        if let go = await OpenCode.read() { result.add(go, "OpenCode") }
        result.normalize()
        return result
    }

    /// The cards the AI page adds beside its own: every reading except Codex
    /// and the Claude account it already shows, and those with nothing to say.
    func pageCards(shownClaudeEmail: String?) -> [ProviderUsage] {
        cards.filter { card in
            guard !card.metrics.isEmpty || card.credit?.balance != nil else { return false }
            switch card.provider.lowercased() {
            case "codex": return false
            case "claude":
                guard let email = card.email, let shownClaudeEmail else { return false }
                return email.lowercased() != shownClaudeEmail.lowercased()
            default: return true
            }
        }
    }

    /// Tells two cards of one provider apart: Antigravity's quota groups, or
    /// two accounts.
    static func key(_ card: ProviderUsage) -> String {
        [card.provider, card.account?.id ?? card.account?.label ?? "", card.email ?? ""].joined(separator: "|").lowercased()
    }

    mutating func add(_ response: Result<ProviderUsage, ProviderProblem>, _ name: String) {
        switch response {
        case .success(let card): cards.append(card)
        case .failure: issues.append("\(name) unavailable. Check sign-in.")
        }
    }

    static var sample: Self {
        let names = ["Claude", "Codex", "Antigravity", "Antigravity", "Grok", "Cursor", "Muse", "OpenCode"]
        let cards = names.enumerated().map { index, name -> ProviderUsage in
            let group = index == 2 ? "Gemini" : "Claude / GPT"
            let left = Double(86 - index * 9)
            let metric = ProviderUsage.Metric(label: "Weekly", usedPercent: 100-left,
                remainingPercent: left, remainingLabel: name == "Cursor" ? "23 credits" : nil,
                resetsAt: Date().addingTimeInterval(86400))
            return ProviderUsage(provider: name, plan: nil,
                account: name == "Antigravity" ? .init(id: nil, label: group) : nil,
                metrics: [metric], resetCredits: nil)
        }
        let json = #"[{"client":"gemini","sessionId":"demo","cost":1.25,"models":["Gemini"]}]"#
        return Self(cards: cards, sessions: (try? JSONDecoder().decode([SessionRow].self, from: Data(json.utf8))) ?? [])
    }
}
