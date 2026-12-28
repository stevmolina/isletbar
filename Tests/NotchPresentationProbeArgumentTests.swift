// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Any mode of the Developer presentation probe runs it on its own, rather
/// than launching the whole app, while ordinary launches still reach the app.
/// `Mode` is the table `runAndExit` dispatches on and `isRequested` the
/// production check, both generated from source.
enum NotchPresentationProbeArgumentTests {
    static func run(_ suite: TestSuite) {
        let binary = "/Applications/Isletbar (Developer).app/Contents/MacOS/VorssaintDeveloper"
        for mode in Probe.Mode.allCases {
            suite.expect(Probe.isRequested(by: [binary, mode.rawValue]),
                         "\(mode.rawValue) on its own runs the presentation probe")
        }
        suite.expect(Probe.isRequested(by: [binary, "--media-layout", "--glass"]),
                     "--media-layout with --glass runs the presentation probe")
        suite.expect(Probe.isRequested(by: [binary, "--preview-media-notch", "small"]),
                     "the interactive preview bypasses ordinary app startup")
        suite.expect(Probe.previewCamera("small") == CGSize(width: 180, height: 32)
                     && Probe.previewCamera("large") == CGSize(width: 210, height: 38),
                     "the two preview layouts reserve different camera areas")
        suite.expect(Probe.previewCamera(nil) == nil && Probe.previewCamera("unknown") == nil,
                     "missing or unknown profiles cannot silently select a layout")
        for launch in [[binary], [binary, "-featureAvailable.notch", "NO"], [binary, "--preview-notch-tour"]] {
            suite.expect(!Probe.isRequested(by: launch), "\(launch.dropFirst()) launches the app")
        }
    }
}
