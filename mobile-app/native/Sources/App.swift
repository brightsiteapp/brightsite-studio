import SwiftUI

@main
struct BrightSiteApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var store = Store()
    @Environment(\.scenePhase) private var phase
    var body: some Scene {
        WindowGroup {
            RootView().environment(store).tint(.brand).preferredColorScheme(.light)
                #if DEBUG
                .task { await Demo.run(store) }
                #endif
                .onChange(of: phase) { _, now in
                    if now == .active { Push.shared.clear(); Task { await Push.shared.check(); await store.refresh() } }
                    if now == .background { Task { await store.finishSaving() } }
                }
        }
    }
}

struct RootView: View {
    @Environment(Store.self) private var store
    @State private var flashed = false
    var body: some View {
        ZStack {
            Backdrop()
            switch store.screen {
            case .loading: Color.clear
            case .login: LoginView().transition(.blurReplace)
            case .name: NameView().transition(.blurReplace)
            case .choose: ChooseView().transition(.blurReplace)
            case .home: HomeView().transition(.blurReplace)
            case .admin: AdminView().transition(.blurReplace)
            case .failed(let text): Problem(text: text).transition(.blurReplace)
            }
            // Stays until the flash has played and we know which screen comes next.
            if store.screen == .loading || !flashed { Splash { withAnimation(.smooth(duration: 0.25)) { flashed = true } }.transition(.opacity).zIndex(1) }
        }
        .task { if !Demo.active { await store.start() } }
    }
}

/// Matches the launch screen exactly, then light flashes off the dot on the i. It keeps glowing softly if loading takes a while.
struct Splash: View {
    var done: () -> Void = {}
    @State private var glow = 0.0
    private static let width: CGFloat = 240, k = width / 515 // the logo is drawn 515 wide, with its dot at (400, 8)
    var body: some View {
        ZStack {
            Color.brand.ignoresSafeArea()
            Image("LaunchLogo").overlay(alignment: .topLeading) { dot.position(x: 400 * Self.k, y: 8 * Self.k) }
                .frame(maxWidth: .infinity, maxHeight: .infinity).ignoresSafeArea() // centred on the whole screen, as the launch screen is
        }
        .accessibilityElement().accessibilityLabel("BrightSite")
        .task {
            try? await Task.sleep(for: .seconds(0.12))
            withAnimation(.easeOut(duration: 0.1)) { glow = 1 }
            try? await Task.sleep(for: .seconds(0.18))
            withAnimation(.easeInOut(duration: 0.24)) { glow = 0 }
            try? await Task.sleep(for: .seconds(0.16))
            guard !Task.isCancelled else { return }
            done()
            withAnimation(.easeInOut(duration: 0.9).repeatForever().delay(0.4)) { glow = 0.6 } // only seen when loading is slow
        }
    }
    private var dot: some View {
        ZStack {
            Circle().fill(RadialGradient(colors: [.white.opacity(0.7), .white.opacity(0.32), .white.opacity(0.13), .white.opacity(0.04), .white.opacity(0)], center: .center, startRadius: 2, endRadius: 44)).frame(width: 88, height: 88)
            Circle().fill(.white).frame(width: 18 * Self.k, height: 18 * Self.k).shadow(color: .white, radius: 4).shadow(color: .white, radius: 10)
        }.scaleEffect(0.7 + 0.3 * glow).opacity(glow)
    }
}

struct Problem: View {
    @Environment(Store.self) private var store
    let text: String
    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "wifi.exclamationmark").font(.system(size: 44)).foregroundStyle(Color.brand)
            Text(text).font(.bright(17)).multilineTextAlignment(.center).foregroundStyle(Color.ink)
            BigButton(title: "Try again", icon: "arrow.clockwise") { withAnimation(.bouncy) { store.screen = .loading }; Task { await store.start() } }
            Button("Log out") { store.api.signOut() }.font(.bright(15, .semibold)).foregroundStyle(Color.danger)
        }.padding(32)
    }
}
