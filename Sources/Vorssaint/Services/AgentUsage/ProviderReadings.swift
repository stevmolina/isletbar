import Combine
import Foundation

/// The latest provider readings, kept in memory so they survive the island
/// closing. The AI page asks for limits by itself; the All providers page also
/// asks for today's sessions, which take longer. Main thread only.
final class ProviderReadings: ObservableObject {
    static let shared = ProviderReadings()
    static let freshness: TimeInterval = 5 * 60

    @Published private(set) var limits: ProviderSnapshot?
    @Published private(set) var report: ProviderSnapshot?
    @Published private(set) var loadingReport = false
    private var limitsTask: Task<Void, Never>?
    private var reportTask: Task<Void, Never>?
    private(set) var readAt: [String: Date] = [:]
    private var limitsAsked = Date.distantPast
    private var reportAsked = Date.distantPast

    private var allowed: Bool { UserDefaults.standard.bool(forKey: DefaultsKey.providerAccess) }

    /// The cards the AI page adds beside its own.
    var pageCards: [ProviderUsage] {
        limits?.pageCards(shownClaudeEmail: AgentUsageService.shared.claudeAccountIdentity?.email
            ?? ClaudeExtraAccounts.defaultEmail()) ?? []
    }

    func refreshLimits(now: Date = Date()) {
        guard allowed else { return clear() }
        guard limitsTask == nil, reportTask == nil, now.timeIntervalSince(limitsAsked) >= Self.freshness else { return }
        limitsAsked = now
        limitsTask = Task { @MainActor in
            let result = await ProviderSnapshot.fetch(allowed: true, sessions: false)
            guard !Task.isCancelled else { return }
            limitsTask = nil
            keep(result)
        }
    }

    func refreshReport(force: Bool = false, now: Date = Date()) {
        guard allowed else { return clear() }
        guard reportTask == nil, force || now.timeIntervalSince(reportAsked) >= Self.freshness else { return }
        reportAsked = now
        loadingReport = true
        reportTask = Task { @MainActor in
            let result = await ProviderSnapshot.fetch(allowed: true)
            guard !Task.isCancelled else { return }
            reportTask = nil
            loadingReport = false
            report = result
            limitsAsked = Date()
            keep(result)
        }
    }

    /// Provider access was switched off: nothing stays on screen.
    func clear() {
        limitsTask?.cancel(); limitsTask = nil
        reportTask?.cancel(); reportTask = nil
        limitsAsked = .distantPast; reportAsked = .distantPast
        if loadingReport { loadingReport = false }
        readAt = [:]
        if limits != nil { limits = nil }
        if report != nil { report = nil }
    }

    /// A failed check never blanks the last good reading.
    private func keep(_ result: ProviderSnapshot) {
        if !result.cards.isEmpty || limits == nil {
            limits = result.filling(from: limits, readAt: &readAt, now: Date())
        }
    }
}
