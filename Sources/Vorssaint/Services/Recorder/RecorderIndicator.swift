// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import QuartzCore

/// The compact dark toolbar shown while recording: elapsed time, the live
/// microphone level, and stop, pause, restart and discard in reach.
///
/// It floats instead of living in the menu bar on purpose: a menu bar that is
/// full drops the items that do not fit, and the one control that ends a
/// recording can never be the one that disappears. It is one of this app's own
/// windows, so the capture filter excludes it and it never shows up inside the
/// video. The whole bar drags from anywhere but its buttons.
final class RecorderIndicator {

    private var panel: NSPanel?
    private var pill: PillView?
    private let regionGuide = CaptureRegionGuide()
    private let onPause: () -> Void
    private let onStop: () -> Void
    private let onRestart: () -> Void
    private let onDiscard: () -> Void

    /// The window the capture has to leave out. Everything else this app puts
    /// on screen, the panel, the settings, the command bar, belongs in the
    /// recording: showing the app itself is a thing people record.
    var excludedWindowNumbers: [Int] {
        [panel?.windowNumber, regionGuide.windowNumber].compactMap { number in
            guard let number, number > 0 else { return nil }
            return number
        }
    }

    init(onPause: @escaping () -> Void, onStop: @escaping () -> Void,
         onRestart: @escaping () -> Void = {}, onDiscard: @escaping () -> Void = {}) {
        self.onPause = onPause
        self.onStop = onStop
        self.onRestart = onRestart
        self.onDiscard = onDiscard
    }

    func showRegionGuide(for region: RecorderSupport.Region) {
        guard region.windowID == nil else { return }
        regionGuide.show(for: region)
    }

    /// Shows the pill centered under the menu bar of the screen being
    /// recorded, so it sits where the eye already expects status.
    func show(on screen: NSScreen?,
              tooltip: String,
              pauseTooltip: String,
              resumeTooltip: String,
              stopTooltip: String) {
        guard panel == nil else { return }
        let host = screen ?? NSScreen.main ?? NSScreen.screens.first
        guard let host else { return }

        let pill = PillView(frame: CGRect(origin: .zero, size: PillView.size))
        pill.toolTip = tooltip
        pill.pauseTooltip = pauseTooltip
        pill.resumeTooltip = resumeTooltip
        pill.stopTooltip = stopTooltip
        pill.onPause = { [weak self] in self?.onPause() }
        pill.onStop = { [weak self] in self?.onStop() }
        pill.onRestart = { [weak self] in self?.onRestart() }
        pill.onDiscard = { [weak self] in self?.onDiscard() }

        let panel = OverlayPanel(contentRect: CGRect(origin: .zero, size: PillView.size),
                                 styleMask: [.borderless, .nonactivatingPanel],
                                 backing: .buffered,
                                 defer: false)
        panel.contentView = pill
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovableByWindowBackground = true
        panel.level = .statusBar
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary,
                                    .stationary, .ignoresCycle]
        let frame = host.visibleFrame
        panel.setFrameOrigin(CGPoint(x: (frame.midX - PillView.size.width / 2).rounded(),
                                     y: (frame.maxY - PillView.size.height - 10).rounded()))
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.18
            panel.animator().alphaValue = 1
        }

        self.panel = panel
        self.pill = pill
    }

    func update(elapsed: String) {
        pill?.setTime(elapsed)
    }

    func update(paused: Bool) {
        pill?.setPaused(paused)
    }

    func update(level: Double) {
        pill?.setLevel(level)
    }

    func hide() {
        regionGuide.hide()
        guard let panel else { return }
        self.panel = nil
        pill = nil
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.16
            panel.animator().alphaValue = 0
        }, completionHandler: {
            panel.orderOut(nil)
        })
    }

    // MARK: - The pill

    private final class PillView: NSView {
        static let size = CGSize(width: 372, height: 48)

        var onPause: (() -> Void)?
        var onStop: (() -> Void)?
        var onRestart: (() -> Void)?
        var onDiscard: (() -> Void)?
        var pauseTooltip = ""
        var resumeTooltip = ""
        var stopTooltip = ""

        private let dot = CALayer()
        private let label = NSTextField(labelWithString: "0:00")
        private let levelTrack = CALayer()
        private let levelFill = CALayer()
        private let stopButton = IndicatorButton()
        private let pauseButton = IndicatorButton()
        private let restartButton = IndicatorButton()
        private let discardButton = IndicatorButton()

        override init(frame frameRect: NSRect) {
            super.init(frame: frameRect)
            wantsLayer = true

            dot.backgroundColor = NSColor.systemRed.cgColor
            dot.cornerRadius = 4
            dot.frame = CGRect(x: 14, y: 27, width: 8, height: 8)
            addPulse()
            layer?.addSublayer(dot)

            label.font = NSFont.monospacedDigitSystemFont(ofSize: 14, weight: .semibold)
            label.textColor = .white
            label.alignment = .left
            label.frame = CGRect(x: 28, y: 20, width: 78, height: 18)
            addSubview(label)

            levelTrack.backgroundColor = CGColor(gray: 1, alpha: 0.16)
            levelTrack.cornerRadius = 2
            levelTrack.frame = CGRect(x: 14, y: 9, width: 92, height: 4)
            layer?.addSublayer(levelTrack)
            levelFill.backgroundColor = NSColor.systemGreen.cgColor
            levelFill.cornerRadius = 2
            levelFill.frame = CGRect(x: 14, y: 9, width: 2, height: 4)
            layer?.addSublayer(levelFill)

            configure(stopButton,
                      symbol: "stop.fill",
                      frame: CGRect(x: 118, y: 7, width: 40, height: 34),
                      action: #selector(stopPressed))
            stopButton.wantsLayer = true
            stopButton.layer?.backgroundColor = NSColor.systemRed.cgColor
            stopButton.layer?.cornerRadius = 9
            stopButton.contentTintColor = .white
            configure(pauseButton,
                      symbol: "pause.fill",
                      frame: CGRect(x: 174, y: 7, width: 40, height: 34),
                      action: #selector(pausePressed))
            for button in [pauseButton, restartButton, discardButton] {
                button.wantsLayer = true
                button.layer?.backgroundColor = CGColor(gray: 1, alpha: 0.10)
                button.layer?.cornerRadius = 9
            }
            configure(restartButton,
                      symbol: "arrow.counterclockwise",
                      frame: CGRect(x: 222, y: 7, width: 40, height: 34),
                      action: #selector(restartPressed))
            restartButton.toolTip = "Restart recording"
            restartButton.setAccessibilityLabel("Restart recording")
            configure(discardButton,
                      symbol: "trash",
                      frame: CGRect(x: 270, y: 7, width: 40, height: 34),
                      action: #selector(discardPressed))
            discardButton.toolTip = "Discard recording"
            discardButton.setAccessibilityLabel("Discard recording")

            let grip = NSImageView()
            grip.image = NSImage(systemSymbolName: "circle.grid.3x3.fill",
                                 accessibilityDescription: "Drag to move")
            grip.contentTintColor = NSColor.white.withAlphaComponent(0.35)
            grip.frame = CGRect(x: 326, y: 14, width: 20, height: 20)
            grip.toolTip = "Drag to move"
            addSubview(grip)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { nil }

        func setTime(_ text: String) {
            guard label.stringValue != text else { return }
            label.stringValue = text
        }

        func setLevel(_ level: Double) {
            let width = 92 * CGFloat(min(1, max(0, level)))
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            levelFill.frame = CGRect(x: 14, y: 9, width: max(2, width), height: 4)
            CATransaction.commit()
        }

        func setPaused(_ paused: Bool) {
            let symbol = paused ? "play.fill" : "pause.fill"
            pauseButton.image = symbolImage(symbol)
            pauseButton.toolTip = paused ? resumeTooltip : pauseTooltip
            pauseButton.setAccessibilityLabel(paused ? resumeTooltip : pauseTooltip)
            if paused {
                dot.removeAnimation(forKey: "pulse")
                dot.opacity = 0.4
            } else {
                dot.opacity = 1
                addPulse()
            }
        }

        override func draw(_ dirtyRect: NSRect) {
            guard let context = NSGraphicsContext.current?.cgContext else { return }
            let body = bounds.insetBy(dx: 0.5, dy: 0.5)
            let path = CGPath(roundedRect: body,
                              cornerWidth: body.height / 2,
                              cornerHeight: body.height / 2,
                              transform: nil)
            context.addPath(path)
            context.setFillColor(CGColor(gray: 0.12, alpha: 0.94))
            context.fillPath()
            context.addPath(path)
            context.setStrokeColor(CGColor(gray: 1, alpha: 0.18))
            context.setLineWidth(1)
            context.strokePath()

            context.move(to: CGPoint(x: 165.5, y: 10))
            context.addLine(to: CGPoint(x: 165.5, y: bounds.height - 10))
            context.setStrokeColor(CGColor(gray: 1, alpha: 0.14))
            context.strokePath()
        }

        private func configure(_ button: NSButton,
                               symbol: String,
                               frame: CGRect,
                               action: Selector) {
            button.frame = frame
            button.isBordered = false
            button.imagePosition = .imageOnly
            button.image = symbolImage(symbol)
            button.contentTintColor = .white
            button.focusRingType = .none
            button.target = self
            button.action = action
            addSubview(button)
        }

        private func symbolImage(_ name: String) -> NSImage? {
            NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(
                NSImage.SymbolConfiguration(pointSize: 11, weight: .semibold))
        }

        private func addPulse() {
            guard dot.animation(forKey: "pulse") == nil else { return }
            // Core Animation keeps the live state visible without waking the app.
            let pulse = CABasicAnimation(keyPath: "opacity")
            pulse.fromValue = 1
            pulse.toValue = 0.28
            pulse.duration = 0.85
            pulse.autoreverses = true
            pulse.repeatCount = .infinity
            pulse.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            dot.add(pulse, forKey: "pulse")
        }

        @objc private func pausePressed() { onPause?() }
        @objc private func stopPressed() { onStop?() }
        @objc private func restartPressed() { onRestart?() }
        @objc private func discardPressed() { onDiscard?() }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            pauseButton.toolTip = pauseTooltip
            pauseButton.setAccessibilityLabel(pauseTooltip)
            stopButton.toolTip = stopTooltip
            stopButton.setAccessibilityLabel(stopTooltip)
        }
    }

    private final class IndicatorButton: NSButton {
        private var hovering = false { didSet { needsDisplay = true } }

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            trackingAreas.forEach { removeTrackingArea($0) }
            addTrackingArea(NSTrackingArea(rect: bounds,
                                           options: [.activeAlways, .mouseEnteredAndExited,
                                                     .inVisibleRect],
                                           owner: self))
        }

        override func draw(_ dirtyRect: NSRect) {
            if hovering || isHighlighted {
                NSColor.white.withAlphaComponent(isHighlighted ? 0.18 : 0.10).setFill()
                NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1),
                             xRadius: 8, yRadius: 8).fill()
            }
            super.draw(dirtyRect)
        }

        override func mouseEntered(with event: NSEvent) { hovering = true }
        override func mouseExited(with event: NSEvent) { hovering = false }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }
}
