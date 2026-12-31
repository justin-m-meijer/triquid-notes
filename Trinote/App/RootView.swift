import SwiftUI

struct RootView: View {
    @Environment(AppState.self) private var appState
    /// This launch started with no saved server: the first setup ends with the Pro offer.
    @State private var isFirstSetup = false
    @State private var offersPro = false
    /// The Pro sheet as shown after the first setup ("Not Now"); a debug launch can show the plain one.
    @State private var debugProIsOnboarding = true
    @State private var debugShowsThanks = false

    var body: some View {
        Group {
            if appState.isLoading {
                LaunchView()
            } else if appState.isAuthenticated {
                MainShellView()
            } else {
                LoginView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemBackground))
        .animation(.easeInOut(duration: 0.3), value: appState.isAuthenticated)
        .animation(.easeInOut(duration: 0.3), value: appState.isLoading)
        .onChange(of: appState.isAuthenticated) { _, authenticated in
            if authenticated {
                appState.shareImport.onAuthenticated()
                offerProAfterFirstSetup()
            }
        }
        .sheet(isPresented: $offersPro) { ProView(isOnboarding: debugProIsOnboarding) }
        // Once, for people who had the app before Pro: it's theirs, free.
        .sheet(isPresented: Binding(
            get: { ProStore.shared.thanksEarlyUser && appState.isAuthenticated && !offersPro },
            set: { if !$0 { ProStore.shared.earlyUserThanked() } }
        )) {
            ProView(isEarlyUserThanks: true)
        }
        .sheet(isPresented: $debugShowsThanks) { ProView(isEarlyUserThanks: true) }
        .onChange(of: appState.isLoading) { _, loading in
            if !loading {
                isFirstSetup = !appState.isAuthenticated
                    && ((try? PersistenceManager.shared.fetchServerProfiles()) ?? []).isEmpty
                appState.shareImport.checkForPendingPayload()
                #if DEBUG
                Task { await debugLoginIfAsked() }
                // `-TrinoteDebugShowPro onboarding|settings`: the Pro sheet at launch, for screenshots.
                if let mode = UserDefaults.standard.string(forKey: "TrinoteDebugShowPro") {
                    if mode == "thanks" {
                        debugShowsThanks = true
                    } else {
                        debugProIsOnboarding = mode == "onboarding"
                        offersPro = true
                    }
                }
                #endif
            }
        }
    }

    /// Once, after the first setup (a server signed in or the notebook on this device started): Pro, or carry on
    /// free. Someone who had the app before Pro, reinstalling, has it already and isn't asked.
    private func offerProAfterFirstSetup() {
        guard isFirstSetup, !UserDefaults.standard.bool(forKey: ProStore.onboardingOfferedKey) else { return }
        isFirstSetup = false
        Task {
            await ProStore.shared.refresh()
            guard !ProStore.shared.isPro else { return }
            UserDefaults.standard.set(true, forKey: ProStore.onboardingOfferedKey)
            // Let the main screen settle in first.
            try? await Task.sleep(for: .milliseconds(600))
            offersPro = true
        }
    }

    #if DEBUG
    /// `-TrinoteDebugLoginURL http://127.0.0.1:37999 -TrinoteDebugLoginPassword … [-TrinoteDebugLoginName Home]`:
    /// sign in to a local test server at launch, for simulators whose display can't take input
    /// (the unfolded Duo) and for screenshots. Debug builds only; skipped when already on that server.
    private func debugLoginIfAsked() async {
        let defaults = UserDefaults.standard
        guard let url = defaults.string(forKey: "TrinoteDebugLoginURL"),
              let password = defaults.string(forKey: "TrinoteDebugLoginPassword") else { return }
        let target = ServerProfile(name: url, baseURL: url).normalizedBaseURL
        if appState.activeProfile?.normalizedBaseURL == target { return }
        let viewModel = AuthViewModel()
        viewModel.serverURL = url
        viewModel.password = password
        viewModel.serverName = defaults.string(forKey: "TrinoteDebugLoginName") ?? ""
        await viewModel.login(appState: appState)
    }
    #endif
}
