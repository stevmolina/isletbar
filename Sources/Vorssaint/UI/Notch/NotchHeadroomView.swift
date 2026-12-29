// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

// The pace of every plan on the AI page: who to use next, who to ease off,
// and where each one lands by its reset. English only, like All providers.

private let spareGreen = Color(red: 0.36, green: 0.86, blue: 0.58)

extension HeadroomPlan {
    static func id(_ provider: AgentProvider, account: String? = nil) -> String {
        "local|" + provider.rawValue + "|" + (account ?? "")
    }

    init?(_ reading: ProviderUsage, now: Date, observedAt: Date? = nil) {
        let windows = reading.metrics.map { metric -> Window in
            // A window that renewed after the reading starts full again.
            let renewed = metric.resetsAt.map { $0 <= now } ?? false
            return Window(label: metric.label, used: renewed ? 0 : min(1, max(0, metric.usedPercent / 100)),
                          length: Self.length(metric.label), resetsAt: metric.resetsAt)
        }
        let group = reading.account?.label?.replacingOccurrences(of: " models", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: " and ", with: "/")
        self.init(id: ProviderSnapshot.key(reading), provider: AgentProvider(rawValue: reading.provider.lowercased()),
                  name: reading.provider, detail: group ?? Self.short(reading.email), windows: windows, now: now, observedAt: observedAt)
    }

    static func tint(_ name: String) -> Color {
        if let provider = AgentProvider(rawValue: name.lowercased()) { return provider.tint }
        switch HeadroomLogos.key(for: name) {
        case "antigravity": return Color(red: 0.67, green: 0.55, blue: 1)
        case "grok": return Color(red: 0.62, green: 0.80, blue: 0.90)
        case "muse": return Color(red: 0.30, green: 0.61, blue: 1)
        case "opencode": return AgentProvider.opencode.tint
        default: return .teal
        }
    }

    var tint: Color { provider?.tint ?? Self.tint(name) }

    var signal: Color {
        switch status {
        case .out: return .red
        case .hot: return .orange
        case .spare, .untouched: return spareGreen
        case .steady, .early: return .white.opacity(0.6)
        }
    }

    /// An hour today, a weekday this week, a date after that.
    static func day(_ date: Date, now: Date, locale: Locale) -> String {
        if Calendar.current.isDate(date, inSameDayAs: now) { return date.formatted(.dateTime.hour().locale(locale)) }
        if date.timeIntervalSince(now) < 6.5 * 86_400 { return date.formatted(.dateTime.weekday(.abbreviated).locale(locale)) }
        return date.formatted(.dateTime.day().month(.abbreviated).locale(locale))
    }

    func verdict(_ now: Date, locale: Locale) -> String {
        if let warning = shortWarning, status != .out {
            let label = warning.label.isEmpty ? "Session" : warning.label
            return label + " " + AgentFormat.percent(1 - warning.used, locale: locale) + " left"
        }
        switch status {
        case .out: return main.resetsAt.map { "Back " + Self.day($0, now: now, locale: locale) } ?? "Used up"
        case .hot: return runsOut.map { "Runs out " + Self.day($0, now: now, locale: locale) } ?? "Too fast"
        case .spare: return AgentFormat.percent(unused ?? 0) + " to spare"
        case .untouched: return "Untouched"
        case .steady: return "On pace"
        case .early: return "Just reset"
        }
    }

    var fullName: String { detail.map { name + " · " + $0 } ?? name }
}

private struct HeadroomPlansKey: EnvironmentKey { static let defaultValue: [HeadroomPlan] = [] }
extension EnvironmentValues {
    var headroomPlans: [HeadroomPlan] {
        get { self[HeadroomPlansKey.self] }
        set { self[HeadroomPlansKey.self] = newValue }
    }
}

// MARK: Pieces

private struct HeadroomMark: View {
    let plan: HeadroomPlan
    var size: CGFloat = 13

    var body: some View {
        Group {
            if let provider = plan.provider {
                NotchAgentMark(provider: provider, size: size, tint: plan.tint)
            } else if let image = HeadroomLogos.image(for: plan.name) {
                Image(nsImage: image).renderingMode(.template).resizable().scaledToFit()
                    .foregroundStyle(plan.tint).frame(width: size, height: size)
            } else {
                Image(systemName: "sparkles").font(.system(size: size)).foregroundStyle(plan.tint)
            }
        }
        .frame(width: size * 1.35, height: size * 1.35)
        .accessibilityHidden(true)
    }
}

struct HeadroomPaceChip: View {
    let plan: HeadroomPlan
    let now: Date
    @Environment(\.locale) private var locale
    var body: some View { NotchAgentChip(text: plan.verdict(now, locale: locale), tint: plan.signal).fixedSize() }
}

struct HeadroomTabBar: View {
    let tabs: [NotchAgentTab]
    let selected: NotchAgentTab
    let pick: HeadroomPlan?
    let choose: (NotchAgentTab) -> Void

    var body: some View {
        HStack(spacing: 4) {
            ForEach(tabs) { tab in
                Button { choose(tab) } label: {
                    Text(tab.rawValue.capitalized)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(tab == selected ? 1 : 0.55))
                        .padding(.horizontal, 12).frame(height: NotchAgentSupport.tabBarHeight)
                        .background(.white.opacity(tab == selected ? 0.14 : 0), in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .fixedSize()
                .accessibilityAddTraits(tab == selected ? .isSelected : [])
            }
            Spacer(minLength: 6)
            if let pick {
                HStack(spacing: 5) {
                    HeadroomMark(plan: pick, size: 11)
                    Text("Use \(pick.fullName) next").font(.system(size: 11, weight: .semibold))
                    ViewThatFits(in: .horizontal) {
                        Text(AgentFormat.percent(pick.usable) + " left now").font(.system(size: 11)).foregroundStyle(.secondary).fixedSize()
                        EmptyView()
                    }
                }
                .lineLimit(1)
                .help(pick.fullName)
                .accessibilityElement(children: .combine)
            }
        }
        .frame(height: NotchAgentSupport.tabBarHeight)
    }
}

// MARK: Pace

/// The answer in words: who to use, who to ease off.
struct HeadroomAdviceCard: View {
    let plans: [HeadroomPlan]
    let now: Date
    @Environment(\.locale) private var locale

    var body: some View {
        let pick = HeadroomPlan.pick(plans), hot = HeadroomPlan.easeOff(plans)
        NotchAgentCardChrome {
            HStack(spacing: 14) {
                if let pick { half(pick, title: "Use \(pick.fullName) next", line: pickLine(pick)) }
                if pick != nil, hot != nil { Rectangle().fill(.white.opacity(0.1)).frame(width: 1, height: 34) }
                if let hot { half(hot, title: "Ease off \(hot.fullName)", line: hotLine(hot)) }
                if pick == nil, hot == nil {
                    Text(plans.isEmpty ? "No limits read yet." : "No plan has enough room to recommend right now.")
                        .font(.system(size: 10.5)).foregroundStyle(.secondary)
                }
            }
            .frame(maxHeight: .infinity)
        }
        .frame(height: NotchAgentSupport.adviceHeight)
    }

    private func half(_ plan: HeadroomPlan, title: String, line: String) -> some View {
        HStack(spacing: 10) {
            ZStack {
                NotchAgentRing(value: plan.usable, tint: plan.tint, lineWidth: 3)
                HeadroomMark(plan: plan, size: 13)
            }
            .frame(width: 36, height: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(.white)
                Text(line).font(.system(size: 10)).foregroundStyle(plan.signal)
            }
            .lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .help(plan.fullName)
        .accessibilityElement(children: .combine)
    }

    private func pickLine(_ plan: HeadroomPlan) -> String {
        let left = AgentFormat.percent(plan.usable) + " left now"
        guard plan.status == .spare, let unused = plan.unused else { return left }
        return left + ", " + AgentFormat.percent(unused) + " would go unused"
    }

    private func hotLine(_ plan: HeadroomPlan) -> String {
        let verdict = plan.verdict(now, locale: locale)
        return (plan.shortWarning ?? plan.main).resetsAt.map { verdict + ", resets " + HeadroomPlan.day($0, now: now, locale: locale) } ?? verdict
    }
}

/// One column a plan: what is used now, and where the pace lands by the
/// reset. A column past the dashed line runs out early.
struct HeadroomForecastCard: View {
    let plans: [HeadroomPlan]
    let now: Date
    @Environment(\.locale) private var locale
    /// The tallest column, as a share of the allowance.
    private var top: Double {
        let highest = plans.compactMap(\.projected).max() ?? 0
        return max(1.4, ceil((highest * 100 + 15) / 10) / 10)
    }

    var body: some View {
        NotchAgentCardChrome {
            VStack(alignment: .leading, spacing: 8) {
                NotchAgentCardHeader(title: "At this pace, by each reset", symbol: "chart.line.uptrend.xyaxis") {
                    Text("solid: used   faded: forecast").font(.system(size: 9.5)).foregroundStyle(.secondary)
                }
                HStack(alignment: .bottom, spacing: 8) {
                    ForEach(plans) { column($0) }
                }
            }
        }
        .frame(height: NotchAgentSupport.forecastHeight)
    }

    private func column(_ plan: HeadroomPlan) -> some View {
        let verdict = plan.verdict(now, locale: locale)
        let quota = plan.main.label.isEmpty ? "Main quota" : plan.main.label
        let forecast = plan.projected.map { ", projected " + String(format: "%.0f%%", $0 * 100) } ?? ""
        let summary = quota + " " + AgentFormat.percent(plan.main.used) + " used" + forecast + " · " + verdict
        return VStack(spacing: 4) {
            bar(plan)
            HStack(spacing: 3) {
                HeadroomMark(plan: plan, size: 9)
                // Two of one provider are told apart by account, not by name.
                Text(plan.detail ?? plan.name).font(.system(size: 9.5, weight: .medium))
            }
            .frame(height: 13)
            Text(verdict).font(.system(size: 9, weight: .medium)).foregroundStyle(plan.signal)
        }
        .lineLimit(1).minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity)
        .help(plan.fullName + " · " + summary)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(plan.fullName)
        .accessibilityValue(summary)
    }

    private func bar(_ plan: HeadroomPlan) -> some View {
        GeometryReader { proxy in
            let height = proxy.size.height
            let used = max(2, height * plan.main.used / top)
            let landing = max(used, height * min(top, plan.projected ?? 0) / top)
            let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
            let line = height * (1 - 1 / top)
            ZStack(alignment: .bottom) {
                shape.fill(.white.opacity(0.05)).frame(height: height / top)
                shape.fill((plan.status == .hot ? Color.orange : plan.tint).opacity(0.28)).frame(height: landing)
                shape.fill(plan.tint).frame(height: used)
            }
            .frame(width: min(34, proxy.size.width))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            Path { path in
                path.move(to: CGPoint(x: -4, y: line))
                path.addLine(to: CGPoint(x: proxy.size.width + 4, y: line))
            }
            .stroke(.white.opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
        }
    }
}

// MARK: Usage

/// The period's models: each one's share, tokens and cost.
struct HeadroomModelsCard: View {
    let snapshot: AgentUsageSnapshot
    let period: AgentPeriod
    let text: NotchAgentStrings

    var body: some View {
        let reading = snapshot.usage(period)
        let models = Array(reading.models.prefix(5))
        NotchAgentCardChrome {
            if models.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    NotchAgentCardHeader(title: text.modelsCard, symbol: NotchAgentCard.models.symbol)
                    Text(text.noActivity).font(.system(size: 10.5)).foregroundStyle(.secondary)
                }
            } else {
                HStack(spacing: 14) {
                    donut(reading)
                    VStack(spacing: 4) {
                        ForEach(models.indices, id: \.self) { row(models, $0) }
                    }
                }
                .frame(maxHeight: .infinity)
            }
        }
        .frame(height: NotchAgentSupport.modelsHeight)
    }

    /// Models of one provider share its color, each a step quieter.
    private func color(_ models: [AgentShare], _ index: Int) -> Color {
        let step = models.prefix(index).filter { $0.provider == models[index].provider }.count
        return (models[index].provider?.tint ?? .white).opacity(max(0.25, 1 - Double(step) * 0.27))
    }

    private func row(_ models: [AgentShare], _ index: Int) -> some View {
        let model = models[index]
        let tokens = AgentFormat.tokens(model.totals.tokens.total), cost = AgentFormat.cost(model.totals)
        return HStack(spacing: 6) {
            Circle().fill(color(models, index)).frame(width: 6, height: 6)
            Text(model.name).fontWeight(.medium).truncationMode(.middle)
            Spacer(minLength: 4)
            Text(tokens).foregroundStyle(.secondary).frame(width: 52, alignment: .trailing)
            Text(cost).frame(width: 58, alignment: .trailing)
        }
        .font(.system(size: 10.5)).monospacedDigit().lineLimit(1)
        .accessibilityRepresentation {
            Text(verbatim: text.costDescription([model.name, text.tokens(tokens), cost].joined(separator: " · "),
                                                partial: model.totals.hasPartialCost))
        }
    }

    /// Shares are by cost only while every model has a price.
    private func donut(_ reading: AgentPeriodUsage) -> some View {
        let shares = Array(reading.models.prefix(5))
        let all = reading.models.reduce(0) { $0 + $1.totals.weight(byCost: reading.fullyPriced) }
        let weights = shares.map { $0.totals.weight(byCost: reading.fullyPriced) / max(all, .leastNonzeroMagnitude) }
        return ZStack {
            Circle().stroke(.white.opacity(0.13), lineWidth: 10)
            ForEach(shares.indices, id: \.self) { index in
                let start = weights.prefix(index).reduce(0, +), end = start + weights[index]
                Circle().trim(from: start + 0.004, to: max(start + 0.004, end - 0.004))
                    .stroke(color(shares, index), lineWidth: 10)
                    .rotationEffect(.degrees(-90))
            }
            VStack(spacing: 0) {
                Text(AgentFormat.cost(snapshot, for: period)).font(.system(size: 14, weight: .semibold, design: .rounded))
                Text(AgentFormat.tokens(reading.total.tokens.total)).font(.system(size: 9.5)).foregroundStyle(.secondary)
            }
            .monospacedDigit().lineLimit(1).minimumScaleFactor(0.6).padding(.horizontal, 9)
        }
        .padding(5)
        .frame(width: 86, height: 86)
        .help(snapshot.hasPartialCost(period) ? text.partialCostNote : text.valueNote)
    }
}
