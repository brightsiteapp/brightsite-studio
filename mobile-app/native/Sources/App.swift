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
                    if now == .background, store.saveState != .saving, store.screen == .home, store.needsSending { Task { try? await store.save() } }
                }
        }
    }
}

struct RootView: View {
    @Environment(Store.self) private var store
    var body: some View {
        ZStack {
            Backdrop()
            switch store.screen {
            case .loading: Splash().transition(.scale(scale: 1.3).combined(with: .opacity))
            case .login: LoginView().transition(.blurReplace)
            case .name: NameView().transition(.blurReplace)
            case .choose: ChooseView().transition(.blurReplace)
            case .home: HomeView().transition(.blurReplace)
            case .admin: AdminView().transition(.blurReplace)
            case .failed(let text): Problem(text: text).transition(.blurReplace)
            }
        }
        .task { if !Demo.active { await store.start() } }
    }
}

struct Splash: View {
    @State private var on = false
    var body: some View {
        Image("Logo").resizable().scaledToFit().frame(width: 220)
            .scaleEffect(on ? 1 : 0.7).opacity(on ? 1 : 0)
            .onAppear { withAnimation(.bouncy(duration: 0.7, extraBounce: 0.15)) { on = true } }
            .accessibilityLabel("BrightSite")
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
