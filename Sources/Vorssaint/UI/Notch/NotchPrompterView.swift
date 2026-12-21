// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Combine
import SwiftUI

/// The script and reading position live only for this app session.
final class NotchPrompter: ObservableObject {
    @Published private(set) var script = ""
    @Published private(set) var playing = false
    @Published private(set) var position: CGFloat = 0
    @Published private(set) var speed = 24
    @Published private(set) var pasteFailed = false
    /// On, the script is the call coach's lines instead of a pasted one.
    @Published private(set) var followsMeeting = UserDefaults.standard.bool(forKey: DefaultsKey.notchPrompterFollowsMeeting)
    private var lastTick: TimeInterval = 0
    private var meetingWatch: AnyCancellable?

    init() {
        if followsMeeting { watchMeeting() }
    }

    func setFollowsMeeting(_ on: Bool) {
        guard on != followsMeeting else { return }
        UserDefaults.standard.set(on, forKey: DefaultsKey.notchPrompterFollowsMeeting)
        followsMeeting = on
        clear()
        if on { watchMeeting() } else { meetingWatch = nil }
    }

    /// Each new line from the coach joins the end of the script and the
    /// reading carries on into it; a reader who paused stays paused.
    private func watchMeeting() {
        meetingWatch = MainActor.assumeIsolated { CallCoachClient.shared.$meeting }
            .map(\.sayLines)
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] lines in self?.load(meetingLines: lines) }
    }

    private func load(meetingLines lines: [String]) {
        let text = lines.joined(separator: "\n\n")
        guard text != script else { return }
        let first = script.isEmpty
        let reading = playing || first || pausedAtEnd
        script = text
        pasteFailed = false
        if text.isEmpty { pause(); position = 0; return }
        if first { position = 0 }
        if reading { play() }
    }

    /// Set when the reading ran out of text rather than being paused by hand.
    private(set) var pausedAtEnd = false

    /// The script grew after the reading ran out: a new coach line arrived,
    /// so the reading carries on into it. Called once the new text is laid out.
    private func textGrew() {
        if followsMeeting && pausedAtEnd { play() }
    }

    func paste() {
        guard !followsMeeting else { return }
        let text = NSPasteboard.general.string(forType: .string)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        pasteFailed = text.isEmpty
        guard !text.isEmpty else { return }
        script = text
        restart()
    }

    func clear() {
        pause()
        position = 0
        script = ""
        pasteFailed = false
    }

    func restart() {
        position = 0
        play()
    }

    func play() {
        lastTick = ProcessInfo.processInfo.systemUptime
        playing = true
        pausedAtEnd = false
    }

    func pause() { playing = false; pausedAtEnd = false }

    func adjustSpeed(_ delta: Int) { speed = min(72, max(8, speed + delta)) }

    /// How far the script scrolls: its laid-out height less the reading line.
    /// The view keeps it current, so a coach line that lengthens the script
    /// mid-reading extends the scroll at once.
    private(set) var limit: CGFloat = 0

    func setLimit(_ value: CGFloat) {
        let grew = value > limit
        limit = value
        if grew { textGrew() }
    }

    func advance() {
        guard playing, limit > 0 else { return }
        let now = ProcessInfo.processInfo.systemUptime
        position = min(limit, position + CGFloat(now - lastTick) * CGFloat(speed))
        lastTick = now
        if position >= limit { pause(); pausedAtEnd = true }
    }
}

struct NotchPrompterView: View {
    @ObservedObject var player: NotchPrompter
    @ObservedObject private var recorder = ScreenRecorderService.shared
    @State private var textHeight: CGFloat = 0

    var body: some View {
        VStack(spacing: 6) {
            if recorder.isRecording {
                HStack(spacing: 6) {
                    Image(systemName: "record.circle.fill").foregroundStyle(.red)
                    Text(RecorderSupport.elapsedLabel(seconds: recorder.elapsedSeconds)).monospacedDigit()
                    NotchIconButton(symbol: recorder.isPaused ? "play.fill" : "pause.fill",
                                    title: recorder.isPaused ? "Resume recording" : "Pause recording",
                                    action: recorder.togglePause)
                    NotchIconButton(symbol: "stop.fill", title: "Stop recording") { recorder.stop() }
                }
            }
            if player.script.isEmpty {
                Spacer(minLength: 0)
                Image(systemName: player.followsMeeting ? "person.wave.2" : "text.aligncenter").font(.title2)
                Text(player.followsMeeting ? "Waiting for the call coach's lines" : "Copy your script, then press ⌘V")
                    .font(.system(size: 14, weight: .medium))
                Spacer(minLength: 0)
            } else {
                GeometryReader { proxy in
                    let lead = max(0, (proxy.size.height - 30) / 2)
                    let limit = max(0, textHeight - 30)
                    Text(verbatim: player.script)
                        .font(.system(size: 22, weight: .semibold))
                        .lineSpacing(5)
                        .multilineTextAlignment(.center)
                        .frame(width: proxy.size.width)
                        .fixedSize(horizontal: false, vertical: true)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                            textHeight = height
                            player.setLimit(max(0, height - 30))
                        }
                        .offset(y: lead - min(limit, player.position))
                        // Waits for the script's layout: advancing reads the
                        // player's current limit, which is zero until then.
                        .task(id: player.playing) {
                            while player.playing && !Task.isCancelled {
                                player.advance()
                                try? await Task.sleep(for: .milliseconds(16))
                            }
                        }
                }
                .clipped()
                .mask(LinearGradient(colors: [.clear, .black, .black, .black, .black, .black, .clear],
                                     startPoint: .top, endPoint: .bottom))
            }
            if player.pasteFailed {
                Text("Copy some text first").font(.caption).foregroundStyle(.orange)
            }
            HStack(spacing: 4) {
                NotchIconButton(symbol: "person.wave.2",
                                title: player.followsMeeting ? "Stop following the meeting" : "Follow the meeting's lines",
                                selected: player.followsMeeting) { player.setFollowsMeeting(!player.followsMeeting) }
                if !player.followsMeeting {
                    NotchPillButton(title: "Paste & Play", prominent: true, action: player.paste)
                }
                if !player.script.isEmpty {
                    NotchIconButton(symbol: "backward.end.fill", title: "Restart", action: player.restart)
                    NotchIconButton(symbol: player.playing ? "pause.fill" : "play.fill",
                                    title: player.playing ? "Pause" : "Play", selected: true) {
                        if player.playing { player.pause() }
                        else if player.position >= textHeight - 30 { player.restart() }
                        else { player.play() }
                    }
                    NotchIconButton(symbol: "minus", title: "Slower") { player.adjustSpeed(-4) }
                    Text("\(player.speed)").monospacedDigit().help("Points per second")
                    NotchIconButton(symbol: "plus", title: "Faster") { player.adjustSpeed(4) }
                    if !player.followsMeeting {
                        NotchIconButton(symbol: "trash", title: "Clear script", action: player.clear)
                    }
                }
            }
        }
        .foregroundStyle(.white)
        .onDisappear { player.pause() }
    }
}
