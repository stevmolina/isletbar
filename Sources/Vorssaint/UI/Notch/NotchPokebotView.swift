// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI

/// Pokebots' Dynamic Island layout inside Isletbar's notch: pure black
/// surface with zero nested cards around the message, identity row with real
/// transparent plush avatar, pill reply field with neutral gray focus ring,
/// and a hairline footer.
struct NotchPokebotView: View {
    let size: CGSize
    @ObservedObject private var client = PokebotClient.shared
    @ObservedObject private var service = NotchService.shared
    @Environment(\.notchSettingsPreview) private var preview

    @State private var draft = ""
    @State private var replyFocused = false
    @State private var replyField = PokebotReplyField.Handle()

    private static let textSecondary = Color(red: 220 / 255, green: 220 / 255, blue: 220 / 255)
    private static let textMuted = Color(red: 151 / 255, green: 151 / 255, blue: 151 / 255)
    private static let buttonFill = Color(red: 240 / 255, green: 240 / 255, blue: 240 / 255)
    private static let buttonInk = Color(red: 20 / 255, green: 20 / 255, blue: 20 / 255)
    private static let approvalAccent = Color(red: 255 / 255, green: 148 / 255, blue: 18 / 255)
    private static let questionTint = Color(red: 107 / 255, green: 199 / 255, blue: 217 / 255)
    private static let questionAccent = Color(red: 139 / 255, green: 222 / 255, blue: 232 / 255)

    private var agentName: String { client.state?.agent.name ?? "Pokebot" }
    private var serverName: String { client.state?.agent.serverName ?? "Personal VPS" }
    private var mode: PokebotMode { client.effectiveMode }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if client.connection == .off || client.connection == .unconfigured || client.connection == .unauthorized
                || (client.state == nil && client.connection != .connected) {
                disconnectedBody
            } else {
                connectedBody
            }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onAppear {
            guard !preview else { return }
            client.markRead()
            client.refreshNow()
            if service.panelIsKey {
                DispatchQueue.main.async { replyField.focus(makeKey: false) }
            }
        }
        .onChange(of: service.panelIsKey) { _, isKey in
            guard isKey, !preview, showsReplyInput else { return }
            DispatchQueue.main.async { replyField.focus(makeKey: false) }
        }
        .onChange(of: service.expanded) { _, expanded in
            guard expanded, !preview else { return }
            client.markRead()
            if service.panelIsKey, showsReplyInput {
                DispatchQueue.main.async { replyField.focus(makeKey: false) }
            }
        }
    }

    private var showsReplyInput: Bool {
        switch mode {
        case .idle, .message:
            return true
        case .question:
            return client.state?.pending.prompts.first?.requiresOpenBot == false
        case .working, .approval, .takeover:
            return false
        }
    }

    // MARK: - Connected Views

    @ViewBuilder
    private var connectedBody: some View {
        switch mode {
        case .working:
            workingBody
        case .approval:
            approvalBody
        case .question:
            questionBody
        case .takeover:
            takeoverBody
        case .message, .idle:
            messageBody
        }
    }

    private var messageBody: some View {
        VStack(alignment: .leading, spacing: 10) {
            identityRow(status: PokebotSupport.statusWord(for: mode),
                        timestamp: client.latestReply?.createdAt) {
                if let text = client.latestReply?.text,
                   !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    ScrollView(.vertical, showsIndicators: false) {
                        markdownText(text)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: .infinity, alignment: .topLeading)
                } else {
                    Text(client.state?.agent.title ?? "Ready for your next message.")
                        .font(.system(size: 13))
                        .foregroundStyle(Self.textSecondary)
                        .lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Spacer(minLength: 0)
                }
            }
            if let err = client.lastError {
                errorLine(err)
            }
            replyPill(placeholder: "Reply to \(agentName)…") {
                submitReply()
            }
            hairlineFooter(leading: {
                HStack(spacing: 10) {
                    Text(client.hasUnread ? "1 unread" : serverName)
                        .font(.system(size: 12))
                        .foregroundStyle(Self.textMuted)
                        .lineLimit(1)
                    Button("New chat") {
                        Task { _ = await client.clearContext() }
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white.opacity(0.62))
                    .disabled(client.isActing)
                }
            }, trailing: {
                primaryButton("Open chat") { client.openChat() }
            })
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var workingBody: some View {
        let taskLine = client.state?.working?.task?.trimmingCharacters(in: .whitespacesAndNewlines)
        let detail = (taskLine?.isEmpty == false ? taskLine : nil) ?? client.activeTaskText ?? "Working…"
        return VStack(alignment: .leading, spacing: 10) {
            Spacer(minLength: 0)
            HStack(alignment: .center, spacing: 10) {
                PokebotAvatarView(image: client.avatar, size: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text(agentName)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                    Text(detail)
                        .font(.system(size: 13))
                        .foregroundStyle(Self.textSecondary)
                        .lineLimit(2)
                        .truncationMode(.tail)
                }
                Spacer(minLength: 8)
                ProgressView()
                    .controlSize(.small)
                    .tint(Self.textSecondary)
            }
            Spacer(minLength: 0)
            if let err = client.lastError {
                errorLine(err)
            }
            hairlineFooter(leading: {
                Text(serverName)
                    .font(.system(size: 12))
                    .foregroundStyle(Self.textMuted)
                    .lineLimit(1)
            }, trailing: {
                primaryButton("Open chat") { client.openChat() }
            })
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    @ViewBuilder
    private var approvalBody: some View {
        let approval = client.state?.pending.approvals.first
        VStack(alignment: .leading, spacing: 10) {
            identityRow(status: "needs approval", timestamp: nil) {
                VStack(alignment: .leading, spacing: 8) {
                    if let reason = approval?.reason, !reason.isEmpty {
                        Text(reason)
                            .font(.system(size: 13))
                            .foregroundStyle(Self.textSecondary)
                            .lineLimit(2)
                    } else if let kind = approval?.kind, !kind.isEmpty {
                        Text(kind)
                            .font(.system(size: 13))
                            .foregroundStyle(Self.textSecondary)
                            .lineLimit(1)
                    }
                    ScrollView(.vertical, showsIndicators: false) {
                        HStack(alignment: .top, spacing: 0) {
                            Rectangle()
                                .fill(Self.approvalAccent)
                                .frame(width: 1)
                            VStack(alignment: .leading, spacing: 4) {
                                if let command = approval?.command, !command.isEmpty {
                                    Text(verbatim: command)
                                        .font(.system(size: 12, design: .monospaced))
                                        .foregroundStyle(Self.buttonFill)
                                        .fixedSize(horizontal: false, vertical: true)
                                        .textSelection(.enabled)
                                }
                                if let cwd = approval?.cwd, !cwd.isEmpty {
                                    Text(verbatim: cwd)
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundStyle(Self.textMuted)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                }
                            }
                            .padding(.leading, 10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .frame(maxHeight: .infinity, alignment: .topLeading)
                }
            }
            if let err = client.lastError {
                errorLine(err)
            }
            hairlineFooter(leading: {
                Text(serverName)
                    .font(.system(size: 12))
                    .foregroundStyle(Self.textMuted)
                    .lineLimit(1)
            }, trailing: {
                HStack(spacing: 10) {
                    Button("Decline") {
                        guard let id = approval?.requestId else { return }
                        Task { _ = await client.respondApproval(requestId: id, accept: false) }
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.75))
                    .padding(.horizontal, 10)
                    .frame(height: 30)
                    .disabled(client.isActing || approval == nil)

                    primaryButton("Approve", disabled: client.isActing || approval == nil) {
                        guard let id = approval?.requestId else { return }
                        Task { _ = await client.respondApproval(requestId: id, accept: true) }
                    }
                }
            })
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    @ViewBuilder
    private var questionBody: some View {
        let prompt = client.state?.pending.prompts.first
        let question = prompt?.questions.first
        let options = question?.options ?? []
        VStack(alignment: .leading, spacing: 10) {
            identityRow(status: "asks", timestamp: nil) {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 8) {
                        if let header = question?.header, !header.isEmpty {
                            Text(header)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Self.questionAccent)
                        }
                        if let text = question?.question, !text.isEmpty {
                            markdownText(text)
                        }
                        if !options.isEmpty {
                            VStack(alignment: .leading, spacing: 5) {
                                ForEach(Array(options.enumerated()), id: \.offset) { index, option in
                                    Button {
                                        guard let prompt, let question, !prompt.requiresOpenBot else {
                                            client.openChat()
                                            return
                                        }
                                        Task {
                                            _ = await client.answerPrompt(requestId: prompt.requestId,
                                                                          questionId: question.id,
                                                                          answer: option.label)
                                        }
                                    } label: {
                                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                                            Text("\(index + 1)")
                                                .font(.system(size: 11, weight: .semibold).monospacedDigit())
                                                .foregroundStyle(Self.questionAccent)
                                                .frame(width: 14, alignment: .leading)
                                            VStack(alignment: .leading, spacing: 1) {
                                                Text(option.label)
                                                    .font(.system(size: 12.5, weight: .medium))
                                                    .foregroundStyle(.white)
                                                    .lineLimit(2)
                                                if let desc = option.description, !desc.isEmpty {
                                                    Text(desc)
                                                        .font(.system(size: 11))
                                                        .foregroundStyle(Self.textSecondary.opacity(0.8))
                                                        .lineLimit(2)
                                                }
                                            }
                                            Spacer(minLength: 0)
                                        }
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 6)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .background(Self.questionTint.opacity(0.14),
                                                    in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                    }
                                    .buttonStyle(.plain)
                                    .disabled(client.isActing)
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: .infinity, alignment: .topLeading)
            }
            if let err = client.lastError {
                errorLine(err)
            }
            if let prompt, let question, !prompt.requiresOpenBot {
                replyPill(placeholder: "Answer \(agentName)…") {
                    submitPromptAnswer(requestId: prompt.requestId, questionId: question.id)
                }
            }
            hairlineFooter(leading: {
                Text(serverName)
                    .font(.system(size: 12))
                    .foregroundStyle(Self.textMuted)
                    .lineLimit(1)
            }, trailing: {
                primaryButton(prompt?.requiresOpenBot == true ? "Answer in Pokebots" : "Open chat") {
                    client.openChat()
                }
            })
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var takeoverBody: some View {
        VStack(alignment: .leading, spacing: 10) {
            identityRow(status: "needs you", timestamp: nil) {
                Text("Browser takeover requested. Continue in Pokebots.")
                    .font(.system(size: 13))
                    .foregroundStyle(Self.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Spacer(minLength: 0)
            }
            hairlineFooter(leading: {
                Text(serverName)
                    .font(.system(size: 12))
                    .foregroundStyle(Self.textMuted)
                    .lineLimit(1)
            }, trailing: {
                primaryButton("Open in Pokebots") { client.openChat() }
            })
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    // MARK: - Disconnected State

    private var disconnectedBody: some View {
        VStack(alignment: .leading, spacing: 10) {
            identityRow(status: disconnectedStatusWord, timestamp: nil) {
                Text(disconnectedMessage)
                    .font(.system(size: 13))
                    .foregroundStyle(Self.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Spacer(minLength: 0)
            }
            hairlineFooter(leading: {
                Text(PokebotSupport.baseURL(from: client.bridgeAddress)?.host ?? serverName)
                    .font(.system(size: 12))
                    .foregroundStyle(Self.textMuted)
                    .lineLimit(1)
            }, trailing: {
                HStack(spacing: 8) {
                    if case .offline = client.connection {
                        Button("Retry") { client.refreshNow() }
                            .buttonStyle(.plain)
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(.white.opacity(0.75))
                            .padding(.horizontal, 10)
                            .frame(height: 30)
                    }
                    if client.connection == .off || client.connection == .unconfigured || client.connection == .unauthorized {
                        primaryButton("Settings") { service.openSettings() }
                    } else {
                        primaryButton("Open chat") { client.openChat() }
                    }
                }
            })
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var disconnectedStatusWord: String {
        switch client.connection {
        case .off: return "off"
        case .unconfigured: return "setup"
        case .connecting: return "connecting"
        case .unauthorized: return "unauthorized"
        case .offline: return "offline"
        case .connected: return "ready"
        }
    }

    private var disconnectedMessage: String {
        switch client.connection {
        case .off:
            return "Enable Pokebot in Notch settings to connect to your bridge."
        case .unconfigured:
            return "Add your Pokebot bridge token in Notch settings."
        case .connecting:
            return "Connecting to Pokebot…"
        case .unauthorized:
            return "Bridge token was rejected. Update it in Notch settings."
        case .offline(let detail):
            return detail.map { "Can't reach the bridge (\($0))." } ?? "Can't reach the Pokebot bridge right now."
        case .connected:
            return "Ready."
        }
    }

    // MARK: - Shared Building Blocks

    private func identityRow<Body: View>(status: String, timestamp: String?,
                                         @ViewBuilder content: () -> Body) -> some View {
        HStack(alignment: .top, spacing: 11) {
            PokebotAvatarView(image: client.avatar, size: 36)
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(agentName)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text(status)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Self.textSecondary)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    if let timestamp, !timestamp.isEmpty {
                        TimelineView(.periodic(from: .now, by: 30)) { context in
                            let relative = PokebotSupport.relativeTime(from: timestamp, now: context.date)
                            if !relative.isEmpty {
                                Text(relative)
                                    .font(.system(size: 13))
                                    .foregroundStyle(Self.textMuted)
                                    .monospacedDigit()
                                    .lineLimit(1)
                            }
                        }
                    }
                }
                content()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func replyPill(placeholder: String, onSubmit: @escaping () -> Void) -> some View {
        let canSend = !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !client.isSending && !client.isActing
        return HStack(spacing: 6) {
            PokebotReplyField(
                text: $draft,
                isFocused: $replyFocused,
                placeholder: placeholder,
                handle: replyField,
                onSubmit: onSubmit,
                onEscape: {
                    if !draft.isEmpty { draft = "" }
                }
            )
            .padding(.leading, 13)
            .frame(maxWidth: .infinity)
            .frame(height: 22)

            Button(action: onSubmit) {
                ZStack {
                    Circle()
                        .fill(Self.buttonFill)
                        .frame(width: 26, height: 26)
                    if client.isSending || client.isActing {
                        ProgressView()
                            .controlSize(.mini)
                            .tint(Self.buttonInk)
                    } else {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Self.buttonInk)
                    }
                }
                .opacity(canSend || client.isSending || client.isActing ? 1 : 0.3)
            }
            .buttonStyle(.plain)
            .disabled(!canSend)
            .padding(.trailing, 4)
            .accessibilityLabel("Send")
        }
        .frame(height: 34)
        .background(Color.white.opacity(0.06), in: Capsule())
        .overlay {
            Capsule()
                .strokeBorder(replyFocused ? Self.textMuted : Color.white.opacity(0.08), lineWidth: 1)
        }
        .contentShape(Capsule())
        .onTapGesture {
            guard !preview else { return }
            replyField.focus(makeKey: true)
        }
    }

    private func hairlineFooter<Leading: View, Trailing: View>(
        @ViewBuilder leading: () -> Leading,
        @ViewBuilder trailing: () -> Trailing
    ) -> some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(Color.white.opacity(0.08))
                .frame(height: 1)
            HStack(alignment: .center, spacing: 8) {
                leading()
                Spacer(minLength: 8)
                trailing()
            }
            .padding(.top, 9)
        }
    }

    private func primaryButton(_ title: String, disabled: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(Self.buttonInk)
                .padding(.horizontal, 12)
                .frame(height: 30)
                .background(Self.buttonFill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .opacity(disabled ? 0.45 : 1)
        .disabled(disabled)
    }

    private func errorLine(_ message: String) -> some View {
        Text(message)
            .font(.system(size: 11.5))
            .foregroundStyle(Self.approvalAccent)
            .lineLimit(1)
            .truncationMode(.tail)
    }

    @ViewBuilder
    private func markdownText(_ raw: String) -> some View {
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .inlineOnlyPreservingWhitespace
        )
        if let attributed = try? AttributedString(markdown: raw, options: options) {
            Text(attributed)
                .font(.system(size: 13))
                .foregroundStyle(Self.textSecondary)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        } else {
            Text(verbatim: raw)
                .font(.system(size: 13))
                .foregroundStyle(Self.textSecondary)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }
    }

    // MARK: - Submission

    private func submitReply() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !client.isSending else { return }
        Task {
            let ok = await client.sendMessage(text)
            if ok { draft = "" }
        }
    }

    private func submitPromptAnswer(requestId: String, questionId: String) {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !client.isActing else { return }
        Task {
            let ok = await client.answerPrompt(requestId: requestId, questionId: questionId, answer: text)
            if ok { draft = "" }
        }
    }
}

/// Real transparent Pokebot plush avatar (no circular gray clipping backdrop).
struct PokebotAvatarView: View {
    let image: NSImage?
    let size: CGFloat

    var body: some View {
        if let image {
            Image(nsImage: image)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: size, height: size)
        } else {
            Image(systemName: "bubble.left.fill")
                .font(.system(size: size * 0.56, weight: .medium))
                .foregroundStyle(Color(red: 145 / 255, green: 200 / 255, blue: 255 / 255))
                .frame(width: size, height: size)
        }
    }
}

/// Borderless single-line AppKit text field for the pill reply input.
/// Follows `NotchTaskField`'s non-activating panel focus model, suppresses the
/// macOS blue focus ring, and reports focus state so the outer pill renders a
/// neutral #979797 border.
struct PokebotReplyField: NSViewRepresentable {
    @Binding var text: String
    @Binding var isFocused: Bool
    var placeholder: String
    let handle: Handle
    var onSubmit: () -> Void
    var onEscape: () -> Void

    final class Handle {
        weak var field: NSTextField?

        func focus(makeKey: Bool) {
            guard let field, let window = field.window else { return }
            if makeKey, !window.isKeyWindow {
                window.makeKey()
            }
            if let editor = field.currentEditor(), window.firstResponder === editor { return }
            window.makeFirstResponder(field)
        }
    }

    final class FocusReportingField: NSTextField {
        var onFocusChange: (Bool) -> Void = { _ in }

        override func mouseDown(with event: NSEvent) {
            if let window, !window.isKeyWindow {
                window.makeKey()
            }
            super.mouseDown(with: event)
        }

        override func becomeFirstResponder() -> Bool {
            let ok = super.becomeFirstResponder()
            if ok { onFocusChange(true) }
            return ok
        }
    }

    func makeNSView(context: Context) -> FocusReportingField {
        let field = FocusReportingField()
        field.isBezeled = false
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.textColor = .white
        field.font = .systemFont(ofSize: 13)
        field.lineBreakMode = .byTruncatingHead
        field.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.delegate = context.coordinator
        field.onFocusChange = { focused in
            DispatchQueue.main.async {
                if self.isFocused != focused { self.isFocused = focused }
            }
        }
        field.placeholderAttributedString = NSAttributedString(
            string: placeholder,
            attributes: [
                .foregroundColor: NSColor(calibratedWhite: 151 / 255, alpha: 1),
                .font: NSFont.systemFont(ofSize: 13),
            ]
        )
        handle.field = field
        return field
    }

    func updateNSView(_ field: FocusReportingField, context: Context) {
        handle.field = field
        context.coordinator.text = $text
        context.coordinator.isFocused = $isFocused
        context.coordinator.onSubmit = onSubmit
        context.coordinator.onEscape = onEscape
        if field.placeholderAttributedString?.string != placeholder {
            field.placeholderAttributedString = NSAttributedString(
                string: placeholder,
                attributes: [
                    .foregroundColor: NSColor(calibratedWhite: 151 / 255, alpha: 1),
                    .font: NSFont.systemFont(ofSize: 13),
                ]
            )
        }
        guard field.stringValue != text else { return }
        if field.currentEditor() == nil || text.isEmpty {
            field.stringValue = text
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text, isFocused: $isFocused, onSubmit: onSubmit, onEscape: onEscape)
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var text: Binding<String>
        var isFocused: Binding<Bool>
        var onSubmit: () -> Void
        var onEscape: () -> Void

        init(text: Binding<String>, isFocused: Binding<Bool>,
             onSubmit: @escaping () -> Void, onEscape: @escaping () -> Void) {
            self.text = text
            self.isFocused = isFocused
            self.onSubmit = onSubmit
            self.onEscape = onEscape
        }

        func controlTextDidBeginEditing(_: Notification) {
            DispatchQueue.main.async { self.isFocused.wrappedValue = true }
        }

        func controlTextDidEndEditing(_: Notification) {
            DispatchQueue.main.async { self.isFocused.wrappedValue = false }
        }

        func controlTextDidChange(_ obj: Notification) {
            guard let field = obj.object as? NSTextField else { return }
            text.wrappedValue = field.stringValue
        }

        func control(_: NSControl, textView _: NSTextView, doCommandBy selector: Selector) -> Bool {
            if selector == #selector(NSResponder.insertNewline(_:)) {
                onSubmit()
                return true
            }
            if selector == #selector(NSResponder.cancelOperation(_:)) {
                onEscape()
                return true
            }
            return false
        }
    }
}

/// Settings controls for the Pokebot notch section: enable toggle, bridge URL,
/// Keychain-backed bridge token, and connection test.
struct NotchPokebotSettingsControls: View {
    @ObservedObject private var client = PokebotClient.shared
    @AppStorage(DefaultsKey.notchPokebotEnabled) private var enabled = false
    @AppStorage(DefaultsKey.notchPokebotBridgeURL) private var bridgeURL = PokebotSupport.defaultBridgeAddress

    @State private var urlDraft = ""
    @State private var tokenDraft = ""
    @State private var testing = false
    @State private var statusMessage: String?
    @State private var statusIsError = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle("Pokebot", isOn: $enabled)
            Text("Chat with Pokebot, approve tool calls, and answer questions directly from the notch.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if enabled {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Bridge URL").font(.caption.weight(.medium))
                    HStack(spacing: 8) {
                        TextField(PokebotSupport.defaultBridgeAddress, text: $urlDraft)
                            .textFieldStyle(.roundedBorder)
                            .onSubmit(saveURL)
                        Button("Save", action: saveURL)
                            .disabled(PokebotSupport.baseURL(from: urlDraft) == nil
                                      || PokebotSupport.baseURL(from: urlDraft)?.absoluteString == bridgeURL)
                    }
                    if PokebotSupport.baseURL(from: urlDraft) == nil {
                        Text("Use a valid http or https URL.")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Bridge token").font(.caption.weight(.medium))
                        Spacer()
                        if client.tokenPresent {
                            Text("Saved in Keychain")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    HStack(spacing: 8) {
                        SecureField(client.tokenPresent ? "Replace saved token" : "Paste bearer token",
                                    text: $tokenDraft)
                            .textFieldStyle(.roundedBorder)
                            .onSubmit(saveToken)
                        Button("Save", action: saveToken)
                            .disabled(tokenDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        if client.tokenPresent {
                            Button("Clear") {
                                client.clearToken()
                                statusMessage = "Token removed from Keychain."
                                statusIsError = false
                            }
                        }
                    }
                }

                HStack(spacing: 8) {
                    Button("Test connection") { testConnection() }
                        .disabled(testing || PokebotSupport.baseURL(from: urlDraft) == nil)
                    if testing {
                        ProgressView().controlSize(.small)
                    } else if let statusMessage {
                        Text(statusMessage)
                            .font(.caption)
                            .foregroundStyle(statusIsError ? Color.orange : Color.secondary)
                            .lineLimit(2)
                    } else {
                        Text(liveStatusSummary)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }
        }
        .onAppear {
            urlDraft = bridgeURL
            client.reloadToken()
        }
        .onChange(of: enabled) { _, _ in
            NotchService.shared.syncWithPreferences()
            client.sync()
        }
    }

    private var liveStatusSummary: String {
        switch client.connection {
        case .connected:
            if let agent = client.state?.agent {
                return "Connected · \(agent.name)\(agent.serverName.map { " (\($0))" } ?? "")"
            }
            return "Connected"
        case .connecting: return "Connecting…"
        case .unconfigured: return "Missing bridge token"
        case .unauthorized: return "Token rejected"
        case .offline(let detail): return detail ?? "Offline"
        case .off: return "Off"
        }
    }

    private func saveURL() {
        guard let normalized = PokebotSupport.baseURL(from: urlDraft)?.absoluteString else { return }
        bridgeURL = normalized
        urlDraft = normalized
        client.sync()
    }

    private func saveToken() {
        let candidate = tokenDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !candidate.isEmpty else { return }
        if client.saveToken(candidate) {
            tokenDraft = ""
            statusMessage = "Token saved to Keychain."
            statusIsError = false
        } else {
            statusMessage = "Couldn't save token to Keychain."
            statusIsError = true
        }
    }

    private func testConnection() {
        testing = true
        statusMessage = nil
        statusIsError = false
        let candidateURL = urlDraft
        let candidateToken = tokenDraft
        Task { @MainActor in
            let result = await client.testConnection(address: candidateURL, tokenOverride: candidateToken)
            switch result {
            case .success(let state):
                let server = state.agent.serverName.map { " · \($0)" } ?? ""
                statusMessage = "Connected to \(state.agent.name)\(server)"
                statusIsError = false
            case .failure(let error):
                statusMessage = error.localizedDescription
                statusIsError = true
            }
            testing = false
        }
    }
}
