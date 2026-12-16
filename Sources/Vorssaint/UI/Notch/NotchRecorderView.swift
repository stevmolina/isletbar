// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

struct NotchRecorderView: View {
    @ObservedObject private var recorder = ScreenRecorderService.shared
    @ObservedObject private var camera = CameraPreviewService.shared
    @AppStorage(DefaultsKey.recorderSystemAudio) private var systemAudio = true
    @AppStorage(DefaultsKey.recorderMicrophone) private var microphone = false

    var body: some View {
        VStack(spacing: 12) {
            if recorder.isRecording {
                HStack {
                    Image(systemName: recorder.isPaused ? "pause.circle.fill" : "record.circle.fill")
                        .foregroundStyle(recorder.isPaused ? Color.orange : .red)
                    Text(RecorderSupport.elapsedLabel(seconds: recorder.elapsedSeconds))
                        .font(.title2.monospacedDigit())
                }
                HStack {
                    NotchPillButton(title: recorder.isPaused ? "Resume" : "Pause", action: recorder.togglePause)
                    NotchPillButton(title: "Stop", prominent: true) { recorder.stop() }
                    if NotchService.shared.modules.contains(.prompter) {
                        NotchPillButton(title: "Prompter") { NotchService.shared.select(.prompter) }
                    }
                }
            } else if recorder.isFinishing {
                Text("Finishing recording…")
            } else if recorder.hasActiveCapture {
                NotchPillButton(title: "Cancel recording", action: recorder.toggle)
            } else {
                HStack(spacing: 16) {
                    Toggle("Mic", isOn: $microphone)
                    Toggle("System audio", isOn: $systemAudio)
                    if AppFeature.cameraPreview.isAvailable {
                        Toggle("Camera", isOn: Binding(get: { camera.isRecorderPreview },
                                                       set: { camera.setRecorderPreview($0) }))
                    }
                }
                .toggleStyle(.switch)
                .controlSize(.small)
                Text(camera.isRecorderPreview ? "Camera works with a screen or area, not a single window."
                     : "Choose a screen, window or area. The notch stays private.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                NotchPillButton(title: "Choose what to record", prominent: true) {
                    NotchService.shared.perform {
                        guard !recorder.hasActiveCapture else { return }
                        recorder.toggle()
                    }
                }
            }
        }
        .font(.system(size: 13, weight: .medium))
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
