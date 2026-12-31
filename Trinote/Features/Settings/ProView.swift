import StoreKit
import SwiftUI

/// Triquid Notes Pro: what it adds, the one-time price, buy and restore. Shown from Settings, wherever a Pro feature
/// is tapped (`highlight` puts that feature first) and once at the end of the first setup.
struct ProView: View {
    var highlight: ProFeature?
    /// Shown at the end of the first setup: "Not Now" carries on with the free app.
    var isOnboarding = false
    /// Shown once to someone who had the app before Pro: Pro is theirs, free.
    var isEarlyUserThanks = false
    @Environment(\.dismiss) private var dismiss
    private var store: ProStore { ProStore.shared }
    private let accent = SurfacePalette.currentAccent

    private var features: [ProFeature] {
        guard let highlight else { return ProFeature.allCases }
        return [highlight] + ProFeature.allCases.filter { $0 != highlight }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 28) {
                    hero
                    VStack(spacing: 10) {
                        ForEach(features) { feature in
                            featureCard(feature)
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
            .background(backdrop.ignoresSafeArea())
            .safeAreaInset(edge: .bottom) { purchasePanel }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(isOnboarding && !store.isPro
                           ? String(localized: "Not Now", comment: "Pro sheet after setup: continue with the free app")
                           : String(localized: "Done", comment: "Close the Pro sheet")) { dismiss() }
                }
            }
            .task { await store.refresh() }
        }
        // A sheet doesn't take the app's accent on its own.
        .tint(accent.color)
    }

    // MARK: - Hero

    private var hero: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(accent.color.opacity(0.25))
                    .frame(width: 116, height: 116)
                    .blur(radius: 24)
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .fill(LinearGradient(colors: [accent.color, accent.color.opacity(0.65)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 80, height: 80)
                    .shadow(color: accent.color.opacity(0.45), radius: 18, y: 8)
                Image(systemName: isEarlyUserThanks ? "gift.fill" : store.isPro ? "checkmark.seal.fill" : "sparkles")
                    .font(.system(size: 38, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .padding(.top, 8)
            .accessibilityHidden(true)

            Text("Triquid Notes Pro", comment: "Pro sheet title")
                .font(.system(.largeTitle, design: .serif).bold())
                .multilineTextAlignment(.center)
            Text(isEarlyUserThanks
                 ? String(localized: "Pro is yours, for free", comment: "Pro sheet headline for people who had the app before Pro")
                 : store.isPro
                 ? String(localized: "Pro is unlocked. Thank you for supporting Triquid Notes.", comment: "Pro sheet: already unlocked")
                 : String(localized: "Get more out of your notes", comment: "Pro sheet headline"))
                .font(.title3.weight(.semibold))
                .foregroundStyle(accent.color)
                .multilineTextAlignment(.center)
            if isEarlyUserThanks {
                Text(String(localized: "Thank you for using Triquid Notes from the start. Everything in Pro is unlocked on all your devices, at no cost.", comment: "Pro sheet: thank-you for people who had the app before Pro"))
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            } else if !store.isPro {
                Text(isOnboarding
                     ? String(localized: "You're all set. Everything you need for your notes is free. Pro adds more, with one purchase for iPhone, iPad and Mac.", comment: "Pro sheet at the end of the first setup")
                     : String(localized: "Triquid Notes stays free. Pro is a one-time purchase for iPhone, iPad and Mac, and supports its development.", comment: "Pro sheet: pitch"))
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.top, 4)
    }

    private var backdrop: some View {
        LinearGradient(
            colors: [accent.color.opacity(0.22), Color.trinoteGround, Color.trinoteGround],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    // MARK: - Features

    private func featureCard(_ feature: ProFeature) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: feature.systemImage)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .background(feature.tileGradient, in: .rect(cornerRadius: 12, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(feature.title)
                    .font(.headline)
                    .foregroundStyle(Color.trinoteTextPrimary)
                Text(feature.detail)
                    .font(.subheadline)
                    .foregroundStyle(Color.trinoteTextSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            if store.isPro {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.tint)
            }
        }
        .padding(14)
        .background(Color.trinoteCard, in: .rect(cornerRadius: 18, style: .continuous))
        .overlay {
            if feature == highlight, !store.isPro {
                RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(accent.color, lineWidth: 2)
            }
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: - Purchase

    @ViewBuilder
    private var purchasePanel: some View {
        if isEarlyUserThanks {
            Button { dismiss() } label: {
                Text(String(localized: "Continue", comment: "Pro thank-you sheet: close"))
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 56)
                    .background(accent.color, in: .capsule)
                    .contentShape(.capsule)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 20)
            .padding(.top, 14)
            .padding(.bottom, 8)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
            .background(.bar)
        } else if !store.isPro {
            VStack(spacing: 10) {
                Button {
                    Task {
                        await store.purchase()
                        if store.isPro { dismiss() }
                    }
                } label: {
                    HStack(spacing: 10) {
                        if store.isPurchasing {
                            ProgressView().tint(.white)
                        } else {
                            Image(systemName: "sparkles")
                        }
                        Text(store.product.map {
                            String(localized: "Unlock Pro for \($0.displayPrice)", comment: "Pro purchase button with price")
                        } ?? String(localized: "Unlock Pro", comment: "Pro purchase button before the price is loaded"))
                    }
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 56)
                    .background(
                        LinearGradient(colors: [accent.color, accent.color.opacity(0.75)], startPoint: .leading, endPoint: .trailing),
                        in: .capsule
                    )
                    .shadow(color: accent.color.opacity(0.4), radius: 12, y: 6)
                    .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .disabled(store.isPurchasing)

                Text(String(localized: "One-time purchase · No subscription · Family Sharing", comment: "Pro sheet: reassurance under the buy button"))
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(Color.trinoteTextSecondary)
                    .multilineTextAlignment(.center)

                if let error = store.lastError {
                    Text(error)
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .multilineTextAlignment(.center)
                }

                HStack(spacing: 18) {
                    Button(String(localized: "Restore Purchase", comment: "Pro sheet: restore an earlier purchase")) {
                        Task { await store.restore() }
                    }
                    if isOnboarding {
                        Button(String(localized: "Continue with the free version", comment: "Pro sheet after setup: skip buying Pro")) { dismiss() }
                    }
                }
                .font(.footnote)
                .buttonStyle(.plain)
                .foregroundStyle(Color.trinoteTextSecondary)
            }
            .padding(.horizontal, 20)
            .padding(.top, 14)
            .padding(.bottom, 8)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
            .background(.bar)
        }
    }
}

private extension ProFeature {
    /// Each feature its own color, like Settings icons.
    var tileGradient: LinearGradient {
        let colors: [Color] = switch self {
        case .servers: [.blue, .cyan]
        case .intelligence: [.purple, .pink, .orange]
        case .scanning: [.teal, .cyan]
        case .themes: [.orange, .red]
        case .fonts: [.green, .teal]
        case .savedSearches: [.indigo, .blue]
        }
        return LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

/// A small "PRO" tag beside a Pro feature's control while Pro is locked.
struct ProBadge: View {
    var body: some View {
        if !ProStore.shared.isPro {
            Text("PRO", comment: "Badge on a Pro-only feature")
                .font(.caption2.weight(.bold))
                .padding(.horizontal, 5)
                .padding(.vertical, 1)
                .foregroundStyle(.white)
                .background(.tint, in: .capsule)
                .accessibilityLabel(String(localized: "Pro feature", comment: "Accessibility: badge on a Pro-only feature"))
        }
    }
}
