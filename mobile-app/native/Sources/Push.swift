import SwiftUI
import UserNotifications

/// Notifications: asking for permission, telling the server which phone this is, and opening the right place on a tap.
@MainActor @Observable
final class Push {
    static let shared = Push()
    enum Status { case unknown, off, blocked, on }
    struct Tap: Equatable { let slug: String; let tab: String; let admin: Bool }

    private(set) var status = Status.unknown
    /// Set when a notification is tapped, and cleared by the screen that opens it.
    var tap: Tap?
    /// Goes up when one arrives while the app is open, so the screen can fetch what's new.
    private(set) var arrived = 0
    /// The chat on screen, so its messages don't also drop down as a banner.
    @ObservationIgnored var chatOpen: String?
    @ObservationIgnored private var token: String?
    @ObservationIgnored private var sentTo: String?

    func check() async {
        guard !Demo.active else { return }
        let s = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        withAnimation(.bouncy) { status = s == .notDetermined ? .off : s == .denied ? .blocked : .on }
        if status == .on { UIApplication.shared.registerForRemoteNotifications(); await tellServer() }
    }

    /// Shows Apple's question the first time. After a no, only the Settings app can change it.
    func ask() async {
        guard !Demo.active else { return }
        await check()
        guard status == .off else { return }
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
        await check()
    }

    func turnOn() async {
        await check()
        if status == .off { await ask() }
        else if let u = URL(string: UIApplication.openNotificationSettingsURLString) { await UIApplication.shared.open(u) }
    }

    func got(_ data: Data) {
        token = data.map { String(format: "%02x", $0) }.joined()
        Task { await tellServer() }
    }

    private func tellServer() async {
        guard let token, let user = API.shared.session?.userID, sentTo != user else { return }
        sentTo = user
        do { _ = try await API.shared.admin(["action": "register-phone", "token": token, "app": Bundle.main.bundleIdentifier ?? ""]) }
        catch { sentTo = nil } // tried again next time the app opens
    }

    /// Logging out stops this phone getting that account's alerts, even with no signal.
    func signedOut() -> JSON? {
        sentTo = nil; tap = nil; chatOpen = nil
        guard !Demo.active else { return nil }
        UIApplication.shared.unregisterForRemoteNotifications()
        clear()
        defer { token = nil }
        return token.map { ["action": "forget-phone", "token": $0] }
    }

    func clear() {
        guard !Demo.active else { return }
        let c = UNUserNotificationCenter.current()
        c.removeAllDeliveredNotifications()
        c.setBadgeCount(0)
    }

    nonisolated static func read(_ info: [AnyHashable: Any]) -> Tap? {
        let tab = info["tab"] as? String ?? "website"
        if let s = info["adminSlug"] as? String { return Tap(slug: s, tab: tab, admin: true) }
        return (info["slug"] as? String).map { Tap(slug: $0, tab: tab, admin: false) }
    }

    /// Whether to show a banner while the app is open.
    func show(_ t: Tap?) -> Bool {
        arrived += 1
        return !(t?.tab == "messages" && t?.slug == chatOpen)
    }
}

extension View {
    /// Notes whose chat is showing. Screens can appear, vanish and come back while sliding in, so it's set on each.
    func chatOnScreen(_ slug: String, _ showing: Bool) -> some View {
        func set(_ on: Bool) { if on { Push.shared.chatOpen = slug } else if Push.shared.chatOpen == slug { Push.shared.chatOpen = nil } }
        return onAppear { set(showing) }.onChange(of: showing) { _, now in set(now) }.onDisappear { set(false) }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ app: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        if !Demo.active { UNUserNotificationCenter.current().delegate = self }
        return true
    }
    func application(_ app: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken token: Data) { Push.shared.got(token) }
    func application(_ app: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) { print("Notifications:", error.localizedDescription) }

    nonisolated func userNotificationCenter(_ c: UNUserNotificationCenter, willPresent n: UNNotification, withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void) {
        let t = Push.read(n.request.content.userInfo)
        Task { @MainActor in done(Push.shared.show(t) ? [.banner, .list, .sound] : []) }
    }
    nonisolated func userNotificationCenter(_ c: UNUserNotificationCenter, didReceive r: UNNotificationResponse, withCompletionHandler done: @escaping () -> Void) {
        let t = Push.read(r.notification.request.content.userInfo)
        Task { @MainActor in Push.shared.tap = t; done() }
    }
}

/// The on/off line, shown in Account and in the admin area until it's on.
struct NotificationsRow: View {
    @Environment(\.scenePhase) private var phase
    let detail: String
    private var push: Push { .shared }
    var body: some View {
        Button { Task { await push.turnOn() } } label: {
            HStack(spacing: 14) {
                Image(systemName: push.status == .on ? "bell.fill" : "bell.slash.fill").foregroundStyle(Color.brand).frame(width: 26)
                    .contentTransition(.symbolEffect(.replace)).symbolEffect(.bounce, value: push.status == .on)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Notifications").font(.bright(16, .bold)).foregroundStyle(Color.ink)
                    Text(push.status == .on ? "On" : detail).font(.bright(13)).foregroundStyle(Color.soft).multilineTextAlignment(.leading)
                }
                Spacer()
                if push.status == .on { Image(systemName: "chevron.right").font(.system(size: 12, weight: .bold)).foregroundStyle(Color.soft.opacity(0.4)) }
                else { Text("Turn on").font(.bright(14, .bold)).foregroundStyle(.white).padding(.horizontal, 14).frame(minHeight: 34).background(Color.brand.gradient, in: .capsule) }
            }.frame(minHeight: 56).contentShape(.rect)
        }.buttonStyle(Bouncy(scale: 0.97)).accessibilityElement(children: .combine)
        .task(id: phase) { if phase == .active { await push.check() } }
    }
}
