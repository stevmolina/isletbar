// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Foundation

/// Polls the authenticated Pokebot bridge and dispatches replies, approvals,
/// prompt answers, and context clears. Runs while Pokebot is enabled in Notch
/// settings; the bearer token lives exclusively in Keychain.
@MainActor
final class PokebotClient: ObservableObject {
    static let shared = PokebotClient()

    @Published private(set) var state: PokebotState?
    @Published private(set) var connection: PokebotConnection = .off
    @Published private(set) var avatar: NSImage?
    @Published private(set) var activeDelivery: PokebotDelivery?
    @Published private(set) var activeTaskText: String?
    @Published private(set) var isSending = false
    @Published private(set) var isActing = false
    @Published private(set) var lastError: String?
    @Published private(set) var hasUnread = false
    @Published private(set) var tokenPresent = false
    /// The answer a finished delivery carried, shown until the bridge's state
    /// reports the same reply as its latest message.
    @Published private(set) var deliveredAnswer: PokebotMessage?

    private var pollTask: Task<Void, Never>?
    private var avatarTask: Task<Void, Never>?
    private var sleepTask: Task<Void, Never>?
    private var defaultsObserver: NSObjectProtocol?
    private var runningAddress: String?
    private var cachedToken: String?
    private var lastReadMessageID: String?
    private var hasSeededInitialMessage = false
    private var avatarLoadedAddress: String?
    private var wakeRequested = false

    private let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.waitsForConnectivity = false
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 30
        return URLSession(configuration: config)
    }()

    private init() {}

    var enabled: Bool { PokebotSupport.isEnabled() }

    var bridgeAddress: String {
        UserDefaults.standard.string(forKey: DefaultsKey.notchPokebotBridgeURL)
            ?? PokebotSupport.defaultBridgeAddress
    }

    /// The reply to show: a just-finished delivery's answer, else the bridge's latest message.
    var latestReply: PokebotMessage? { deliveredAnswer ?? state?.latestMessage }

    var effectiveMode: PokebotMode {
        if let state {
            let mode = PokebotSupport.effectiveMode(state: state, activeDelivery: activeDelivery)
            return mode == .idle && deliveredAnswer != nil ? .message : mode
        }
        if let delivery = activeDelivery, delivery.isActive {
            return .working
        }
        return .idle
    }

    var stripBadge: PokebotStripBadge? {
        guard enabled, connection == .connected else { return nil }
        return PokebotSupport.stripBadge(mode: effectiveMode, hasUnread: hasUnread)
    }

    var claimsCompactActivity: Bool { stripBadge != nil }

    /// Starts observing settings and loads the Keychain token once. Called at launch.
    func start() {
        guard defaultsObserver == nil else { return }
        reloadToken()
        defaultsObserver = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { PokebotClient.shared.sync() }
        }
        sync()
    }

    func reloadToken() {
        cachedToken = PokebotTokenStore.read()
        tokenPresent = cachedToken != nil
        sync()
    }

    @discardableResult
    func saveToken(_ token: String) -> Bool {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, PokebotTokenStore.save(trimmed) else { return false }
        cachedToken = trimmed
        tokenPresent = true
        lastError = nil
        restartPolling()
        return true
    }

    func clearToken() {
        PokebotTokenStore.delete()
        cachedToken = nil
        tokenPresent = false
        stopPolling(nextConnection: enabled ? .unconfigured : .off)
    }

    func sync() {
        let address = bridgeAddress
        guard enabled else {
            stopPolling(nextConnection: .off)
            return
        }
        guard let token = cachedToken, !token.isEmpty else {
            stopPolling(nextConnection: .unconfigured)
            return
        }
        guard PokebotSupport.baseURL(from: address) != nil else {
            stopPolling(nextConnection: .offline("Invalid bridge URL"))
            return
        }
        if pollTask != nil, runningAddress == address { return }
        restartPolling()
    }

    func markRead() {
        if let id = state?.latestMessage?.id {
            lastReadMessageID = id
        }
        if hasUnread { hasUnread = false }
    }

    func refreshNow() {
        if pollTask == nil {
            sync()
        } else {
            wakePollLoop()
        }
    }

    func openChat() {
        let appURL = URL(fileURLWithPath: "/Applications/Pokebots.app")
        if FileManager.default.fileExists(atPath: appURL.path) {
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            NSWorkspace.shared.openApplication(at: appURL, configuration: config)
            return
        }
        let target = state?.chatUrl ?? PokebotSupport.defaultChatURL
        if let url = URL(string: target) {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - Actions

    func sendMessage(_ rawText: String) async -> Bool {
        let text = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return false }
        guard let token = cachedToken, let url = PokebotSupport.messagesURL(from: bridgeAddress) else {
            lastError = "Bridge token missing."
            return false
        }
        isSending = true
        lastError = nil
        defer { isSending = false }

        do {
            var request = authorizedRequest(url: url, method: "POST", token: token)
            let payload: [String: String] = [
                "text": text,
                "clientMessageId": "islet-\(UUID().uuidString.lowercased())",
            ]
            request.httpBody = try JSONSerialization.data(withJSONObject: payload)
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                lastError = "No response from bridge."
                return false
            }
            if http.statusCode == 401 || http.statusCode == 403 {
                connection = .unauthorized
                lastError = "Bridge token rejected."
                return false
            }
            guard (200...299).contains(http.statusCode) else {
                lastError = "Send failed (HTTP \(http.statusCode))."
                return false
            }
            if let sent = try? JSONDecoder().decode(PokebotSendResponse.self, from: data),
               let first = sent.deliveries.first {
                activeDelivery = PokebotDelivery(id: first.id, status: first.status,
                                                 turnId: nil, error: nil, answer: nil)
            } else {
                activeDelivery = PokebotDelivery(id: "", status: "running",
                                                 turnId: nil, error: nil, answer: nil)
            }
            activeTaskText = text
            deliveredAnswer = nil
            markRead()
            wakePollLoop()
            return true
        } catch {
            lastError = "Couldn't reach Pokebot."
            return false
        }
    }

    func respondApproval(requestId: String, accept: Bool) async -> Bool {
        guard let token = cachedToken,
              let url = PokebotSupport.approvalRespondURL(from: bridgeAddress, requestId: requestId)
        else { return false }
        isActing = true
        lastError = nil
        defer { isActing = false }

        do {
            var request = authorizedRequest(url: url, method: "POST", token: token)
            request.httpBody = try JSONSerialization.data(withJSONObject: [
                "decision": accept ? "accept" : "decline"
            ])
            let (_, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                lastError = "Approval request failed."
                return false
            }
            wakePollLoop()
            return true
        } catch {
            lastError = "Couldn't send approval."
            return false
        }
    }

    func answerPrompt(requestId: String, questionId: String, answer: String) async -> Bool {
        let trimmed = answer.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let token = cachedToken,
              let url = PokebotSupport.promptAnswerURL(from: bridgeAddress, requestId: requestId)
        else { return false }
        isActing = true
        lastError = nil
        defer { isActing = false }

        do {
            var request = authorizedRequest(url: url, method: "POST", token: token)
            request.httpBody = try JSONSerialization.data(withJSONObject: [
                "answers": [questionId: [trimmed]]
            ])
            let (_, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                lastError = "Answer failed."
                return false
            }
            wakePollLoop()
            return true
        } catch {
            lastError = "Couldn't send answer."
            return false
        }
    }

    func clearContext() async -> Bool {
        guard let token = cachedToken,
              let url = PokebotSupport.clearContextURL(from: bridgeAddress)
        else { return false }
        isActing = true
        lastError = nil
        defer { isActing = false }

        do {
            let request = authorizedRequest(url: url, method: "POST", token: token)
            let (_, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                lastError = "Couldn't start new chat."
                return false
            }
            activeDelivery = nil
            activeTaskText = nil
            deliveredAnswer = nil
            hasUnread = false
            wakePollLoop()
            return true
        } catch {
            lastError = "Couldn't reach Pokebot."
            return false
        }
    }

    /// One-shot verification used by Settings' Test button.
    func testConnection(address: String?, tokenOverride: String? = nil) async -> Result<PokebotState, Error> {
        let candidateToken = tokenOverride?.trimmingCharacters(in: .whitespacesAndNewlines)
        let token = (candidateToken?.isEmpty == false ? candidateToken : nil) ?? cachedToken ?? PokebotTokenStore.read()
        guard let token, !token.isEmpty else {
            return .failure(NSError(domain: "Pokebot", code: 1,
                                    userInfo: [NSLocalizedDescriptionKey: "Add a bridge token first."]))
        }
        guard let url = PokebotSupport.stateURL(from: address) else {
            return .failure(NSError(domain: "Pokebot", code: 2,
                                    userInfo: [NSLocalizedDescriptionKey: "Use a valid http or https bridge URL."]))
        }
        do {
            let request = authorizedRequest(url: url, method: "GET", token: token)
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                return .failure(NSError(domain: "Pokebot", code: 3,
                                        userInfo: [NSLocalizedDescriptionKey: "No response from bridge."]))
            }
            if http.statusCode == 401 || http.statusCode == 403 {
                return .failure(NSError(domain: "Pokebot", code: http.statusCode,
                                        userInfo: [NSLocalizedDescriptionKey: "Token rejected (HTTP \(http.statusCode))."]))
            }
            guard http.statusCode == 200 else {
                return .failure(NSError(domain: "Pokebot", code: http.statusCode,
                                        userInfo: [NSLocalizedDescriptionKey: "Bridge returned HTTP \(http.statusCode)."]))
            }
            let decoded = try JSONDecoder().decode(PokebotState.self, from: data)
            return .success(decoded)
        } catch {
            return .failure(error)
        }
    }

    // MARK: - Polling

    private func restartPolling() {
        pollTask?.cancel()
        sleepTask?.cancel()
        avatarTask?.cancel()
        let address = bridgeAddress
        runningAddress = address
        hasSeededInitialMessage = false
        if avatarLoadedAddress != address {
            avatar = nil
            avatarLoadedAddress = nil
        }
        connection = .connecting
        pollTask = Task { [weak self] in
            guard let self else { return }
            await self.runLoop(address: address)
        }
    }

    private func stopPolling(nextConnection: PokebotConnection) {
        pollTask?.cancel(); pollTask = nil
        sleepTask?.cancel(); sleepTask = nil
        avatarTask?.cancel(); avatarTask = nil
        runningAddress = nil
        deliveredAnswer = nil
        activeDelivery = nil
        activeTaskText = nil
        hasUnread = false
        hasSeededInitialMessage = false
        lastError = nil
        if state != nil { state = nil }
        if connection != nextConnection { connection = nextConnection }
    }

    private func wakePollLoop() {
        wakeRequested = true
        sleepTask?.cancel()
    }

    private func runLoop(address: String) async {
        var failures = 0
        while !Task.isCancelled {
            wakeRequested = false
            guard let token = cachedToken, !token.isEmpty else {
                connection = .unconfigured
                return
            }

            // Poll active delivery if we have a concrete delivery id.
            let deliveryId = activeDelivery?.id.isEmpty == false ? activeDelivery?.id : state?.working?.deliveryId
            if let deliveryId, !deliveryId.isEmpty,
               (activeDelivery?.isActive == true || state?.working != nil),
               let deliveryURL = PokebotSupport.deliveryURL(from: address, id: deliveryId) {
                await pollDelivery(url: deliveryURL, token: token)
            }

            if let stateURL = PokebotSupport.stateURL(from: address) {
                let ok = await pollState(url: stateURL, address: address, token: token)
                failures = ok ? 0 : failures + 1
            } else {
                connection = .offline("Invalid bridge URL")
                return
            }

            if Task.isCancelled { return }
            if wakeRequested { continue }

            let interval = PokebotSupport.pollInterval(mode: effectiveMode, failureCount: failures)
            let sleeper = Task<Void, Never> {
                try? await Task.sleep(for: .seconds(interval))
            }
            sleepTask = sleeper
            await sleeper.value
            sleepTask = nil
        }
    }

    private func pollDelivery(url: URL, token: String) async {
        do {
            let request = authorizedRequest(url: url, method: "GET", token: token)
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { return }
            let delivery = try JSONDecoder().decode(PokebotDelivery.self, from: data)
            if delivery.isTerminal {
                if let err = delivery.error, !err.isEmpty {
                    lastError = err
                }
                if let answer = PokebotSupport.answerMessage(for: delivery) {
                    deliveredAnswer = answer
                    if !isPokebotVisible { hasUnread = true }
                }
                activeDelivery = nil
                activeTaskText = nil
            } else {
                activeDelivery = delivery
            }
        } catch {
            // State poll will surface connectivity errors.
        }
    }

    private func pollState(url: URL, address: String, token: String) async -> Bool {
        do {
            let request = authorizedRequest(url: url, method: "GET", token: token)
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                connection = .offline("No response")
                return false
            }
            if http.statusCode == 401 || http.statusCode == 403 {
                connection = .unauthorized
                return false
            }
            guard http.statusCode == 200 else {
                connection = .offline("HTTP \(http.statusCode)")
                return false
            }
            let decoded = try JSONDecoder().decode(PokebotState.self, from: data)
            applyState(decoded, address: address, token: token)
            return true
        } catch {
            if !Task.isCancelled {
                connection = .offline("Offline")
            }
            return false
        }
    }

    private var isPokebotVisible: Bool {
        NotchService.shared.expanded && NotchService.shared.selected == .pokebot
            && !NotchService.shared.showingSections && !NotchService.shared.showingAppPanel
            && !NotchService.shared.showingCommandBar
    }

    private func applyState(_ next: PokebotState, address: String, token: String) {
        let isPokebotVisible = self.isPokebotVisible
        // The bridge caught up with the delivery's answer: its own message,
        // with its real id and time, takes over.
        if let delivered = deliveredAnswer, let latest = next.latestMessage,
           PokebotSupport.sameReply(latest.text, delivered.text) {
            deliveredAnswer = nil
            if !hasUnread { lastReadMessageID = latest.id }
        }

        if !hasSeededInitialMessage {
            hasSeededInitialMessage = true
            lastReadMessageID = next.latestMessage?.id
            hasUnread = false
        } else if let latest = next.latestMessage, latest.id != lastReadMessageID {
            if isPokebotVisible || latest.author != "assistant" {
                lastReadMessageID = latest.id
                hasUnread = false
            } else {
                hasUnread = true
            }
        } else if isPokebotVisible {
            hasUnread = false
        }

        // If the server is no longer working and a new assistant reply arrived
        // or the placeholder delivery had no concrete id, clear local working state.
        if next.working == nil, let delivery = activeDelivery {
            if delivery.id.isEmpty || next.latestMessage?.id != lastReadMessageID {
                activeDelivery = nil
                activeTaskText = nil
            }
        }

        if state != next { state = next }
        if connection != .connected { connection = .connected }

        if avatarLoadedAddress != address, avatarTask == nil {
            loadAvatar(address: address, token: token)
        }
    }

    private func loadAvatar(address: String, token: String) {
        guard let url = PokebotSupport.avatarURL(from: address) else { return }
        avatarTask = Task { [weak self] in
            defer { self?.avatarTask = nil }
            guard let self else { return }
            do {
                let request = self.authorizedRequest(url: url, method: "GET", token: token)
                let (data, response) = try await self.session.data(for: request)
                guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                      let image = NSImage(data: data), image.size.width > 0
                else { return }
                self.avatar = image
                self.avatarLoadedAddress = address
            } catch {
                // Retry naturally on next poll cycle if needed.
            }
        }
    }

    private func authorizedRequest(url: URL, method: String, token: String) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if method == "POST" {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        return request
    }
}
