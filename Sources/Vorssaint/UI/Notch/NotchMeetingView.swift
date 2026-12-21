// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// The Meeting page, live: it follows the call-coach client and draws the
/// moment with `NotchMeetingPage`.
struct NotchMeetingView: View {
    let size: CGSize
    @ObservedObject private var client = CallCoachClient.shared
    @AppStorage(DefaultsKey.notchMeetingHidesFromCaptures) private var hidesFromCaptures = true
    @AppStorage(DefaultsKey.notchMeetingStreamURL) private var address = CallCoachSupport.defaultStreamAddress

    var body: some View {
        NotchMeetingPage(size: size, meeting: client.meeting, connection: client.connection, isLive: client.isLive,
                         hidesFromCaptures: hidesFromCaptures,
                         address: CallCoachSupport.baseURL(from: address)?.absoluteString ?? "")
    }
}

/// The Meeting row in Notch settings: on or off, the engine's address, and
/// whether the island hides from captures while a meeting is live.
struct NotchMeetingSettingsControls: View {
    @AppStorage(DefaultsKey.notchMeetingEnabled) private var enabled = false
    @AppStorage(DefaultsKey.notchMeetingStreamURL) private var address = CallCoachSupport.defaultStreamAddress
    @AppStorage(DefaultsKey.notchMeetingHidesFromCaptures) private var hides = true
    @State private var draft = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle("Meeting", isOn: $enabled)
            Text("Live call help from the call-coach engine: the line to say next, the call's important points and next steps. While a meeting is live, hovering the notch opens this page.")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if enabled {
                HStack {
                    Text("Engine address")
                    TextField(CallCoachSupport.defaultStreamAddress, text: $draft)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit(save)
                    Button("Save", action: save)
                        .disabled(CallCoachSupport.baseURL(from: draft) == nil || draft == address)
                }
                if CallCoachSupport.baseURL(from: draft) == nil {
                    Text("Use an http or https address, like http://127.0.0.1:4747.")
                        .font(.caption).foregroundStyle(.orange)
                }
                Toggle("Hide the island from captures during meetings", isOn: $hides)
                Text("Screenshots, recordings and screen shares leave the island out while a meeting is live, whatever the general capture choice.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onAppear { draft = address }
        .onChange(of: enabled) { NotchService.shared.syncWithPreferences() }
        .onChange(of: hides) { NotchService.shared.meetingLiveChanged() }
    }

    private func save() {
        guard let url = CallCoachSupport.baseURL(from: draft) else { return }
        address = url.absoluteString
        draft = address
    }
}
