// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// The Meeting page's contract with the call-coach engine: the stream format,
/// the order cards show in, the address setting, and the capture rule.
enum CallCoachTests {
    private static func card(_ id: String, _ kind: String, say: String = "line", replaces: String? = nil) -> CallCoachCard {
        CallCoachCard(id: id, at: "1:00", kind: kind, say: say, note: "", source: nil, replaces: replaces)
    }

    private static func events(_ text: String) -> [CallCoachEvent] {
        var parser = CallCoachEventParser()
        return text.components(separatedBy: "\n").compactMap { parser.feed($0) }
    }

    static func run(_ suite: TestSuite) {
        // The engine's own wire format: an id line on cards, a ping comment.
        let wire = """
        event: status
        data: {"state":"listening","message":"Following the call"}

        : ping

        id: c_1
        event: card
        data: {"id":"c_1","at":"0:42","kind":"answer","say":"We confirm it in writing.","note":"","source":null,"replaces":null}

        event: now
        data: {"at":"0:43","text":"Client asks about phase 2"}

        event: mystery
        data: {}

        """
        let parsed = events(wire)
        suite.expect(parsed.count == 3, "the parser reads status, card and now, and skips pings and unknown events")
        if case .card(let first)? = parsed.dropFirst().first {
            suite.expect(first.id == "c_1" && first.source == nil && first.kind == "answer", "a card decodes with its null fields")
        } else { suite.expect(false, "the second event is the card") }
        suite.expect(events("event: card\r\ndata: {\"id\":\"c_2\",\"at\":\"1:00\",\"kind\":\"warn\",\"say\":\"x\",\"note\":\"\",\"source\":null,\"replaces\":null}\r\n\r\n").count == 1,
                     "CRLF line ends still dispatch")
        suite.expect(events("event: card\ndata: {broken\n\n").isEmpty, "a broken card is dropped, not fatal")

        let briefWire = events("""
        event: brief
        data: {"title":"Northwind call","people":["Dana","Steven"],"goal":"Agree the scope","open":["Dates","Price"]}

        event: brief
        data: {"title":"x","people":"not a list"}

        event: brief
        data: {broken

        event: status
        data: {"state":"listening","message":""}

        """)
        suite.expect(briefWire.count == 2, "a brief event is read, and a broken or mistyped brief is skipped")
        var briefMeeting = CallCoachMeeting()
        if case .brief(let brief)? = briefWire.first {
            briefMeeting.apply(.brief(brief))
            suite.expect(briefMeeting.brief?.people == ["Dana", "Steven"] && briefMeeting.brief?.open?.count == 2,
                         "a brief event sets the meeting's brief before any card")
        } else { suite.expect(false, "the first event is the brief") }
        briefMeeting.apply(.card(card("c_1", "answer")))
        suite.expect(briefMeeting.brief?.title == "Northwind call", "cards keep the brief")
        briefMeeting.apply(.status(CallCoachStatus(state: "listening", message: "")))
        suite.expect(briefMeeting.brief != nil, "a status event keeps the brief")
        suite.expect(events("event: brief\ndata: {}\n\n").count == 1 && CallCoachBrief().isEmpty,
                     "an empty brief reads as empty, so the page keeps its waiting view")
        var noBrief = CallCoachMeeting()
        noBrief.apply(.status(CallCoachStatus(state: "listening", message: "")))
        noBrief.apply(.card(card("c_1", "answer")))
        suite.expect(noBrief.brief == nil && noBrief.current?.id == "c_1", "an engine that sends no brief still works")

        var meeting = CallCoachMeeting()
        meeting.apply(.card(card("c_1", "answer", say: "first")))
        meeting.apply(.card(card("c_2", "next-step", say: "send the SOW")))
        meeting.apply(.card(card("c_3", "ask", say: "which warehouse?")))
        meeting.apply(.card(card("c_4", "correction", say: "it is the second one", replaces: "c_1")))
        meeting.apply(.card(card("c_5", "warn", say: "do not promise Friday")))
        meeting.apply(.card(card("c_5", "warn", say: "duplicate")))
        suite.expect(meeting.cards.count == 5, "a card seen twice keeps its first copy")
        suite.expect(meeting.current?.id == "c_5", "the newest line to say is on top")
        suite.expect(meeting.corrections.map(\.id) == ["c_4"], "corrections are flagged above the earlier cards")
        suite.expect(meeting.earlier.map(\.id) == ["c_1"], "earlier cards leave out the top line, corrections, asks and next steps")
        suite.expect(meeting.asksAndNextSteps.map(\.id) == ["c_3", "c_2"], "asks and next steps sit at the bottom, newest first")
        suite.expect(meeting.replacedIDs == ["c_1"], "a corrected card is known as replaced")
        suite.expect(meeting.sayLines == ["first", "which warehouse?", "it is the second one", "do not promise Friday"],
                     "the prompter scrolls every said line in order, without next steps")

        var snapshot = CallCoachSnapshot(now: nil, status: CallCoachStatus(state: "listening", message: ""),
                                         cards: [card("c_1", "answer"), card("c_2", "next-step")], brief: nil)
        meeting.apply(snapshot)
        suite.expect(meeting.cards.count == 5, "a snapshot that the island already holds changes nothing")
        snapshot.cards = [card("c_1", "warn", say: "new call")]
        var fresh = CallCoachMeeting()
        fresh.apply(.card(card("c_1", "answer", say: "old call")))
        fresh.apply(.card(card("c_2", "answer", say: "old call")))
        snapshot.cards = [card("c_9", "warn", say: "new call")]
        fresh.apply(snapshot)
        suite.expect(fresh.cards.map(\.id) == ["c_9"], "a snapshot from a new engine run replaces the old call")
        let decoded = try? JSONDecoder().decode(CallCoachSnapshot.self, from: Data("""
        {"now":null,"status":{"state":"waiting","message":"Waiting for the transcript"},"cards":[]}
        """.utf8))
        suite.expect(decoded?.brief == nil && decoded?.status.state == "waiting", "today's snapshot, with no brief, decodes")

        suite.expect(CallCoachSupport.streamURL(from: nil)?.absoluteString == "http://127.0.0.1:4747/cards/stream",
                     "the default address is the engine's own port on this Mac")
        suite.expect(CallCoachSupport.snapshotURL(from: " 100.64.0.5:4747/ ")?.absoluteString == "http://100.64.0.5:4747/cards",
                     "a bare host gets http and loses its trailing slash")
        suite.expect(CallCoachSupport.baseURL(from: "http://127.0.0.1:4747/cards/stream")?.absoluteString == "http://127.0.0.1:4747",
                     "a pasted stream address still works")
        suite.expect(CallCoachSupport.baseURL(from: "ftp://host") == nil && CallCoachSupport.baseURL(from: "http://") == nil,
                     "only http and https addresses are accepted")
        suite.expect(CallCoachSupport.reconnectDelay(attempt: 0) == 0.5 && CallCoachSupport.reconnectDelay(attempt: 20) == 10,
                     "reconnects start fast and settle at ten seconds")

        let listening = CallCoachStatus(state: "listening", message: "")
        suite.expect(CallCoachSupport.isLive(connection: .connected, status: listening), "a connected stream is a live meeting")
        suite.expect(!CallCoachSupport.isLive(connection: .connected, status: CallCoachStatus(state: "ended", message: "")),
                     "an ended call is no longer live")
        suite.expect(!CallCoachSupport.isLive(connection: .reconnecting, status: listening), "a dropped stream is not live")
        suite.expect(CallCoachSupport.isLive(connection: .connected, status: .waiting), "waiting for the transcript is live")
        suite.expect(CallCoachSupport.isLive(connection: .connected, status: CallCoachStatus(state: "error", message: "x")),
                     "an engine in error during a call is still live")
        suite.expect(!CallCoachSupport.isLive(connection: .connected, status: CallCoachStatus(state: "idle", message: "")),
                     "an idle engine between calls is not live")
        suite.expect(!CallCoachSupport.isLive(connection: .connected, status: CallCoachStatus(state: "napping", message: "")),
                     "a state this build does not know is not live")

        // Status hint: optional, so old engines still decode.
        let withHint = events("event: status\ndata: {\"state\":\"error\",\"message\":\"Claude limit reached, resets 15:20\",\"hint\":\"Run: coach doctor\"}\n\n")
        if case .status(let status)? = withHint.first {
            suite.expect(status.isError && status.hint == "Run: coach doctor"
                         && status.problem == "Claude limit reached, resets 15:20. Run: coach doctor",
                         "an error status carries its hint into the problem line")
        } else { suite.expect(false, "an error status with a hint decodes") }
        let oldStatus = try? JSONDecoder().decode(CallCoachStatus.self, from: Data(#"{"state":"idle","message":""}"#.utf8))
        suite.expect(oldStatus?.hint == nil && oldStatus?.session == nil && oldStatus?.isIdle == true,
                     "a status without hint or session still decodes")

        // The client header the engine lists for coach doctor.
        suite.expect(CallCoachSupport.clientHeader(commit: "abc123", meetingShown: true)
                     == "isletbar; commit=abc123; meeting=shown", "the header names the commit and a shown page")
        suite.expect(CallCoachSupport.clientHeader(commit: nil, meetingShown: false)
                     == "isletbar; commit=unknown; meeting=hidden", "a build with no stamp says unknown, and a hidden page says hidden")
        suite.expect(CallCoachSupport.sourceCommit(info: [CallCoachSupport.sourceCommitInfoKey: "f00d-dirty"]) == "f00d-dirty"
                     && CallCoachSupport.sourceCommit(info: [:]) == nil && CallCoachSupport.sourceCommit(info: nil) == nil,
                     "the source commit is read from the bundle's Info.plist")

        // Page off, call live: say so once per engine run.
        var notice = CallCoachHiddenLiveNotice()
        suite.expect(!notice.see(CallCoachStatus(state: "idle", message: "")), "no notice between calls")
        suite.expect(notice.see(listening), "a live call with the page off shows the notice")
        suite.expect(!notice.see(listening), "the notice shows once")
        suite.expect(!notice.see(CallCoachStatus(state: "idle", message: "")) && !notice.see(listening),
                     "a second call in the same engine run stays quiet")
        suite.expect(!notice.see(nil) && notice.see(listening), "after the engine goes away, a new run may say it again")

        // Sessions: the always-on engine restarts card ids for each call.
        func sessionSnapshot(_ session: String?, _ ids: [String]) -> CallCoachSnapshot {
            CallCoachSnapshot(now: nil, status: listening, cards: ids.map { card($0, "answer") }, brief: nil, session: session)
        }
        var calls = CallCoachMeeting()
        calls.apply(sessionSnapshot("s1", ["c_1", "c_2"]))
        calls.apply(.card(card("c_3", "answer")))
        calls.apply(sessionSnapshot("s1", ["c_1", "c_2", "c_3", "c_4"]))
        suite.expect(calls.cards.map(\.id) == ["c_1", "c_2", "c_3", "c_4"] && calls.session == "s1",
                     "a snapshot from the same session continues the call")
        calls.apply(sessionSnapshot("s2", ["c_1"]))
        suite.expect(calls.cards.map(\.id) == ["c_1"] && calls.session == "s2", "a snapshot from a new session replaces the call")
        calls.brief = CallCoachBrief(title: "old", people: nil, goal: nil, open: nil)
        calls.now = CallCoachNow(at: "9:00", text: "old")
        calls.apply(sessionSnapshot("s3", []))
        suite.expect(calls.cards.isEmpty && calls.brief == nil && calls.now == nil && calls.session == "s3",
                     "a new session with no cards yet clears the old call")
        let sessionDecoded = try? JSONDecoder().decode(CallCoachSnapshot.self, from: Data("""
        {"now":null,"status":{"state":"idle","message":"","session":null},"cards":[],"session":"s9"}
        """.utf8))
        suite.expect(sessionDecoded?.session == "s9", "the snapshot's session decodes")

        let domain = "com.stevmolina.isletbar.tests.call-coach"
        let defaults = UserDefaults(suiteName: domain)!
        defaults.removePersistentDomain(forName: domain)
        defer { defaults.removePersistentDomain(forName: domain) }
        suite.expect(NotchSupport.showsInCaptures(in: defaults, meetingLive: false), "no meeting keeps the general choice")
        suite.expect(!NotchSupport.showsInCaptures(in: defaults, meetingLive: true), "a live meeting hides the island by default")
        defaults.set(false, forKey: DefaultsKey.notchMeetingHidesFromCaptures)
        suite.expect(NotchSupport.showsInCaptures(in: defaults, meetingLive: true), "the Meeting switch can let the island show")
        defaults.set(false, forKey: DefaultsKey.notchShowInCaptures)
        suite.expect(!NotchSupport.showsInCaptures(in: defaults, meetingLive: true), "the general opt-out still hides it")
        suite.expect(!NotchSupport.modules(in: defaults).contains(.meeting), "the Meeting page is off until turned on")
        var seenKeys: [String] = []
        let observer = CallCoachDefaultsObserver(defaults: defaults,
                                                 keys: [DefaultsKey.notchMeetingEnabled, DefaultsKey.notchMeetingStreamURL]) {
            seenKeys.append($0)
        }
        defaults.set(true, forKey: DefaultsKey.notchMeetingEnabled)
        suite.expect(NotchSupport.modules(in: defaults).contains(.meeting), "turning it on adds the page")
        defaults.set("http://127.0.0.1:4848", forKey: DefaultsKey.notchMeetingStreamURL)
        defaults.set(true, forKey: DefaultsKey.notchMeetingHidesFromCaptures)
        suite.expect(seenKeys.contains(DefaultsKey.notchMeetingEnabled) && seenKeys.contains(DefaultsKey.notchMeetingStreamURL)
                     && !seenKeys.contains(DefaultsKey.notchMeetingHidesFromCaptures),
                     "the Meeting keys are watched with KVO, which also sees writes from another process")
        withExtendedLifetime(observer) {}
    }
}
