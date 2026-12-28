// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AVFoundation
import SwiftUI

/// The Recording Studio: a small floating panel that names what will be
/// recorded, which camera and microphone feed it, and starts the recording.
/// It mirrors the picker's shape macOS users already know from screen
/// recorders, with one clear Start.
struct RecordingStudioView: View {
    @ObservedObject var service: RecordingStudioService
    @ObservedObject private var recorder = ScreenRecorderService.shared
    @ObservedObject private var camera = CameraPreviewService.shared
    @ObservedObject private var permissions = Permissions.shared
    @ObservedObject private var l10n = L10n.shared
    @AppStorage(DefaultsKey.recorderFrameRate) private var frameRate = 60
    @AppStorage(DefaultsKey.recorderCountdown) private var countdown = 3
    @AppStorage(DefaultsKey.recorderOpenEditor) private var openEditor = true

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            recordingArea
            cameraRow
            microphoneRow
            systemAudioRow
            if let hint = service.permissionHint {
                Label(hint, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            startButton
        }
        .padding(20)
        .frame(width: 440)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
            .strokeBorder(Color.primary.opacity(0.08)))
        .onAppear {
            permissions.refresh()
            service.refreshDevices()
            service.refreshPermissionState()
        }
        .onChange(of: permissions.microphone) { service.refreshPermissionState() }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Button {
                service.close()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 16))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("Close")
            Text("Recording Studio")
                .font(.system(size: 14, weight: .semibold))
                .frame(maxWidth: .infinity, minHeight: 24, alignment: .leading)
                .overlay(OverlayPanelDragHandle())
                .help("Drag to move Recording Studio")
            Menu {
                Picker("Frame rate", selection: $frameRate) {
                    ForEach(RecorderSupport.frameRates, id: \.self) { rate in
                        Text("\(rate) fps").tag(rate)
                    }
                }
                Picker("Countdown", selection: $countdown) {
                    Text("Off").tag(0)
                    ForEach([3, 5, 10], id: \.self) { seconds in
                        Text("\(seconds) s").tag(seconds)
                    }
                }
                Toggle("Open editor after recording", isOn: $openEditor)
            } label: {
                Label("Advanced options", systemImage: "chevron.down")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        }
    }

    private var recordingArea: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Recording area")
                .font(.system(size: 13, weight: .semibold))
            HStack(spacing: 8) {
                ForEach(RecordingStudioMode.allCases, id: \.self) { mode in
                    modeCard(mode)
                }
            }
            Text(modeCaption)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var modeCaption: String {
        switch service.mode {
        case .area: return "Drag over the part of the screen to record."
        case .window: return "Click a window to record. Camera is unavailable in this mode."
        case .entireScreen: return "Records the screen under the pointer."
        }
    }

    private func modeCard(_ mode: RecordingStudioMode) -> some View {
        let selected = service.mode == mode
        return Button {
            service.mode = mode
        } label: {
            VStack(spacing: 7) {
                Image(systemName: mode.symbol)
                    .font(.system(size: 19, weight: .regular))
                Text(mode.title)
                    .font(.system(size: 11, weight: .medium))
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(selected ? Color.accentColor.opacity(0.10) : Color.primary.opacity(0.04),
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(selected ? Color.accentColor : Color.primary.opacity(0.10),
                              lineWidth: selected ? 1.5 : 1))
            .foregroundStyle(selected ? Color.accentColor : Color.primary)
        }
        .buttonStyle(.plain)
    }

    private var cameraRow: some View {
        HStack(spacing: 10) {
            Text("Camera")
                .font(.system(size: 13, weight: .medium))
                .frame(width: 86, alignment: .leading)
            Menu {
                Button("Off") { service.selectedCameraID = nil }
                Divider()
                ForEach(service.cameras, id: \.uniqueID) { device in
                    Button(device.localizedName) { service.selectedCameraID = device.uniqueID }
                }
            } label: {
                pickerLabel(title: cameraTitle, symbol: "video.fill")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            if service.selectedCameraID != nil {
                Text(camera.isRecorderPreview && camera.state == .running ? "Drag to move" : "Starting…")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var cameraTitle: String {
        guard let id = service.selectedCameraID else { return "Off" }
        return service.cameras.first { $0.uniqueID == id }?.localizedName ?? "Off"
    }

    private var microphoneRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Text("Microphone")
                    .font(.system(size: 13, weight: .medium))
                    .frame(width: 86, alignment: .leading)
                Menu {
                    Button("Off") { service.selectedMicrophoneID = nil }
                    Divider()
                    ForEach(service.microphones, id: \.uniqueID) { device in
                        Button(device.localizedName) { service.selectedMicrophoneID = device.uniqueID }
                    }
                } label: {
                    pickerLabel(title: microphoneTitle, symbol: "mic.fill")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
            }
            if service.selectedMicrophoneID != nil {
                MicLevelBar(level: service.micLevel)
                    .padding(.leading, 96)
            }
        }
    }

    private var microphoneTitle: String {
        guard let id = service.selectedMicrophoneID else { return "Off" }
        return service.microphones.first { $0.uniqueID == id }?.localizedName ?? "Off"
    }

    private var systemAudioRow: some View {
        Toggle(isOn: $service.systemAudio) {
            Label("System audio", systemImage: "speaker.wave.2.fill")
                .font(.system(size: 13, weight: .medium))
        }
        .toggleStyle(.switch)
        .controlSize(.small)
        .help("Record the sound the Mac plays")
    }

    private var startButton: some View {
        Button {
            service.startRecording()
        } label: {
            Text(recorder.isFinishing ? "Finishing…" : "Start recording")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 11)
                .background(Color(red: 0.16, green: 0.47, blue: 1.0),
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(recorder.hasActiveCapture)
        .shadow(color: Color(red: 0.16, green: 0.47, blue: 1.0).opacity(0.35), radius: 8, y: 3)
    }

    private func pickerLabel(title: String, symbol: String) -> some View {
        HStack(spacing: 6) {
            Text(title)
                .font(.system(size: 12.5))
                .lineLimit(1)
            Spacer(minLength: 4)
            Image(systemName: "chevron.up.chevron.down")
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity)
        .background(Color.primary.opacity(0.05),
                    in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
            .strokeBorder(Color.primary.opacity(0.12)))
        .contentShape(Rectangle())
    }
}

/// The green level bar from the references: quiet at rest, alive when the
/// microphone hears something.
struct MicLevelBar: View {
    let level: Double

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.12))
                Capsule()
                    .fill(LinearGradient(colors: [.green, .yellow, .red],
                                         startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(2, proxy.size.width * CGFloat(min(1, max(0, level)))))
            }
        }
        .frame(height: 5)
        .animation(.linear(duration: 0.06), value: level)
        .accessibilityLabel("Microphone level")
    }
}
