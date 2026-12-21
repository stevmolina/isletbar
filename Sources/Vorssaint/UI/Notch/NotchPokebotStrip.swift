// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// Tinted pill badge shared by both the hanging strip (beside a physical
/// camera) and the floating capsule strip.
struct PokebotStripBadgeView: View {
    let badge: PokebotStripBadge

    private var foreground: Color {
        switch badge {
        case .working: return Color(red: 49 / 255, green: 207 / 255, blue: 118 / 255)
        case .approval, .takeover: return Color(red: 255 / 255, green: 148 / 255, blue: 18 / 255)
        case .question: return Color(red: 139 / 255, green: 222 / 255, blue: 232 / 255)
        case .message: return Color(red: 145 / 255, green: 200 / 255, blue: 255 / 255)
        }
    }

    private var background: Color {
        switch badge {
        case .working: return Color(red: 49 / 255, green: 207 / 255, blue: 118 / 255).opacity(0.12)
        case .approval, .takeover: return Color(red: 255 / 255, green: 148 / 255, blue: 18 / 255).opacity(0.18)
        case .question: return Color(red: 107 / 255, green: 199 / 255, blue: 217 / 255).opacity(0.16)
        case .message: return Color(red: 116 / 255, green: 185 / 255, blue: 255 / 255).opacity(0.16)
        }
    }

    var body: some View {
        HStack(spacing: 4) {
            if badge == .working {
                ProgressView()
                    .controlSize(.mini)
                    .scaleEffect(0.72)
                    .frame(width: 11, height: 11)
                    .tint(foreground)
            } else if badge == .approval {
                Image(systemName: "checkmark")
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(foreground)
            }
            Text(badge.label)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(foreground)
                .lineLimit(1)
        }
        .padding(.horizontal, 7)
        .frame(height: 20)
        .background(background, in: Capsule())
        .fixedSize()
    }
}

/// Closed-island hanging strip beside a physical camera:
/// left ear shows the 20x20 Pokebot avatar + "Pokebot", right ear shows the
/// soft tinted status pill. Clicking opens `.pokebot` directly.
struct NotchPokebotStrip: View {
    @ObservedObject var service: NotchService
    var displayGeometry: NotchGeometry? = nil
    @ObservedObject private var client = PokebotClient.shared
    @ObservedObject private var l10n = L10n.shared

    private var geometry: NotchGeometry { displayGeometry ?? service.compactActivityGeometry }
    private var badge: PokebotStripBadge { client.stripBadge ?? .working }

    var body: some View {
        let leftInset = geometry.compactActivityEdgeInset(boxHeight: 20, radius: 10)
        let rightInset = geometry.compactActivityEdgeInset(boxHeight: 20, radius: 10)
        Button { service.open(.pokebot) } label: {
            HStack(spacing: 0) {
                HStack(spacing: 6) {
                    PokebotAvatarView(image: client.avatar, size: 20)
                    if geometry.compactActivityWingWidth >= 82 {
                        Text(client.state?.agent.name ?? "Pokebot")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                    }
                }
                .padding(.leading, leftInset)
                .frame(width: geometry.compactActivityWingWidth, height: geometry.compactActivityContentHeight,
                       alignment: .leading)
                .clipped()

                Color.clear.frame(width: geometry.compactActivityCameraGap)

                PokebotStripBadgeView(badge: badge)
                    .padding(.trailing, rightInset)
                    .frame(width: geometry.compactActivityWingWidth, height: geometry.compactActivityContentHeight,
                           alignment: .trailing)
                    .clipped()
            }
            .frame(height: geometry.compactActivityContentHeight)
            .padding(.horizontal, geometry.compactActivityHorizontalPadding)
            .padding(.top, geometry.compactActivityTopPadding)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(client.state?.agent.name ?? "Pokebot")
        .accessibilityValue(badge.label)
        .accessibilityHint(FeatureStrings.notch(l10n.language).open)
    }
}

/// Floating capsule strip for displays without a physical camera.
struct NotchCapsulePokebotStrip: View {
    @ObservedObject var service: NotchService
    let size: CGSize
    var displayGeometry: NotchGeometry? = nil
    @ObservedObject private var client = PokebotClient.shared
    @ObservedObject private var l10n = L10n.shared

    private var geometry: NotchGeometry { displayGeometry ?? service.geometry }
    private var badge: PokebotStripBadge { client.stripBadge ?? .working }

    var body: some View {
        let side = NotchCapsuleLayout.side(geometry)
        let avatarSize = min(20, max(14, geometry.stripBodyHeight - 2))
        HStack(spacing: 0) {
            HStack(spacing: 6) {
                PokebotAvatarView(image: client.avatar, size: avatarSize)
                Text(client.state?.agent.name ?? "Pokebot")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            PokebotStripBadgeView(badge: badge)
        }
        .padding(.leading, side + NotchCapsuleLayout.endPadding)
        .padding(.trailing, side + NotchCapsuleLayout.endPadding)
        .frame(width: size.width, height: geometry.stripHeight)
        .contentShape(Rectangle())
        .onTapGesture { service.open(.pokebot) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(client.state?.agent.name ?? "Pokebot")
        .accessibilityValue(badge.label)
        .accessibilityHint(FeatureStrings.notch(l10n.language).open)
    }
}
