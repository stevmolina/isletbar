import SwiftUI

struct IsletProviderPanel: View {
    var localCards: ((Set<String>) -> AnyView)? = nil
    @AppStorage(DefaultsKey.providerAccess) private var allowed = false
    @State private var sample = false
    @State private var loading = false
    @State private var report: ProviderSnapshot?
    @State private var request = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Toggle("Provider access", isOn: $allowed).toggleStyle(.switch)
                Spacer()
                Button(sample ? "Exit sample" : "Sample") { sample.toggle() }
            }
            Text("Allows automatic Claude and Codex checks. Refresh reads sessions, uses saved logins (including Keychain) and contacts providers and pricing services. Active requests may finish.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if sample {
                Text("SAMPLE DATA").font(.caption.bold()).foregroundStyle(.orange)
                details(.sample)
            } else if allowed {
                Button(loading ? "Reading…" : "Refresh") { request += 1 }.disabled(loading)
                if let report { details(report) }
            } else {
                Text("Off · Local tracking and alerts still work.").font(.caption)
            }
            if let localCards, !sample {
                let names = (allowed ? report?.cards ?? [] : []).map { card in
                    let name = card.provider.lowercased()
                    return name == "opencode go" ? "opencode" : name
                }
                localCards(Set(names))
            }
        }
        .onChange(of: allowed) { _, _ in report = nil; request = 0; loading = false }
        .task(id: request) {
            guard allowed, request > 0 else { return }
            loading = true
            let response = await ProviderSnapshot.fetch(allowed: allowed)
            guard !Task.isCancelled, allowed else { return }
            report = response
            loading = false
        }
    }

    @ViewBuilder private func details(_ data: ProviderSnapshot) -> some View {
        ForEach(data.issues, id: \.self) { Text($0).font(.caption) }
        if data.sessions.isEmpty && data.cards.isEmpty {
            Text("No readings. Sign in to your provider apps and refresh.")
        }
        if !data.sessions.isEmpty {
            Text("Today · Estimated spend").font(.headline)
            let groups = Dictionary(grouping: data.sessions, by: \.client)
            ForEach(groups.keys.sorted(), id: \.self) { client in
                let rows = groups[client] ?? []
                DisclosureGroup {
                    ForEach(rows) { row in
                        HStack {
                            Text(row.primaryModel).lineLimit(1)
                            Spacer()
                            Text(row.cost, format: .currency(code: "USD"))
                        }.font(.caption)
                    }
                } label: {
                    HStack {
                        Text(client == "gemini" ? "Gemini CLI" : client)
                        Text("×\(rows.count)").foregroundStyle(.secondary)
                        Spacer()
                        Text(rows.reduce(0) { $0 + $1.cost }, format: .currency(code: "USD"))
                    }
                }
            }
        }
        ForEach(data.cards.indices, id: \.self) { i in
            let card = data.cards[i]
            NotchAgentCardChrome {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(card.provider).bold()
                        if card.provider.lowercased() == "antigravity" { Text(card.account?.label ?? "") }
                        else if data.cards.filter({ $0.provider == card.provider }).count > 1 {
                            Text("Account \(data.cards[...i].filter { $0.provider == card.provider }.count)")
                        }
                        Spacer()
                        Text(card.plan ?? "").foregroundStyle(.secondary)
                    }
                    if let count = card.resetCredits?.availableCount { Text("\(count) resets available") }
                    if card.credit?.unlimited == true { Text("Unlimited credits") }
                    else if let balance = card.credit?.balance { Text("Credit balance · \(balance)") }
                    else if let available = card.credit?.has_credits { Text(available ? "Credits available" : "No credits left") }
                    ForEach(card.metrics.indices, id: \.self) { j in
                        let metric = card.metrics[j]
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(metric.label)
                                Spacer()
                                Text(metric.remainingLabel ?? String(format: "%.0f%% left", locale: Locale.current, metric.remainingPercent))
                            }
                            ProgressView(value: min(100, max(0, metric.remainingPercent)), total: 100)
                                .tint(metric.remainingPercent < 15 ? .orange : .teal)
                            if let reset = metric.resetsAt {
                                Text("Resets \(reset.formatted(date: .abbreviated, time: .shortened))")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
    }
}
