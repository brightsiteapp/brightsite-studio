import SwiftUI
import Charts

struct AccountTab: View {
    @Environment(Store.self) private var store
    @Environment(\.openURL) private var openURL
    @State private var renews = ""
    @State private var password = ""
    @State private var askPassword = false
    @State private var askLogout = false
    @State private var askDelete = false
    @State private var busy = false
    @State private var alert: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Account").font(.bright(30, .heavy)).foregroundStyle(Color.ink).padding(.top, 8)
                VStack(alignment: .leading, spacing: 0) {
                    info("Plan", store.paying ? "Active\(renews)" : "Not started", "creditcard.fill"); Divider()
                    info("Web address", store.liveURL.map { ($0.host() ?? "") + ($0.path() == "/" ? "" : $0.path()) } ?? "Not set up yet", "globe"); Divider()
                    info("Login email", store.email, "envelope.fill")
                }.card(16)
                NotificationsRow(detail: "Hear when your website is ready or Tom replies").card(16)
                VStack(alignment: .leading, spacing: 0) {
                    row("Open web dashboard", "safari.fill") { dashboard() }; Divider()
                    row("Change password", "lock.fill") { password = ""; askPassword = true }
                }.card(16)
                VStack(alignment: .leading, spacing: 0) {
                    row("Email us", "envelope.fill") { openURL(URL(string: "mailto:tom@brightsite.app")!) }; Divider()
                    row("Privacy policy", "hand.raised.fill") { openURL(URL(string: "https://brightsite.app/terms.html#privacy")!) }; Divider()
                    row("Terms", "doc.text.fill") { openURL(URL(string: "https://brightsite.app/terms.html")!) }
                }.card(16)
                VStack(alignment: .leading, spacing: 0) {
                    row("Log out", "rectangle.portrait.and.arrow.right") { askLogout = true }; Divider()
                    row("Delete account", "trash.fill", color: .danger) { askDelete = true }
                }.card(16)
            }.padding(.horizontal, 20).padding(.bottom, 30)
        }
        .overlay { if busy { ProgressView().controlSize(.large).padding(28).glass(RoundedRectangle(cornerRadius: 24)) } }
        .disabled(busy)
        .task { await loadPlan() }
        .alert("New password", isPresented: $askPassword) {
            SecureField("At least 8 characters", text: $password).textContentType(.newPassword)
            Button("Cancel", role: .cancel) {}
            Button("Save") { changePassword() }
        }
        .alert("Log out?", isPresented: $askLogout) {
            Button("Cancel", role: .cancel) {}
            Button("Log out", role: .destructive) { store.api.signOut() }
        } message: { Text("Your website and details stay saved to your account.") }
        .alert("Delete your account?", isPresented: $askDelete) {
            Button("Cancel", role: .cancel) {}
            Button("Delete", role: .destructive) { deleteAccount() }
        } message: { Text("This permanently deletes your account, your website and your messages, cancels your plan and takes your site offline. This can’t be undone.") }
        .alert(alert ?? "", isPresented: Binding(get: { alert != nil }, set: { if !$0 { alert = nil } })) { Button("OK") {} }
    }

    private func info(_ title: String, _ value: String, _ icon: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon).foregroundStyle(Color.brand).frame(width: 26)
            VStack(alignment: .leading, spacing: 2) { Text(title).font(.bright(13)).foregroundStyle(Color.soft); Text(value).font(.bright(16, .bold)).foregroundStyle(Color.ink).lineLimit(2) }
        }.padding(.vertical, 11).accessibilityElement(children: .combine)
    }
    private func row(_ title: String, _ icon: String, color: Color = .ink, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: icon).foregroundStyle(color == .ink ? .brand : color).frame(width: 26)
                Text(title).font(.bright(16, .bold)).foregroundStyle(color); Spacer()
                Image(systemName: "chevron.right").font(.system(size: 12, weight: .bold)).foregroundStyle(Color.soft.opacity(0.4))
            }.frame(minHeight: 50).contentShape(.rect)
        }.buttonStyle(Bouncy(scale: 0.97))
    }

    private func loadPlan() async {
        guard store.paying, let j = try? await store.api.admin(["action": "my-subscription", "slug": store.slug]), let s = j["subscription"] as? JSON, let r = s["renews"] as? String, let d = Message.parse(r) else { return }
        renews = " · \(s["cancelAtPeriodEnd"] as? Bool == true ? "Ends" : "Renews") \(d.formatted(.dateTime.day().month(.wide).year()))"
    }
    private func dashboard() {
        busy = true
        Task {
            defer { busy = false }
            let link = (try? await store.api.admin(["action": "web-login-link"]))?["url"] as? String
            openURL(URL(string: link ?? "") ?? URL(string: "https://brightsite.app/account/login.html")!)
        }
    }
    private func changePassword() {
        guard password.count >= 8 else { alert = "Use at least 8 characters for your password."; return }
        busy = true
        Task { defer { busy = false; password = "" }; do { try await store.api.changePassword(password); alert = "Password changed" } catch { alert = error.localizedDescription } }
    }
    private func deleteAccount() {
        busy = true
        Task { defer { busy = false }; do { _ = try await store.api.admin(["action": "delete-my-account"]); store.api.signOut() } catch { alert = "Couldn’t delete your account. Please try again, or email tom@brightsite.app." } }
    }
}

struct DayStat: Identifiable, Equatable { let id: Int; let date: Date; let views: Int; let visitors: Int }

struct StatsSheet: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var range = "7"
    @State private var days: [DayStat] = []
    @State private var pages: [(String, Int)] = []
    @State private var actions: [(String, String, Int)] = []
    @State private var devices: [(String, String, Int)] = []
    @State private var state = "loading"
    @State private var grown = false
    private var visitors: Int { days.map(\.visitors).reduce(0, +) }
    private var views: Int { days.map(\.views).reduce(0, +) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Picker("Period", selection: $range) { Text("7 days").tag("7"); Text("30 days").tag("30"); Text("90 days").tag("90"); Text("All").tag("all") }.pickerStyle(.segmented)
                    HStack(spacing: 12) { number("Visitors", visitors); number("Page views", views) }
                    if state == "failed" { Text("Couldn’t load your visitors. Pull down to try again.").font(.bright(15)).foregroundStyle(Color.danger) }
                    Chart(days) { d in
                        BarMark(x: .value("Day", d.date, unit: .day), y: .value("Visitors", grown ? d.visitors : 0)).foregroundStyle(Color.brand.gradient).cornerRadius(5)
                    }
                    .chartYScale(domain: 0...max(4, days.map(\.visitors).max() ?? 0)).frame(height: 210).card(16)
                    .overlay { if state == "ready" && visitors == 0 { Text("No visitors yet").font(.bright(15, .semibold)).foregroundStyle(Color.soft) } }
                    if !devices.isEmpty { list("Mobile or desktop") { ForEach(devices, id: \.0) { d in line(d.0, d.1, d.2, share: Double(d.2) / Double(max(1, devices.map(\.2).reduce(0, +)))) } } }
                    if !actions.isEmpty { list("What visitors did") { ForEach(actions, id: \.0) { a in line(a.0, a.1, a.2) } } }
                    if !pages.isEmpty { list("Most viewed pages") { ForEach(pages, id: \.0) { p in line(p.0 == "/" ? "Home" : p.0, "doc.fill", p.1) } } }
                }.padding(20)
            }
            .background(Backdrop()).navigationTitle("Analytics").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .task(id: range) { await load() }.refreshable { await load() }
            .sensoryFeedback(.selection, trigger: range)
        }
    }
    private func number(_ title: String, _ n: Int) -> some View {
        VStack(alignment: .leading, spacing: 2) { Text("\(n)").font(.bright(34, .heavy)).foregroundStyle(Color.ink).contentTransition(.numericText(value: Double(n))); Text(title).font(.bright(14)).foregroundStyle(Color.soft) }.card(16).accessibilityElement(children: .combine)
    }
    private func list(_ title: String, @ViewBuilder _ rows: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 12) { Text(title).font(.bright(17, .bold)).foregroundStyle(Color.ink); rows() }.card(16)
    }
    private func line(_ title: String, _ icon: String, _ n: Int, share: Double? = nil) -> some View {
        HStack { Image(systemName: icon).foregroundStyle(Color.brand).frame(width: 24); Text(title).lineLimit(1); Spacer(); if let share { Text(share, format: .percent.precision(.fractionLength(0))).foregroundStyle(Color.soft) }; Text("\(n)").fontWeight(.bold) }.font(.bright(15)).foregroundStyle(Color.ink)
    }
    private func load() async {
        do {
            let rows = try await store.api.stats(store.slug, days: range)
            func n(_ v: Any?) -> Int { (v as? NSNumber)?.intValue ?? 0 }
            var paths: [String: Int] = [:], clicks: [String: Int] = [:], kinds: [String: Int] = [:], forms = 0
            let parsed: [DayStat] = rows.enumerated().compactMap { i, r in
                for (k, v) in r["pages"] as? JSON ?? [:] { paths[k, default: 0] += n((v as? JSON)?["views"] ?? v) }
                for (k, v) in r["clicks"] as? JSON ?? [:] { clicks[k, default: 0] += n(v) }
                for (k, v) in r["devices"] as? JSON ?? [:] { kinds[k, default: 0] += n(v) }
                forms += n(r["forms"])
                guard let s = (r["date"] ?? r["day"]) as? String, let d = try? Date(s.prefix(10) + "T12:00:00Z", strategy: .iso8601) else { return nil }
                return DayStat(id: i, date: d, views: n(r["views"]), visitors: n(r["visitors"]))
            }
            let names = [("phone", "Called you", "phone.fill"), ("whatsapp", "Opened WhatsApp", "message.fill"), ("email", "Emailed you", "envelope.fill"), ("directions", "Got directions", "map.fill"), ("social", "Opened your socials", "heart.fill")]
            grown = false
            withAnimation(.pop) {
                days = parsed; state = "ready"
                pages = paths.sorted { $0.value > $1.value }.prefix(5).map { ($0.key, $0.value) }
                devices = kinds.isEmpty ? [] : [("Mobile", "iphone", kinds["mobile"] ?? 0), ("Desktop", "desktopcomputer", kinds["desktop"] ?? 0)]
                actions = names.compactMap { k in (clicks[k.0] ?? 0) > 0 ? (k.1, k.2, clicks[k.0]!) : nil } + (forms > 0 ? [("Sent your contact form", "paperplane.fill", forms)] : [])
            }
            withAnimation(.bouncy(duration: 0.8)) { grown = true }
        } catch is CancellationError {} catch { if (error as? URLError)?.code != .cancelled { state = "failed" } }
    }
}
