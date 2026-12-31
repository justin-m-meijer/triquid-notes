import SwiftUI
import UIKit

/// The PIN / Face ID app lock. Its screen lives in a window of its own above everything the app presents (sheets,
/// popovers, menus, full-screen editors), so nothing that was open when the app locked stays visible or usable over
/// it. What's underneath stays in place, unsaved editor work included.
@Observable
@MainActor
final class AppLock {
    static let shared = AppLock()

    private(set) var isLocked = false
    var pinErrorMessage: String?
    /// After biometric fails or the user cancels, show the PIN keypad until the next time the app lock engages.
    var preferPinKeypadVisible = false
    private var biometricInProgress = false
    /// Set when the lock engages with biometrics on; the one automatic attempt runs once the scene is active
    /// (the lock engages in the background, where Face ID fails at once and would skip straight to the PIN).
    private var biometricAutoAttemptPending = false
    @ObservationIgnored private var window: UIWindow?

    var isPinEnabled: Bool { UserDefaults.standard.bool(forKey: "appPinEnabled") }
    var isBiometricEnabled: Bool { UserDefaults.standard.bool(forKey: "appBiometricEnabled") }
    var pinLength: Int { (UserDefaults.standard.object(forKey: AppPinLength.storageKey) as? Int) ?? AppPinLength.default }
    /// Face ID can lock the app on its own, without an app PIN.
    var isEnabled: Bool { isPinEnabled || isBiometricEnabled }

    var biometryKind: BiometricKind { BiometricAuthenticator.availability().kind }
    private var biometricHardwareAvailable: Bool { BiometricAuthenticator.availability().available }

    /// Without a PIN there is no keypad to fall back to; the system sheet offers the device passcode.
    var showsBiometricPlaceholder: Bool {
        guard isBiometricEnabled else { return false }
        if !isPinEnabled { return true }
        return biometricHardwareAvailable && !preferPinKeypadVisible
    }

    /// Locks the app when a lock is set up.
    func engage(sceneIsActive: Bool) {
        guard isEnabled else { return }
        let offerBiometricFirst = isBiometricEnabled && biometricHardwareAvailable
        preferPinKeypadVisible = !offerBiometricFirst
        biometricAutoAttemptPending = offerBiometricFirst
        pinErrorMessage = nil
        isLocked = true
        dismissKeyboard()
        showWindow()
        // Cold launch can engage after the scene is already active, so no `.active` change follows.
        if sceneIsActive {
            runPendingBiometricAutoAttempt()
        }
    }

    /// On becoming active: makes sure the lock screen is up (the scene may not have existed when the lock engaged)
    /// and runs the one automatic Face ID attempt.
    func sceneBecameActive() {
        if isLocked {
            showWindow()
        }
        runPendingBiometricAutoAttempt()
    }

    private func runPendingBiometricAutoAttempt() {
        guard biometricAutoAttemptPending, isLocked else { return }
        biometricAutoAttemptPending = false
        Task { await attemptBiometricUnlock(isUserInitiated: false) }
    }

    func attemptBiometricUnlock(isUserInitiated: Bool) async {
        guard isBiometricEnabled, isLocked else { return }
        let (_, available, _) = BiometricAuthenticator.availability()
        if !available, isPinEnabled {
            preferPinKeypadVisible = true
            return
        }
        if !isUserInitiated && preferPinKeypadVisible { return }
        guard !biometricInProgress else { return }

        biometricInProgress = true
        defer { biometricInProgress = false }

        let reason = String(localized: "Unlock Triquid Notes", comment: "Lock screen biometric prompt")
        // Without a PIN the device passcode is the fallback; with one, the sheet's button leads to the PIN.
        let result = await BiometricAuthenticator.authenticate(
            localizedReason: reason,
            allowsPasscodeFallback: !isPinEnabled,
            fallbackTitle: isPinEnabled ? String(localized: "Enter PIN", comment: "Lock screen title") : nil
        )
        if case .success = result {
            unlock()
        } else if case .failure(let error) = result,
                  !isUserInitiated,
                  [.systemCancel, .appCancel, .notInteractive].contains(error.code),
                  UIApplication.shared.applicationState != .active {
            // Leaving the app interrupted the scan (not a failed scan or Cancel): try again on return.
            biometricAutoAttemptPending = true
        } else if isPinEnabled {
            showPinKeypad()
        }
    }

    func verify(pin: String) async -> PinEntryResult {
        let match = (try? await KeychainManager.shared.verifyAppPin(pin)) ?? false
        guard match else {
            pinErrorMessage = String(localized: "Incorrect PIN", comment: "PIN entry: wrong PIN")
            return .rejected
        }
        unlock()
        return .done
    }

    func showPinKeypad() {
        withAnimation(.easeOut(duration: 0.2)) {
            preferPinKeypadVisible = true
        }
    }

    private func unlock() {
        isLocked = false
        preferPinKeypadVisible = false
        hideWindow()
    }

    // MARK: Window

    private func showWindow() {
        guard let scene = Self.windowScene() else { return }
        if window == nil || window?.windowScene !== scene {
            window?.isHidden = true
            let lockWindow = UIWindow(windowScene: scene)
            // Above alerts too: everything the app shows sits underneath.
            lockWindow.windowLevel = .alert + 1
            let host = UIHostingController(rootView: AppLockScreen(lock: self))
            host.view.backgroundColor = UIColor(Color.trinoteGround)
            lockWindow.rootViewController = host
            window = lockWindow
        }
        window?.alpha = 1
        window?.makeKeyAndVisible()
    }

    private func hideWindow() {
        guard let lockWindow = window else { return }
        window = nil
        UIView.animate(withDuration: 0.25) {
            lockWindow.alpha = 0
        } completion: { _ in
            lockWindow.isHidden = true
            // Back to the app's own window, so its keyboard shortcuts and focus work again.
            lockWindow.windowScene?.windows
                .first { $0 !== lockWindow && !$0.isHidden && $0.windowLevel == .normal }?
                .makeKey()
        }
    }

    private static func windowScene() -> UIWindowScene? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
    }

    /// The note editor keeps first responder while the app is in the background, so iOS would bring its keyboard
    /// back over the lock screen on return.
    private func dismissKeyboard() {
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            for window in windowScene.windows where window !== self.window {
                window.endEditing(true)
            }
        }
    }
}

/// What the lock window shows: Face ID's waiting screen or the PIN keypad.
private struct AppLockScreen: View {
    let lock: AppLock

    @AppStorage("appearanceMode") private var appearanceMode: String = AppearanceMode.device.rawValue
    @AppStorage("colorTheme") private var colorTheme: String = ColorTheme.default.rawValue
    @AppStorage(AppAccent.storageKey) private var appAccent: String = ""
    @AppStorage(AppFont.storageKey) private var appFontRaw: String = AppFont.default.rawValue

    var body: some View {
        // A window of its own gets none of the app's environment.
        let font = AppFont.effective(appFontRaw)
        Group {
            if lock.showsBiometricPlaceholder {
                biometricPlaceholder
            } else {
                PinEntryView(
                    title: String(localized: "Enter PIN", comment: "Lock screen title"),
                    subtitle: String(localized: "Triquid Notes is locked", comment: "Lock screen subtitle above the PIN keypad"),
                    errorMessage: Binding(get: { lock.pinErrorMessage }, set: { lock.pinErrorMessage = $0 }),
                    pinLength: lock.pinLength,
                    biometricKind: lock.isBiometricEnabled ? lock.biometryKind : .none,
                    onBiometric: { Task { await lock.attemptBiometricUnlock(isUserInitiated: true) } },
                    onComplete: { pin in await lock.verify(pin: pin) }
                )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.trinoteGround)
        .preferredColorScheme(AppearanceMode(rawValue: appearanceMode)?.colorScheme)
        .tint(AppAccent.resolve(stored: appAccent, legacyTheme: colorTheme).color)
        .environment(\.appFont, font)
        .fontDesign(font.bodyDesign)
        .foregroundStyle(Color.appText)
    }

    private var biometricPlaceholder: some View {
        VStack(spacing: 0) {
            Spacer()

            VStack(spacing: 14) {
                LaunchAppMark(size: 72)
                    .shadow(color: .black.opacity(0.12), radius: 8, y: 3)

                Text(String(localized: "Triquid Notes Is Locked", comment: "Lock screen title while Face ID or Touch ID runs"))
                    .font(.title2.weight(.semibold))

                Label(
                    String(localized: "Confirm to unlock", comment: "Hint while system Face ID or Touch ID sheet is shown"),
                    systemImage: lock.biometryKind.symbolName
                )
                .font(.subheadline)
                .foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)
            .padding(.horizontal, 32)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(String(localized: "Locked. Confirm your identity to unlock.", comment: "VoiceOver lock placeholder"))

            // Cancelled with no PIN to fall back to: let the person try again.
            if !lock.isPinEnabled {
                Button {
                    Task { await lock.attemptBiometricUnlock(isUserInitiated: true) }
                } label: {
                    Label(lock.biometryKind.localizedUseButtonTitle, systemImage: lock.biometryKind.symbolName)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.trinoteOnAccent)
                        .padding(.horizontal, 6)
                }
                .buttonStyle(.glassProminent)
                .controlSize(.large)
                // Not disabled while the scan runs (that dimmed it to near-invisible on the lock
                // screen); the unlock call already ignores taps during a scan.
                .padding(.top, 28)
            }

            Spacer()

            // Way out if the system sheet was dismissed without a result.
            Button(String(localized: "Enter PIN", comment: "Lock screen title")) {
                lock.showPinKeypad()
            }
            .font(.body.weight(.medium))
            .padding(.bottom, 32)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { PinEntryBackground() }
    }
}
