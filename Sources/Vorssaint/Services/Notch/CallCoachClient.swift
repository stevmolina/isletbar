// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Foundation

/// Follows the call-coach engine while the Meeting page is on: a snapshot of
/// every card so far, then the live stream, and again after any drop. Nothing
/// leaves the Mac; the island only reads the address in settings.
@MainActor
final class CallCoachClient: ObservableObject {
    static let shared = CallCoachClient()

    @Published private(set) var meeting = CallCoachMeeting()
    @Published private(set) var connection: CallCoachConnection = .off
    /// Connected, and the engine has not said the call ended.
    @Published private(set) var isLive = false

    private var task: Task<Void, Never>?
    private var runningAddress: String?
    private var defaultsObserver: NSObjectProtocol?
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
        sync()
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
            return
        }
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

    /// One connection: the snapshot first, so a page that joins late shows
    /// every card, then each event as it comes until the stream ends.
    private func follow(snapshotURL: URL, streamURL: URL, connected: () -> Void) async throws {
        var snapshotRequest = URLRequest(url: snapshotURL)
        snapshotRequest.timeoutInterval = 4
        let (data, response) = try await session.data(for: snapshotRequest)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        let snapshot = try JSONDecoder().decode(CallCoachSnapshot.self, from: data)
        meeting.apply(snapshot)

        var request = URLRequest(url: streamURL)
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        if let last = meeting.cards.last?.id { request.setValue(last, forHTTPHeaderField: "Last-Event-ID") }
        let (bytes, streamResponse) = try await session.bytes(for: request)
        guard (streamResponse as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        connected()
        setConnection(.connected)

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
            }
        }
    }

    private func setConnection(_ value: CallCoachConnection) {
        if connection != value { connection = value }
        updateLive()
    }

    private func updateLive() {
        let live = enabled && CallCoachSupport.isLive(connection: connection, status: meeting.status)
        guard live != isLive else { return }
        isLive = live
        NotchSupport.meetingLive = live
        NotchService.shared.meetingLiveChanged()
    }
}
