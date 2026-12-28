// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Foundation
import SwiftUI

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
        let lastCall = CallCoachStatus(state: "ended", message: "Last call, ended 17:42")
        suite.expect(CallCoachSupport.showsLastCall(connection: .connected, status: lastCall),
                     "a call that just ended still shows on the Meeting page")
        suite.expect(!CallCoachSupport.showsLastCall(connection: .connected, status: listening), "a live call is not the last call")
        suite.expect(!CallCoachSupport.showsLastCall(connection: .connected, status: CallCoachStatus(state: "idle", message: "")),
                     "once the engine is idle the last call is gone")
        suite.expect(!CallCoachSupport.showsLastCall(connection: .engineOff, status: lastCall), "nothing to show with the engine off")
        var ended = CallCoachMeeting()
        ended.apply(.card(card("c_1", "answer", say: "Te ahorra tiempo / Lo ves todo en un lugar")))
        ended.apply(.status(lastCall))
        suite.expect(ended.current?.id == "c_1" && ended.cards.count == 1, "the ended status keeps the last call's cards")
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

        // Points: the call's important points, as a list the engine replaces.
        let pointsSnapshot = try? JSONDecoder().decode(CallCoachSnapshot.self, from: Data("""
        {"now":null,"status":{"state":"listening","message":""},"cards":[],"session":"p1",
         "points":[{"kind":"decided","text":"Export weekly"},{"kind":"owe","text":"Send sample file"}]}
        """.utf8))
        suite.expect(pointsSnapshot?.points?.map(\.kind) == ["decided", "owe"], "the snapshot's points decode")
        let mistypedPoints = try? JSONDecoder().decode(CallCoachSnapshot.self, from: Data("""
        {"now":null,"status":{"state":"listening","message":""},"cards":[{"id":"c_1","at":"0:10","kind":"answer","say":"x","note":"","source":null,"replaces":null}],"points":"oops"}
        """.utf8))
        suite.expect(mistypedPoints?.cards.count == 1 && mistypedPoints?.points == nil,
                     "points the island cannot read never cost it the snapshot's cards")
        var withPoints = CallCoachMeeting()
        if let pointsSnapshot { withPoints.apply(pointsSnapshot) }
        suite.expect(withPoints.points.map(\.text) == ["Export weekly", "Send sample file"], "a snapshot sets the meeting's points")
        let pointWire = events("""
        event: points
        data: [{"kind":"risk","text":"Warehouse API slow"},{"kind":"mystery","text":"Something new"},{"kind":"open","text":""}]

        event: points
        data: {broken

        """)
        suite.expect(pointWire.count == 1, "a points event is read as one list, and a broken one is skipped")
        if case .points(let list)? = pointWire.first {
            withPoints.apply(.points(list))
            suite.expect(withPoints.points.map(\.kind) == ["risk", "mystery"],
                         "a points event replaces the whole list, and a point with no text is dropped")
            suite.expect(withPoints.points.last?.isKnownKind == false && withPoints.points.last?.tag == "MYSTERY",
                         "an unknown kind is kept and shows its own name on a neutral tag")
        } else { suite.expect(false, "the points event decodes") }
        withPoints.apply(.points((1...9).map { CallCoachPoint(kind: "number", text: "\($0)") }))
        suite.expect(withPoints.points.count == CallCoachPoint.shownLimit, "the page keeps at most six points")
        withPoints.apply(.card(card("c_1", "answer")))
        withPoints.apply(.status(listening))
        suite.expect(withPoints.points.count == CallCoachPoint.shownLimit, "cards and status keep the points")
        withPoints.apply(sessionSnapshot("p2", []))
        suite.expect(withPoints.points.isEmpty, "a new session clears the points")
        suite.expect([CallCoachPoint.decided, CallCoachPoint.asked, CallCoachPoint.open, CallCoachPoint.risk,
                      CallCoachPoint.owe, CallCoachPoint.number, "", "Decided"].map(CallCoachPoint.tag(for:))
                     == ["DECIDED", "ASKED", "OPEN", "RISK", "WE OWE", "NUMBER", "NOTE", "DECIDED"],
                     "each kind has its tag, owe reads WE OWE, and a point with no kind still shows")
        let missingKind = try? JSONDecoder().decode(CallCoachPoint.self, from: Data(#"{"text":"No kind"}"#.utf8))
        suite.expect(missingKind?.kind == "" && missingKind?.tag == "NOTE", "a point without a kind decodes")

        // The Meeting page opens a little wider and taller than a preset; a
        // width and height set by hand stay.
        let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
        for layout in [NotchSize.compact, .spacious] {
            let base = NotchGeometry(screen: screen, safeAreaTop: 32, cameraWidth: 185, layout: layout, menuBarHeight: 37)
            let meetingPage = base.page(.meeting, controls: [], sectionsButton: false)
            let calendarPage = base.page(.calendar, controls: [], sectionsButton: false)
            let meetingSize = meetingPage.expandedSize(module: .meeting)
            let calendarSize = calendarPage.expandedSize(module: .calendar)
            suite.expect(meetingSize.width == calendarSize.width + NotchLayout.meetingExtraWidth
                         && meetingSize.height == calendarSize.height + NotchLayout.meetingExtraHeight,
                         "the \(layout.rawValue) Meeting page is wider and taller than the preset's other pages")
            suite.expect(meetingSize.width <= screen.width - 24 && meetingSize.height <= screen.height - 48,
                         "the \(layout.rawValue) Meeting page fits a 14-inch MacBook display")
        }
        let custom = NotchGeometry(screen: screen, safeAreaTop: 32, cameraWidth: 185, layout: .custom, menuBarHeight: 37,
                                   customWidth: 500, customHeight: 300)
        suite.expect(custom.page(.meeting, controls: [], sectionsButton: false).expandedSize(module: .meeting)
                     == custom.page(.calendar, controls: [], sectionsButton: false).expandedSize(module: .calendar),
                     "a custom size keeps the Meeting page at the size set by hand")

        MainActor.assumeIsolated { renderPages(suite) }

        let domain = "com.stevmolina.isletbar.tests.call-coach"
        let defaults = UserDefaults(suiteName: domain)!
        defaults.removePersistentDomain(forName: domain)
        defer { defaults.removePersistentDomain(forName: domain) }
        suite.expect(NotchSupport.showsInCaptures(in: defaults, meetingLive: false), "no meeting keeps the general choice")
        suite.expect(!NotchSupport.showsInCaptures(in: defaults, meetingLive: true), "a live meeting hides the island by default")
        defaults.set(false, forKey: DefaultsKey.notchMeetingHidesFromCaptures)
        suite.expect(!NotchSupport.showsInCaptures(in: defaults, meetingLive: true), "no setting lets a live meeting into captures")
        do {
            let guardian = CaptureGuard.shared
            let before = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 40, height: 40), styleMask: .borderless, backing: .buffered, defer: true)
            before.sharingType = .readOnly
            let kept = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 40, height: 40), styleMask: .borderless, backing: .buffered, defer: true)
            kept.sharingType = .none
            guardian.apply(live: true)
            suite.expect(before.sharingType == .none, "a live call hides every app window from captures")
            let late = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 40, height: 40), styleMask: .borderless, backing: .buffered, defer: true)
            late.sharingType = .readOnly
            NotificationCenter.default.post(name: NSWindow.didUpdateNotification, object: late)
            suite.expect(late.sharingType == .none, "a window that appears during the call is hidden too")
            guardian.apply(live: false)
            suite.expect(before.sharingType == .readOnly && late.sharingType == .readOnly,
                         "the call ending gives windows their sharing back")
            suite.expect(kept.sharingType == .none, "a window that was already hidden stays hidden")
        }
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

    // MARK: Rendered pages

    /// An invented call, for the rendered pages only.
    private static func northwind(points: Bool, brief: Bool, error: Bool) -> CallCoachMeeting {
        var meeting = CallCoachMeeting()
        meeting.status = error
            ? CallCoachStatus(state: "error", message: "Claude limit reached, resets 15:20", hint: "Run: coach doctor")
            : CallCoachStatus(state: "listening", message: "")
        meeting.now = CallCoachNow(at: "14:32", text: "Ana pregunta si el export del almacén puede ser diario")
        meeting.apply(.card(CallCoachCard(id: "c_1", at: "09:10", kind: "answer",
                                          say: "El export semanal ya cubre los tres almacenes.", note: "", source: nil, replaces: nil)))
        meeting.apply(.card(CallCoachCard(id: "c_2", at: "12:05", kind: "next-step",
                                          say: "Mandar un archivo de muestra el jueves", note: "", source: nil, replaces: nil)))
        meeting.apply(.card(CallCoachCard(id: "c_3", at: "14:31", kind: "warn",
                                          say: "No prometas diario hasta ver cuánto tarda la API del almacén; ofrece semanal primero y diario en una segunda fase.",
                                          note: "The warehouse API took 40 minutes on the last full run.", source: nil, replaces: nil)))
        if points {
            meeting.apply(.points([
                CallCoachPoint(kind: "decided", text: "Export semanal, los lunes 6:00"),
                CallCoachPoint(kind: "asked", text: "¿Se puede incluir stock en tránsito?"),
                CallCoachPoint(kind: "open", text: "Formato: CSV o Excel"),
                CallCoachPoint(kind: "risk", text: "API del almacén lenta en cargas completas"),
                CallCoachPoint(kind: "owe", text: "Archivo de muestra el jueves"),
                CallCoachPoint(kind: "number", text: "3 almacenes, ~12.000 SKUs"),
            ]))
        }
        if brief {
            meeting.brief = CallCoachBrief(title: "Northwind Bakery: warehouse export",
                                           people: ["Ana Ruiz (ops lead)", "Tom Becker (IT)"],
                                           goal: "Agree export scope and the first delivery date",
                                           open: ["File format", "Who owns the SFTP", "Price for daily runs"])
        }
        return meeting
    }

    /// An invented one-minute test: Steven asks the coach for pitch lines, then
    /// the recording ends and the engine keeps the call up as the last one.
    private static func lastCallMeeting() -> CallCoachMeeting {
        var meeting = CallCoachMeeting()
        meeting.now = CallCoachNow(at: "0:20", text: "Steven asks for lines to sell the weekly report")
        meeting.apply(.card(CallCoachCard(id: "c_1", at: "0:20", kind: "answer",
                                          say: "Con el reporte semanal ves el inventario en una página / Ya no lo armás a mano / ¿Lo vemos con tus datos?",
                                          note: "Pitch lines for the weekly report.", source: nil, replaces: nil)))
        meeting.status = CallCoachStatus(state: "ended", message: "Last call, ended 17:42")
        return meeting
    }

    /// Draws the Meeting page and the chip row onto black, at 2x. With
    /// ISLETBAR_PROOF_DIR set, the pictures are saved there as PNG files.
    @MainActor private static func renderPages(_ suite: TestSuite) {
        let size = CGSize(width: 640 - NotchLayout.horizontalInset * 2, height: NotchLayout.spaciousContentHeight + NotchLayout.meetingExtraHeight)
        let cases: [(String, CallCoachMeeting)] = [
            ("meeting-live-points-brief", northwind(points: true, brief: true, error: false)),
            ("meeting-live-points-no-pack", northwind(points: true, brief: false, error: false)),
            ("meeting-error", northwind(points: true, brief: true, error: true)),
            ("meeting-last-call", lastCallMeeting()),
        ]
        let directory = ProcessInfo.processInfo.environment["ISLETBAR_PROOF_DIR"].map { URL(fileURLWithPath: $0) }
        if let directory { try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true) }
        func render<V: View>(_ name: String, _ view: V, size: CGSize) {
            let renderer = ImageRenderer(content: view
                .frame(width: size.width, height: size.height, alignment: .topLeading)
                .padding(.horizontal, NotchLayout.horizontalInset).padding(.vertical, 16)
                .background(Color.black)
                .environment(\.colorScheme, .dark))
            renderer.scale = 2
            guard let image = renderer.cgImage else { suite.expect(false, "the \(name) picture renders"); return }
            suite.expect(image.width > 0 && image.height > 0, "the \(name) picture renders")
            guard let directory else { return }
            let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
            try? data?.write(to: directory.appendingPathComponent(name + ".png"))
        }
        for (name, meeting) in cases {
            render(name, NotchMeetingPage(size: size, meeting: meeting, connection: .connected, isLive: !meeting.status.isEnded,
                                          hidesFromCaptures: true, address: CallCoachSupport.defaultStreamAddress), size: size)
        }
        // The compact preset's Meeting page, the smallest it gets.
        let compact = CGSize(width: 480 + NotchLayout.meetingExtraWidth - NotchLayout.horizontalInset * 2,
                             height: NotchLayout.compactContentHeight + NotchLayout.meetingExtraHeight)
        render("meeting-compact-points-brief", NotchMeetingPage(size: compact, meeting: northwind(points: true, brief: true, error: false),
                                                                connection: .connected, isLive: true, hidesFromCaptures: true,
                                                                address: CallCoachSupport.defaultStreamAddress), size: compact)
        let chips = LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: NotchActivityPickerLayout.spacing), count: 3),
                              spacing: NotchActivityPickerLayout.spacing) {
            NotchActivityChipLabel(symbol: "person.wave.2", title: "Meeting", chosen: false, live: true)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.12)))
            NotchActivityChipLabel(symbol: "sparkles", title: "AI Agents", chosen: true)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.white))
            NotchActivityChipLabel(symbol: "checklist", title: "Tasks", chosen: false)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.12)))
        }
        render("meeting-chip-row", chips, size: CGSize(width: 3 * (70 + 48) + 2 * NotchActivityPickerLayout.spacing,
                                                       height: NotchActivityPickerLayout.rowHeight))
    }
}

/// The view tests render Meeting without opening settings or connecting to a live call.
final class NotchService {
    static let shared = NotchService()
    func openSettings(showing module: NotchModule?) {}
}

final class CallCoachClient {
    static let shared = CallCoachClient()
    @Published private(set) var meeting = CallCoachMeeting()
}
