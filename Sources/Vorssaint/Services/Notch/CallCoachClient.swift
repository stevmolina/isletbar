// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Foundation

/// Follows the call-coach engine while the Meeting page is on: a snapshot of
/// every card so far, then the live stream, and again after any drop. While
/// the page is off it only checks the snapshot every 30 s, so it can say why
/// the page is missing when a call goes live. Nothing leaves the Mac; the
/// island only reads the address in settings.
@MainActor
final class CallCoachClient: ObservableObject {
    static let shared = CallCoachClient()

    @Published private(set) var meeting = CallCoachMeeting()
    @Published private(set) var connection: CallCoachConnection = .off
    /// Connected, and the engine has not said the call ended.
    @Published private(set) var isLive = false
    /// Connected, and the engine still shows the call that just ended.
    @Published private(set) var isLastCall = false

    private var task: Task<Void, Never>?
    private var runningAddress: String?
    /// The snapshot check that runs while the Meeting page is off.
    private var hiddenTask: Task<Void, Never>?
    private var hiddenAddress: String?
    private var hiddenNotice = CallCoachHiddenLiveNotice()
    private var defaultsObserver: NSObjectProtocol?
    /// KVO on the Meeting keys, which also sees `defaults write` from a terminal.
    private var keyObserver: CallCoachDefaultsObserver?
    private let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.waitsForConnectivity = false
        // The engine pings every 15 s; two missed pings mean the stream is gone.
        configuration.timeoutIntervalForRequest = 40
        return URLSession(configuration: configuration)
    }()

    private init() {}

    var enabled: Bool { UserDefaults.standard.bool(forKey: DefaultsKey.notchMeetingEnabled) }

    /// Starts following settings. Called once at launch.
    func start() {
        guard defaultsObserver == nil else { return }
        defaultsObserver = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { CallCoachClient.shared.sync() }
        }
        // didChangeNotification never fires for another process's writes, so
        // a `defaults write` left the page list stale. KVO does fire for them.
        keyObserver = CallCoachDefaultsObserver(
            keys: [DefaultsKey.notchMeetingEnabled, DefaultsKey.notchMeetingStreamURL]) { _ in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    NotchService.shared.preferencesChangedOutside()
                    CallCoachClient.shared.sync()
                }
            }
        }
        sync()
    }

    /// The value of the X-Coach-Client header right now: this build's commit
    /// and whether the Meeting page is in the island's page list.
    private var clientHeader: String {
        CallCoachSupport.clientHeader(commit: AppInfo.sourceCommit,
                                      meetingShown: NotchService.shared.modules.contains(.meeting))
    }

    /// Connects, reconnects to a new address, or stops, to match settings.
    func sync() {
        let address = UserDefaults.standard.string(forKey: DefaultsKey.notchMeetingStreamURL)
            ?? CallCoachSupport.defaultStreamAddress
        guard enabled else {
            task?.cancel(); task = nil; runningAddress = nil
            if connection != .off { connection = .off }
            if meeting != CallCoachMeeting() { meeting = CallCoachMeeting() }
            updateLive()
            if hiddenTask == nil || hiddenAddress != address {
                hiddenTask?.cancel()
                hiddenAddress = address
                hiddenNotice = CallCoachHiddenLiveNotice()
                hiddenTask = Task { [weak self] in await self?.watchWhileHidden(address: address) }
            }
            return
        }
        hiddenTask?.cancel(); hiddenTask = nil; hiddenAddress = nil
        if task != nil, runningAddress == address { return }
        task?.cancel()
        runningAddress = address
        meeting = CallCoachMeeting()
        task = Task { [weak self] in await self?.run(address: address) }
    }

    private func run(address: String) async {
        var attempt = 0
        var hadConnected = false
        while !Task.isCancelled {
            if !hadConnected && attempt == 0 { setConnection(.connecting) }
            if let snapshotURL = CallCoachSupport.snapshotURL(from: address),
               let streamURL = CallCoachSupport.streamURL(from: address) {
                do {
                    try await follow(snapshotURL: snapshotURL, streamURL: streamURL) {
                        hadConnected = true
                        attempt = 0
                    }
                } catch {}
            }
            if Task.isCancelled { return }
            setConnection(hadConnected ? .reconnecting : .engineOff)
            let delay = CallCoachSupport.reconnectDelay(attempt: attempt)
            attempt += 1
            try? await Task.sleep(for: .seconds(delay))
        }
    }

    /// While the page is off: one snapshot every 30 s, nothing else. When the
    /// engine says a call is live, the island says why its page is missing,
    /// once per engine run.
    private func watchWhileHidden(address: String) async {
        while !Task.isCancelled {
            var status: CallCoachStatus?
            if let url = CallCoachSupport.snapshotURL(from: address) {
                var request = URLRequest(url: url)
                request.timeoutInterval = 4
                request.setValue(clientHeader, forHTTPHeaderField: CallCoachSupport.clientHeaderName)
                if case let (data, response)? = try? await session.data(for: request),
                   (response as? HTTPURLResponse)?.statusCode == 200 {
                    status = (try? JSONDecoder().decode(CallCoachSnapshot.self, from: data))?.status
                }
            }
            if Task.isCancelled { return }
            if hiddenNotice.see(status) { showHiddenNotice() }
            try? await Task.sleep(for: .seconds(CallCoachSupport.hiddenPollInterval))
        }
    }

    private func showHiddenNotice() {
        NotchService.shared.showCallCoachHiddenNotice(
            title: "Call coach is live",
            detail: "The Meeting page is off. Turn it on in Notch settings.")
    }

    /// One connection: the snapshot first, so a page that joins late shows
    /// every card, then each event as it comes until the stream ends.
    private func follow(snapshotURL: URL, streamURL: URL, connected: () -> Void) async throws {
        var snapshotRequest = URLRequest(url: snapshotURL)
        snapshotRequest.timeoutInterval = 4
        snapshotRequest.setValue(clientHeader, forHTTPHeaderField: CallCoachSupport.clientHeaderName)
        let (data, response) = try await session.data(for: snapshotRequest)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        let snapshot = try JSONDecoder().decode(CallCoachSnapshot.self, from: data)
        meeting.apply(snapshot)

        var request = URLRequest(url: streamURL)
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        request.setValue(clientHeader, forHTTPHeaderField: CallCoachSupport.clientHeaderName)
        if let last = meeting.cards.last?.id { request.setValue(last, forHTTPHeaderField: "Last-Event-ID") }
        let (bytes, streamResponse) = try await session.bytes(for: request)
        guard (streamResponse as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        connected()
        setConnection(.connected)
        // A page list that missed a settings change catches up here.
        NotchService.shared.preferencesChangedOutside()
        // A stream is one engine run as far as the notice is concerned.
        hiddenNotice = CallCoachHiddenLiveNotice()
        noteIfPageHidden()

        // Read lines by hand: the system's line sequence drops the blank
        // lines that end each event.
        var parser = CallCoachEventParser()
        var line: [UInt8] = []
        for try await byte in bytes {
            if byte != UInt8(ascii: "\n") { line.append(byte); continue }
            let text = String(decoding: line, as: UTF8.self)
            line.removeAll(keepingCapacity: true)
            if let event = parser.feed(text) {
                meeting.apply(event)
                updateLive()
                noteIfPageHidden()
            }
        }
    }

    private func setConnection(_ value: CallCoachConnection) {
        if connection != value { connection = value }
        updateLive()
    }

    /// On, connected and live, but the page was hidden from the island's
    /// page list: say why it is missing, once per stream.
    private func noteIfPageHidden() {
        // Read from settings, not the island's list, which may not have caught up yet.
        guard connection == .connected, !NotchSupport.modules().contains(.meeting) else { return }
        if hiddenNotice.see(meeting.status) { showHiddenNotice() }
    }

    private func updateLive() {
        let live = enabled && CallCoachSupport.isLive(connection: connection, status: meeting.status)
        let lastCall = enabled && CallCoachSupport.showsLastCall(connection: connection, status: meeting.status)
        guard live != isLive || lastCall != isLastCall else { return }
        isLive = live
        isLastCall = lastCall
        NotchSupport.meetingLive = live
        NotchSupport.meetingLastCall = lastCall
        NotchService.shared.meetingLiveChanged()
    }
}
