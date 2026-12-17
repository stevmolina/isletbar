// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import AVFoundation
import SwiftUI

/// What the studio records. Area and Window share the live selection overlay
/// (drag for an area, click for a window); Entire Screen starts at once.
enum RecordingStudioMode: String, CaseIterable {
    case area, window, entireScreen

    var title: String {
        switch self {
        case .area: return "Area"
        case .window: return "Window"
        case .entireScreen: return "Entire screen"
        }
    }

    var symbol: String {
        switch self {
        case .area: return "rectangle.dashed"
        case .window: return "rectangle"
        case .entireScreen: return "rectangle.expand.vertical"
        }
    }
}

/// Owns the Recording Studio panel and the choices made in it: the capture
/// mode, the real camera and microphone devices, the system-audio switch and
/// the live microphone level shown before recording starts. Choices persist
/// in the same defaults the recorder already reads, so Settings, the notch
/// and the studio never disagree.
final class RecordingStudioService: ObservableObject {
    static let shared = RecordingStudioService()

    @Published var mode: RecordingStudioMode {
        didSet { UserDefaults.standard.set(mode.rawValue, forKey: DefaultsKey.recorderStudioMode) }
    }
    @Published private(set) var cameras: [AVCaptureDevice] = []
    @Published private(set) var microphones: [AVCaptureDevice] = []
    /// The chosen camera's uniqueID, or nil for Off.
    @Published var selectedCameraID: String? {
        didSet { applyCameraSelection() }
    }
    /// The chosen microphone's uniqueID, or nil for Off.
    @Published var selectedMicrophoneID: String? {
        didSet { applyMicrophoneSelection() }
    }
    @Published var systemAudio: Bool {
        didSet { UserDefaults.standard.set(systemAudio, forKey: DefaultsKey.recorderSystemAudio) }
    }
    /// 0...1, smoothed. Live while the studio is open and a microphone is on.
    @Published private(set) var micLevel: Double = 0
    /// Set when Start was pressed without a permission the chosen inputs
    /// need, so the panel can explain instead of failing silently.
    @Published private(set) var permissionHint: String?

    private var panel: NSPanel?
    private var deviceObservers: [NSObjectProtocol] = []
    private let meter = MicrophoneLevelMeter()
    private var applyingSelection = false

    private init() {
        let defaults = UserDefaults.standard
        mode = RecordingStudioMode(rawValue: defaults.string(forKey: DefaultsKey.recorderStudioMode) ?? "") ?? .entireScreen
        systemAudio = defaults.bool(forKey: DefaultsKey.recorderSystemAudio)
        let cameraID = defaults.string(forKey: DefaultsKey.recorderCameraDeviceID) ?? ""
        selectedCameraID = cameraID.isEmpty ? nil : cameraID
        let microphoneID = defaults.string(forKey: DefaultsKey.recorderMicrophoneDeviceID) ?? ""
        selectedMicrophoneID = microphoneID.isEmpty ? nil : microphoneID
        meter.onLevel = { [weak self] level in
            guard let self, self.micLevel != level else { return }
            self.micLevel = level
        }
    }

    var isVisible: Bool { panel?.isVisible == true }

    // MARK: - Panel

    func toggle() {
        if isVisible { close() } else { show() }
    }

    func show() {
        guard AppFeature.screenRecorder.isAvailable,
              SessionActivity.shared.isActive,
              !ScreenRecorderService.shared.hasActiveCapture else { return }
        refreshDevices()
        installDeviceObservers()
        let panel = ensurePanel()
        position(panel)
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        panel.makeKey()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.15
            panel.animator().alphaValue = 1
        }
        syncMetering()
        if selectedCameraID != nil { showCameraBubble() }
    }

    /// `startingRecording` keeps the camera bubble up: it is part of the
    /// recording. Any other close takes the studio's surfaces down.
    func close(startingRecording: Bool = false) {
        meter.stop()
        micLevel = 0
        permissionHint = nil
        removeDeviceObservers()
        if !startingRecording {
            CameraPreviewService.shared.setRecorderPreview(false)
        }
        panel?.orderOut(nil)
    }

    private final class KeyableStudioPanel: OverlayPanel {
        override var canBecomeKey: Bool { true }
    }

    private func ensurePanel() -> NSPanel {
        if let panel { return panel }
        let panel = KeyableStudioPanel(
            contentRect: NSRect(x: 0, y: 0, width: 440, height: 470),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false)
        panel.title = "Recording Studio"
        panel.isReleasedWhenClosed = false
        panel.isMovableByWindowBackground = true
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        let host = NSHostingController(rootView: RecordingStudioView(service: self))
        host.sizingOptions = .preferredContentSize
        panel.contentViewController = host
        self.panel = panel
        return panel
    }

    private func position(_ panel: NSPanel) {
        panel.contentViewController?.view.layoutSubtreeIfNeeded()
        let size = panel.contentViewController?.view.fittingSize
            ?? NSSize(width: 440, height: 470)
        let screen = NSScreen.pointerVisibleFrame
        let x = screen.midX - size.width / 2
        let y = screen.midY - size.height / 2
        panel.setFrame(NSRect(x: max(screen.minX + 16, min(x, screen.maxX - size.width - 16)),
                              y: max(screen.minY + 16, min(y, screen.maxY - size.height - 16)),
                              width: size.width, height: size.height),
                       display: true, animate: false)
    }

    /// The window the capture must leave out while the studio is up.
    var excludedWindowNumbers: [Int] {
        [panel?.windowNumber].compactMap { number in
            guard let number, number > 0 else { return nil }
            return number
        }
    }

    // MARK: - Devices

    func refreshDevices() {
        cameras = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInWideAngleCamera, .external, .continuityCamera],
            mediaType: .video, position: .unspecified).devices
        microphones = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.microphone, .external],
            mediaType: .audio, position: .unspecified).devices
        // A device that left keeps its saved choice only until the list is
        // read again; fall back to Off rather than recording the wrong input.
        applyingSelection = true
        if let id = selectedCameraID, !cameras.contains(where: { $0.uniqueID == id }) {
            selectedCameraID = nil
        }
        if let id = selectedMicrophoneID, !microphones.contains(where: { $0.uniqueID == id }) {
            selectedMicrophoneID = nil
        }
        applyingSelection = false
        if let id = selectedCameraID {
            CameraPreviewService.shared.setRecorderCamera(deviceID: id)
        }
    }

    private func installDeviceObservers() {
        guard deviceObservers.isEmpty else { return }
        let center = NotificationCenter.default
        for name in [NSNotification.Name.AVCaptureDeviceWasConnected,
                     NSNotification.Name.AVCaptureDeviceWasDisconnected] {
            deviceObservers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.refreshDevices()
            })
        }
    }

    private func removeDeviceObservers() {
        deviceObservers.forEach { NotificationCenter.default.removeObserver($0) }
        deviceObservers = []
    }

    private func applyCameraSelection() {
        UserDefaults.standard.set(selectedCameraID ?? "", forKey: DefaultsKey.recorderCameraDeviceID)
        guard !applyingSelection else { return }
        if let id = selectedCameraID {
            CameraPreviewService.shared.setRecorderCamera(deviceID: id)
            if isVisible { showCameraBubble() }
        } else {
            CameraPreviewService.shared.setRecorderPreview(false)
        }
        permissionHint = nil
    }

    private func applyMicrophoneSelection() {
        let defaults = UserDefaults.standard
        defaults.set(selectedMicrophoneID ?? "", forKey: DefaultsKey.recorderMicrophoneDeviceID)
        defaults.set(selectedMicrophoneID != nil, forKey: DefaultsKey.recorderMicrophone)
        guard !applyingSelection else { return }
        permissionHint = nil
        syncMetering()
    }

    private func showCameraBubble() {
        guard AppFeature.cameraPreview.isAvailable else { return }
        if !CameraPreviewService.shared.isRecorderPreview {
            CameraPreviewService.shared.setRecorderPreview(true)
        }
    }

    // MARK: - Microphone level

    private func syncMetering() {
        guard isVisible, let id = selectedMicrophoneID,
              Permissions.shared.microphone == .granted,
              let device = microphones.first(where: { $0.uniqueID == id })
        else {
            meter.stop()
            if micLevel != 0 { micLevel = 0 }
            return
        }
        meter.start(device: device)
    }

    func refreshPermissionState() {
        syncMetering()
    }

    // MARK: - Start

    /// Starts what the panel describes. Permissions are asked only for the
    /// inputs actually chosen: the screen always, the microphone and camera
    /// only when one is selected.
    func startRecording() {
        let recorder = ScreenRecorderService.shared
        guard !recorder.hasActiveCapture else { return }
        let permissions = Permissions.shared
        permissions.refresh()

        guard permissions.screenRecording else {
            permissionHint = "Vorssaint needs Screen Recording access to record."
            permissions.requestScreenRecording()
            return
        }
        guard permissions.accessibility else {
            permissionHint = "Vorssaint needs Accessibility access to pick what to record."
            permissions.requestAccessibility()
            return
        }
        if let cameraID = selectedCameraID {
            switch permissions.camera {
            case .granted:
                CameraPreviewService.shared.setRecorderCamera(deviceID: cameraID)
            case .undetermined, .unknown:
                permissionHint = "Allow camera access, then press Start recording again."
                permissions.requestCamera()
                return
            case .denied:
                permissionHint = "Camera access is off. Turn it on in System Settings, or choose Off."
                return
            }
        }
        if selectedMicrophoneID != nil, permissions.microphone == .denied {
            permissionHint = "Microphone access is off. Turn it on in System Settings, or choose Off."
            return
        }
        if mode == .window, selectedCameraID != nil {
            // A single-window stream cannot include a separate camera panel.
            permissionHint = "Camera works with Area or Entire screen, not a single window. The camera was turned off for this recording."
            selectedCameraID = nil
        }
        guard RecorderSupport.canStart(freeBytes: RecorderTakeStore.shared.freeBytes()) else {
            permissionHint = "Not enough free disk space to record."
            return
        }

        // The recorder reads its choices from the same defaults.
        let defaults = UserDefaults.standard
        defaults.set(systemAudio, forKey: DefaultsKey.recorderSystemAudio)
        defaults.set(selectedMicrophoneID != nil, forKey: DefaultsKey.recorderMicrophone)
        let audioOptions = RecorderSelectionAudioOptions()
        meter.stop()

        switch mode {
        case .entireScreen:
            guard let region = Self.entireScreenRegion() else {
                permissionHint = "No screen was found to record."
                return
            }
            close(startingRecording: true)
            recorder.record(region, audioOptions: audioOptions)
        case .area, .window:
            close(startingRecording: true)
            ScreenCaptureService.shared.capture(initial: .recording)
        }
    }

    /// The whole display under the pointer, as a recorder region.
    static func entireScreenRegion() -> RecorderSupport.Region? {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) }
            ?? NSScreen.main ?? NSScreen.screens.first
        guard let screen,
              let displayID = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
        else { return nil }
        let scale = screen.backingScaleFactor > 0 ? screen.backingScaleFactor : 1
        let pixels = CGSize(width: screen.frame.width * scale, height: screen.frame.height * scale)
        let size = RecorderSupport.evenSize(pixels)
        return RecorderSupport.Region(
            displayID: displayID,
            windowID: nil,
            pixelRect: CGRect(origin: .zero, size: size),
            anchorRect: screen.frame,
            scale: scale)
    }
}

/// Meters one microphone for the studio's level bar. Its session lives only
/// while the studio is open; the recorder's own capture takes over the moment
/// recording starts, so the two never fight over the device.
private final class MicrophoneLevelMeter: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate {
    var onLevel: ((Double) -> Void)?

    private let queue = DispatchQueue(label: "com.vorssaint.recorder.studio-meter", qos: .userInitiated)
    private var session: AVCaptureSession?
    private var deviceID: String?
    private var smoothed = 0.0
    private var lastPublish = TimeInterval(0)

    func start(device: AVCaptureDevice) {
        queue.async { [weak self] in
            guard let self else { return }
            if self.session != nil, self.deviceID == device.uniqueID { return }
            self.stopLocked()
            guard let input = try? AVCaptureDeviceInput(device: device) else { return }
            let output = AVCaptureAudioDataOutput()
            output.audioSettings = [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVLinearPCMBitDepthKey: 32,
                AVLinearPCMIsFloatKey: true,
                AVLinearPCMIsBigEndianKey: false,
                AVLinearPCMIsNonInterleaved: false,
            ]
            let session = AVCaptureSession()
            session.beginConfiguration()
            guard session.canAddInput(input), session.canAddOutput(output) else {
                session.commitConfiguration()
                return
            }
            session.addInput(input)
            session.addOutput(output)
            session.commitConfiguration()
            output.setSampleBufferDelegate(self, queue: self.queue)
            self.session = session
            self.deviceID = device.uniqueID
            session.startRunning()
        }
    }

    func stop() {
        queue.async { [weak self] in self?.stopLocked() }
    }

    private func stopLocked() {
        if let session, session.isRunning { session.stopRunning() }
        session = nil
        deviceID = nil
        smoothed = 0
    }

    func captureOutput(_ output: AVCaptureOutput,
                       didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        let level = RecorderAudioLevel.level(of: sampleBuffer)
        // A fast attack and a slow release keep the bar readable.
        smoothed = max(level, smoothed * 0.82)
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastPublish > 0.05 else { return }
        lastPublish = now
        let value = smoothed
        DispatchQueue.main.async { [weak self] in self?.onLevel?(value) }
    }
}

