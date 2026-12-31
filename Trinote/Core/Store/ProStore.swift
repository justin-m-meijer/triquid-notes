import Foundation
import Observation
import StoreKit

/// What Triquid Notes Pro unlocks. The app itself stays free.
enum ProFeature: String, CaseIterable, Identifiable, Sendable {
    case servers, intelligence, scanning, themes, fonts, savedSearches

    var id: String { rawValue }

    var title: String {
        switch self {
        case .servers: String(localized: "More than one server", comment: "Pro feature")
        case .intelligence: String(localized: "Apple Intelligence", comment: "Pro feature: summaries, label suggestions, related notes")
        case .scanning: String(localized: "Document scanning", comment: "Pro feature: scan paper into a PDF")
        case .themes: String(localized: "Themes and accent colors", comment: "Pro feature")
        case .fonts: String(localized: "Fonts", comment: "Pro feature")
        case .savedSearches: String(localized: "Saved searches", comment: "Pro feature")
        }
    }

    var detail: String {
        switch self {
        case .servers: String(localized: "Connect several Trilium servers and switch between them.", comment: "Pro feature detail")
        case .intelligence: String(localized: "Summaries, label suggestions and related notes, made on your device.", comment: "Pro feature detail")
        case .scanning: String(localized: "Scan paper into a straightened PDF with searchable text.", comment: "Pro feature detail")
        case .themes: String(localized: "Color themes and accent colors for the whole app.", comment: "Pro feature detail")
        case .fonts: String(localized: "Choose the font notes and lists are set in.", comment: "Pro feature detail")
        case .savedSearches: String(localized: "Keep searches in the sidebar and run them in one tap.", comment: "Pro feature detail")
        }
    }

    var systemImage: String {
        switch self {
        case .servers: "server.rack"
        case .intelligence: "apple.intelligence"
        case .scanning: "doc.viewfinder"
        case .themes: "paintpalette"
        case .fonts: "textformat"
        case .savedSearches: "magnifyingglass"
        }
    }
}

/// Triquid Notes Pro: a one-time purchase (non-consumable, shared by iPhone, iPad and Mac). People who had the app
/// before Pro existed keep everything.
@MainActor @Observable
final class ProStore {
    static let shared = ProStore()
    static let productId = "com.justinmeijer.nl.liquidnotes.pro"

    /// First build and version that sell Pro: an original download older than either keeps Pro for free.
    /// (`AppTransaction.originalAppVersion` is the build number on iOS and the version on the Mac.)
    nonisolated static let firstProBuild = 128
    nonisolated static let firstProVersion = "1.3"

    nonisolated private static let grandfatheredKey = "pro.grandfathered"
    nonisolated private static let purchasedKey = "pro.purchased"
    /// Set once the first setup has offered Pro, so it is offered only once.
    nonisolated static let onboardingOfferedKey = "pro.onboardingOffered"
    /// Set once someone who had the app before Pro has been thanked with it.
    nonisolated private static let earlyUserThankedKey = "pro.earlyUserThanked"

    /// Pro as last known, readable from any thread (accent and font resolve outside views too). Views that must
    /// update the moment Pro unlocks read `isPro` instead.
    nonisolated static var isUnlockedCached: Bool {
        if let unlockedForTesting { return unlockedForTesting }
        return UserDefaults.standard.bool(forKey: purchasedKey) || UserDefaults.standard.bool(forKey: grandfatheredKey)
    }

    /// Tests set Pro on or off without touching the store or this device's purchase.
    nonisolated(unsafe) static var unlockedForTesting: Bool?

    private(set) var product: Product?
    private(set) var isPurchased: Bool
    private(set) var isGrandfathered: Bool
    private(set) var isPurchasing = false
    private(set) var lastError: String?
    /// Someone who had the app before Pro just got it for free: thank them once.
    private(set) var thanksEarlyUser = false

    var isPro: Bool { isPurchased || isGrandfathered }

    private var updates: Task<Void, Never>?

    private init() {
        // Last known state, so Pro features don't flicker off while StoreKit answers (or while offline).
        isPurchased = UserDefaults.standard.bool(forKey: Self.purchasedKey)
        isGrandfathered = UserDefaults.standard.bool(forKey: Self.grandfatheredKey)
    }

    /// Call once at launch: listens for purchases made elsewhere (another device, Ask to Buy, refunds).
    func start() {
        guard updates == nil else { return }
        updates = Task { [weak self] in
            for await update in Transaction.updates {
                if case .verified(let transaction) = update {
                    await transaction.finish()
                }
                await self?.refresh()
            }
        }
        Task { await refresh() }
    }

    func refresh() async {
        if product == nil {
            product = try? await Product.products(for: [Self.productId]).first
        }
        var purchased = false
        for await entitlement in Transaction.currentEntitlements {
            if case .verified(let transaction) = entitlement, transaction.productID == Self.productId,
               transaction.revocationDate == nil {
                purchased = true
            }
        }
        setPurchased(purchased)
        // Only the App Store's own record counts: TestFlight, App Review and Xcode always report "1.0", which
        // would hand everyone Pro (and leave App Review nothing to buy).
        if !isGrandfathered, case .verified(let app)? = try? await AppTransaction.shared,
           app.environment == .production, Self.predatesPro(originalAppVersion: app.originalAppVersion) {
            isGrandfathered = true
            UserDefaults.standard.set(true, forKey: Self.grandfatheredKey)
            if !isPurchased, !UserDefaults.standard.bool(forKey: Self.earlyUserThankedKey) {
                thanksEarlyUser = true
            }
        }
    }

    func purchase() async {
        lastError = nil
        if product == nil { await refresh() }
        guard let product else {
            lastError = String(localized: "The App Store isn't reachable. Try again later.", comment: "Pro purchase: product not loaded")
            return
        }
        isPurchasing = true
        defer { isPurchasing = false }
        do {
            switch try await product.purchase() {
            case .success(.verified(let transaction)):
                await transaction.finish()
                setPurchased(true)
            case .success(.unverified), .pending, .userCancelled:
                break
            @unknown default:
                break
            }
        } catch {
            lastError = error.localizedDescription
        }
    }

    func restore() async {
        lastError = nil
        do {
            try await AppStore.sync()
        } catch {
            lastError = error.localizedDescription
        }
        await refresh()
    }

    /// The thank-you was shown; it doesn't come back.
    func earlyUserThanked() {
        thanksEarlyUser = false
        UserDefaults.standard.set(true, forKey: Self.earlyUserThankedKey)
    }

    private func setPurchased(_ value: Bool) {
        isPurchased = value
        UserDefaults.standard.set(value, forKey: Self.purchasedKey)
    }

    /// Whether the first download of the app came before Pro: an older build number (iOS) or version (Mac).
    nonisolated static func predatesPro(originalAppVersion: String) -> Bool {
        let value = originalAppVersion.trimmingCharacters(in: .whitespaces)
        guard !value.isEmpty else { return false }
        if !value.contains("."), let build = Int(value) {
            return build < firstProBuild
        }
        return value.compare(firstProVersion, options: .numeric) == .orderedAscending
    }
}
