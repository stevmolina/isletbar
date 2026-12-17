// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

struct NotchRecorderView: View {
    @ObservedObject private var recorder = ScreenRecorderService.shared
    @ObservedObject private var studio = RecordingStudioService.shared

    var body: some View {
        VStack(spacing: 12) {
            if recorder.isRecording {
                HStack(spacing: 8) {
                    Image(systemName: recorder.isPaused ? "pause.circle.fill" : "record.circle.fill")
                        .foregroundStyle(recorder.isPaused ? Color.orange : .red)
                    Text(RecorderSupport.elapsedLabel(seconds: recorder.elapsedSeconds))
                        .font(.title2.monospacedDigit())
                }
                MicLevelBar(level: recorder.microphoneLevel)
                    .frame(width: 180)
                HStack(spacing: 8) {
                    NotchPillButton(title: recorder.isPaused ? "Resume" : "Pause", action: recorder.togglePause)
                    NotchPillButton(title: "Restart", action: recorder.requestRestart)
                    NotchPillButton(title: "Stop", prominent: true) { recorder.stop() }
                    NotchPillButton(title: "Discard", action: recorder.requestDiscard)
                }
                HStack(spacing: 8) {
                    if NotchService.shared.modules.contains(.prompter) {
                        NotchPillButton(title: "Prompter") { NotchService.shared.select(.prompter) }
                    }
                }
            } else if recorder.isFinishing {
                Text("Finishing recording…")
            } else if recorder.hasActiveCapture {
                NotchPillButton(title: "Cancel recording", action: recorder.toggle)
            } else {
                Image(systemName: "record.circle")
                    .font(.system(size: 26, weight: .light))
                    .foregroundStyle(.red)
                Text("Pick an area, a window or the whole screen, choose your camera and microphone, then start.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                NotchPillButton(title: "Open Recording Studio", prominent: true) {
                    NotchService.shared.perform {
                        guard !recorder.hasActiveCapture else { return }
                        studio.show()
                    }
                }
            }
        }
        .font(.system(size: 13, weight: .medium))
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, 16)
    }
}
