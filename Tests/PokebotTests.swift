// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// The Pokebot page's contract with the Pokebots bridge: the state format,
/// which mode wins, the closed-island badge, addresses, and the Keychain token.
enum PokebotTests {
    private static let agent = PokebotAgent(id: "agent-1", name: "Pokebot", title: "Captain",
                                            model: "m", serverName: "Personal VPS")

    static func run(_ suite: TestSuite) {
        // The bridge's live answer, verbatim.
        let live = """
        {"agent":{"id":"agent-08581691","name":"Pokebot","title":"Captain of all bots on this server","model":"gpt-6.3-astra","serverName":"Personal VPS"},"mode":"message","automationReady":true,"working":null,"latestMessage":{"id":"msg_1","text":"Ready","createdAt":"2026-12-21T15:49:07.288Z","author":"assistant"},"pending":{"prompts":[],"approvals":[],"browserTakeovers":[]},"chatUrl":"https://app.pokebots.xyz/app"}
        """
        let state = try? JSONDecoder().decode(PokebotState.self, from: Data(live.utf8))
        suite.expect(state?.mode == .message && state?.latestMessage?.text == "Ready"
                     && state?.agent.serverName == "Personal VPS" && state?.working == nil,
                     "the bridge's live state decodes")
        let sparse = try? JSONDecoder().decode(PokebotState.self, from: Data("""
        {"agent":{"id":"a","name":"Pokebot"},"mode":"dancing"}
        """.utf8))
        suite.expect(sparse?.mode == .idle && sparse?.pending.approvals.isEmpty == true && sparse?.automationReady == false,
                     "an unknown mode and missing fields fall back instead of failing")
        let pendingJSON = """
        {"agent":{"id":"a","name":"Pokebot"},"mode":"approval","pending":{"prompts":[{"requestId":"p1","requiresOpenBot":false,"questions":[{"id":"q1","question":"Which?","options":[{"label":"A"},{"label":"B","description":"b"}]}]}],"approvals":[{"requestId":"r1","kind":"exec","command":"ls","cwd":"/srv"}]}}
        """
        let pending = try? JSONDecoder().decode(PokebotState.self, from: Data(pendingJSON.utf8))
        suite.expect(pending?.pending.approvals.first?.command == "ls"
                     && pending?.pending.prompts.first?.questions.first?.options?.count == 2
                     && pending?.pending.browserTakeovers.isEmpty == true,
                     "pending approvals and questions decode, and a missing list reads empty")

        // What Steven must act on comes first.
        var all = PokebotState(agent: agent, mode: .message,
                               working: PokebotWorking(deliveryId: "d", status: "running", task: "t"),
                               latestMessage: PokebotMessage(id: "m", text: "hi", createdAt: nil, author: "assistant"),
                               pending: PokebotPending(prompts: [PokebotPrompt(requestId: "p", requiresOpenBot: false, questions: [])],
                                                       approvals: [PokebotApproval(requestId: "r")],
                                                       browserTakeovers: [PokebotBrowserTakeover(requestId: "b", requiresOpenBot: true)]))
        suite.expect(PokebotSupport.effectiveMode(state: all) == .approval, "an approval outranks everything")
        all.pending.approvals = []
        suite.expect(PokebotSupport.effectiveMode(state: all) == .question, "then a question")
        all.pending.prompts = []
        suite.expect(PokebotSupport.effectiveMode(state: all) == .takeover, "then a browser takeover")
        all.pending.browserTakeovers = []
        suite.expect(PokebotSupport.effectiveMode(state: all) == .working, "then work in progress")
        all.working = nil
        suite.expect(PokebotSupport.effectiveMode(state: all) == .message, "then the latest reply")
        let sent = PokebotDelivery(id: "d2", status: "queued", turnId: nil, error: nil, answer: nil)
        suite.expect(PokebotSupport.effectiveMode(state: all, activeDelivery: sent) == .working,
                     "a message just sent shows as working before the bridge reports it")
        all.latestMessage = nil
        suite.expect(PokebotSupport.effectiveMode(state: all) == .idle, "with nothing to show it is ready")

        // The closed island.
        suite.expect(PokebotSupport.stripBadge(mode: .message, hasUnread: false) == nil
                     && PokebotSupport.stripBadge(mode: .message, hasUnread: true) == .message
                     && PokebotSupport.stripBadge(mode: .idle, hasUnread: true) == nil
                     && PokebotSupport.stripBadge(mode: .approval, hasUnread: false) == .approval
                     && PokebotSupport.stripBadge(mode: .working, hasUnread: false) == .working,
                     "a read reply leaves the closed island free; work and approvals claim it")
        suite.expect(NotchSupport.compactActivities(timer: false, downloads: false, pokebot: true, agents: true,
                                                    calendar: false, music: true) == [.pokebot, .agents, .music],
                     "Pokebot waits only behind the timer, watch and downloads")
        suite.expect(NotchCompactActivity.pokebot.module == .pokebot, "the strip opens the Pokebot page")

        // Delivery answers.
        let done = PokebotDelivery(id: "d3", status: "completed", turnId: "t", error: nil, answer: "  Ready \n")
        suite.expect(done.isTerminal && PokebotSupport.answerMessage(for: done)?.text == "Ready",
                     "a completed delivery's answer becomes the reply")
        suite.expect(PokebotSupport.answerMessage(for: PokebotDelivery(id: "d4", status: "running", turnId: nil,
                                                                        error: nil, answer: "x")) == nil
                     && PokebotSupport.answerMessage(for: PokebotDelivery(id: "d5", status: "failed", turnId: nil,
                                                                           error: "e", answer: nil)) == nil,
                     "a running or empty delivery shows no answer")
        suite.expect(PokebotSupport.sameReply("Ready\n", " Ready"), "the bridge's copy of a reply matches the delivery's")

        // Addresses.
        let base = "https://pokebot-bridge.stevmolina.com"
        suite.expect(PokebotSupport.baseURL(from: nil)?.absoluteString == base
                     && PokebotSupport.baseURL(from: "  ")?.absoluteString == base, "empty means the default bridge")
        suite.expect(PokebotSupport.baseURL(from: "pokebot-bridge.stevmolina.com/")?.absoluteString == base
                     && PokebotSupport.baseURL(from: base + "/v1/pokebot/state")?.absoluteString == base,
                     "a bare host gets https, and a pasted endpoint path is dropped")
        suite.expect(PokebotSupport.baseURL(from: "localhost:8787")?.absoluteString == "http://localhost:8787",
                     "a local bridge uses http")
        suite.expect(PokebotSupport.baseURL(from: "ftp://x") == nil, "only http and https are accepted")
        suite.expect(PokebotSupport.deliveryURL(from: base, id: "abc")?.absoluteString == base + "/v1/pokebot/deliveries/abc"
                     && PokebotSupport.deliveryURL(from: base, id: "") == nil
                     && PokebotSupport.approvalRespondURL(from: base, requestId: "r")?.path == "/v1/pokebot/approvals/r/respond"
                     && PokebotSupport.promptAnswerURL(from: base, requestId: "p")?.path == "/v1/pokebot/prompts/p/answer"
                     && PokebotSupport.clearContextURL(from: base)?.path == "/v1/pokebot/context/clear",
                     "every endpoint builds from the base")

        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let iso = ISO8601DateFormatter()
        suite.expect(PokebotSupport.relativeTime(from: iso.string(from: now.addingTimeInterval(-10)), now: now) == "now"
                     && PokebotSupport.relativeTime(from: iso.string(from: now.addingTimeInterval(-120)), now: now) == "2m"
                     && PokebotSupport.relativeTime(from: "2026-12-21T15:49:07.288Z",
                                                    now: PokebotSupport.parseISO8601("2026-12-21T18:50:00Z")!) == "3h"
                     && PokebotSupport.relativeTime(from: nil, now: now).isEmpty,
                     "the timestamp reads now, minutes, hours, and fractional seconds parse")
        suite.expect(PokebotSupport.pollInterval(mode: .working, failureCount: 0) == 1.5
                     && PokebotSupport.pollInterval(mode: .idle, failureCount: 0) == 5
                     && PokebotSupport.pollInterval(mode: .idle, failureCount: 9) == 15,
                     "working polls every 1.5 s and failures back off to 15 s")

        // Settings.
        let domain = "com.stevmolina.isletbar.tests.pokebot.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: domain)!
        defer { defaults.removePersistentDomain(forName: domain) }
        suite.expect(!PokebotSupport.isEnabled(in: defaults)
                     && !NotchSupport.modules(in: defaults).contains(.pokebot), "the Pokebot page is off until turned on")
        defaults.set(true, forKey: DefaultsKey.notchPokebotEnabled)
        suite.expect(NotchSupport.modules(in: defaults).contains(.pokebot), "turning it on adds the page")
        // Registering would leak into every suite in this process; read the table instead.
        suite.expect(Defaults.registeredDefaults[DefaultsKey.notchPokebotBridgeURL] as? String == base
                     && Defaults.registeredDefaults[DefaultsKey.notchPokebotEnabled] as? Bool == false,
                     "the bridge address defaults to Contabo's and the page starts off")

        // The token lives only in the Keychain.
        let service = "com.stevmolina.isletbar.pokebot.tests.\(UUID().uuidString)"
        suite.expect(PokebotTokenStore.read(service: service) == nil, "no token before saving")
        suite.expect(!PokebotTokenStore.save("   ", service: service), "a blank token is refused")
        suite.expect(PokebotTokenStore.save("  secret-1\n", service: service)
                     && PokebotTokenStore.read(service: service) == "secret-1", "a saved token reads back trimmed")
        suite.expect(PokebotTokenStore.save("secret-2", service: service)
                     && PokebotTokenStore.read(service: service) == "secret-2", "saving again replaces it")
        suite.expect(PokebotTokenStore.delete(service: service) && PokebotTokenStore.read(service: service) == nil
                     && PokebotTokenStore.delete(service: service), "deleting removes it, twice is fine")
    }
}
