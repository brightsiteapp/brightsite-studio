import SwiftUI

/// One customer account as the admin sees it.
struct Client: Identifiable {
    enum Phase: String, CaseIterable {
        case toBuild = "To build", preview = "Preview sent", live = "Live", new = "New"
        var color: Color {
            switch self { case .toBuild: Color(hex: 0xF4583F); case .preview: Color(hex: 0xF59E0B); case .live: Color(hex: 0x22B866); case .new: Color(hex: 0x6B7680) }
        }
        var ink: Color {
            switch self { case .toBuild: Color(hex: 0xC2321C); case .preview: Color(hex: 0x97590A); case .live: Color(hex: 0x177A43); case .new: Color(hex: 0x5B656D) }
        }
        var icon: String {
            switch self { case .toBuild: "hammer.fill"; case .preview: "eye.fill"; case .live: "checkmark.circle.fill"; case .new: "sparkles" }
        }
    }
    let id: String
    var data: JSON
    let updated: Date?

    init?(_ j: JSON) {
        guard let id = j["id"] as? String else { return nil }
        self.id = id; data = j["data"] as? JSON ?? [:]
        updated = (j["updatedAt"] as? String ?? j["updated_at"] as? String).flatMap(Message.parse)
    }
    var raw: JSON { data["raw"] as? JSON ?? [:] }
    var name: String { [data["name"], data["businessName"], raw["name"]].compactMap { $0 as? String }.first { !$0.isEmpty } ?? id }
    var draft: Bool { raw["draft"] as? Bool ?? false }
    /// Same rules as the web admin.
    var phase: Phase {
        func on(_ k: String) -> Bool { data[k] as? Bool == true || (data[k] as? String).map { !$0.isEmpty } == true }
        if on("stub") { return .new }
        if on("liveUrl") || on("published") { return .live }
        return on("demoUploaded") || on("demoUrl") || on("previewSent") || on("previewUrl") ? .preview : .toBuild
    }
    var ago: String { updated.map { $0.formatted(.relative(presentation: .named)) } ?? "" }

    /// Everything the customer told us, as plain text to paste anywhere.
    static func brief(id: String, raw r: JSON) -> String {
        func s(_ k: String) -> String { r[k] as? String ?? "" }
        func line(_ label: String, _ v: String) -> String? { v.isEmpty ? nil : "\(label): \(v)" }
        func list(_ title: String, _ rows: [String]) -> String? { rows.isEmpty ? nil : "\n\(title)\n" + rows.map { "- \($0)" }.joined(separator: "\n") }
        let f = Form(raw: r, accountEmail: "")
        var out: [String?] = [
            "BUSINESS BRIEF: \(s("name").isEmpty ? id : s("name"))", line("Account ID", id), line("Build choice", s("buildChoice")), line("Business type", f.type),
            line("Owner", f.fullName.isEmpty ? "" : f.fullName + (f.showFullName ? " (show on website)" : "")), line("Owner email", f.ownerEmail),
            line("Business email", f.email), line("Phone", f.phone), line("Address", f.address), line("Existing website", f.website),
            line("Instagram", f.instagram), line("Facebook", f.facebook), line("Google reviews", f.google), line("Trustpilot", f.reviewLink),
            line("Chosen domain", s("chosenDomain")), line("Contact form", f.contactForm ? "Yes" : ""),
            list("OPENING HOURS", r["hours"] as? [String] ?? []),
        ]
        out += f.services.map { g in list("SERVICES: \(g.name)", g.items.map { [$0.name, $0.time, $0.price].filter { !$0.isEmpty }.joined(separator: " | ") }) }
        out += [
            list("OFFERS", f.offers.map { "\($0.name): \($0.value)" }),
            f.notes.isEmpty ? nil : "\nNOTES FOR DESIGNER\n\(f.notes)",
            list("REVIEWS", f.reviews.map { [$0.title, $0.text, $0.name].filter { !$0.isEmpty }.joined(separator: " — ") }),
            list("PHOTOS", [line("Logo", f.logo), line("Hero", f.hero)].compactMap { $0 } + f.gallery.enumerated().map { "Gallery \($0 + 1): \($1)" }),
        ]
        if let d = r["design"], !(d is NSNull), JSONSerialization.isValidJSONObject(d), let j = try? JSONSerialization.data(withJSONObject: d) { out.append("\nDESIGN SETTINGS\n" + String(decoding: j, as: UTF8.self)) }
        return out.compactMap { $0 }.joined(separator: "\n")
    }
}

struct LastMessage { let body: String; let date: Date; let fromCustomer: Bool }

@MainActor @Observable
final class AdminModel {
    enum Tab: Hashable { case accounts, messages, activity }
    var tab: Tab = .accounts
    var paths: [Tab: [Route]] = [:]
    var clients: [Client] = []
    var last: [String: LastMessage] = [:]
    var loaded = false
    var note = ""
    @ObservationIgnored private var seen: (NSArray, NSArray) = ([], [])

    /// Opens the customer a tapped notification was about.
    func open(_ tap: Push.Tap) async {
        guard tap.admin else { return }
        if client(tap.slug) == nil { await load() }
        paths[.accounts] = []
        tab = .accounts
        guard client(tap.slug) != nil else { return } // they've since been deleted
        try? await Task.sleep(for: .seconds(0.4)) // let the last customer's screen close first
        paths[.accounts] = [Route(id: tap.slug, section: tap.tab == "messages" ? .messages : tap.tab == "account" ? .account : .website)]
    }

    func client(_ id: String) -> Client? { clients.first { $0.id == id } }
    func waiting(_ id: String) -> Bool { last[id]?.fromCustomer ?? false }
    var waitingCount: Int { clients.filter { waiting($0.id) }.count }
    var threads: [Client] { clients.filter { last[$0.id] != nil }.sorted { last[$0.id]!.date > last[$1.id]!.date } }

    func load() async {
        do {
            async let a = API.shared.adminClients()
            async let b = API.shared.adminMessages()
            let (rows, chat) = try await (a, b)
            // Nothing new: leave the screen alone.
            if loaded, note.isEmpty, seen.0.isEqual(to: rows), seen.1.isEqual(to: chat) { return }
            seen = (rows as NSArray, chat as NSArray)
            var newest: [String: LastMessage] = [:]
            for m in chat {
                guard let id = m["business_id"] as? String, newest[id] == nil else { continue }
                newest[id] = LastMessage(body: m["body"] as? String ?? "", date: Message.parse(m["created_at"] as? String ?? "") ?? .distantPast, fromCustomer: m["sender"] as? String == "customer")
            }
            withAnimation(.bouncy) {
                clients = rows.compactMap(Client.init).sorted { ($0.updated ?? .distantPast) > ($1.updated ?? .distantPast) }
                last = newest; loaded = true; note = ""
            }
        } catch is CancellationError {
        } catch {
            guard (error as? URLError)?.code != .cancelled else { return }
            withAnimation(.bouncy) { loaded = true; note = "Couldn’t load your customers. Pull down to try again." }
        }
    }
}

struct AdminView: View {
    @State private var model = AdminModel()
    @Environment(\.scenePhase) private var phase
    var body: some View {
        TabView(selection: $model.tab) {
            Tab("Accounts", systemImage: "person.2.fill", value: AdminModel.Tab.accounts) { AdminStack(tab: .accounts) { AccountsTab() }.environment(model) }
            Tab("Messages", systemImage: "bubble.left.and.bubble.right.fill", value: AdminModel.Tab.messages) { AdminStack(tab: .messages) { ThreadsTab() }.environment(model) }
                .badge(model.waitingCount)
            Tab("Activity", systemImage: "bell.fill", value: AdminModel.Tab.activity) { AdminStack(tab: .activity) { ActivityTab() }.environment(model) }
        }
        .sensoryFeedback(.selection, trigger: model.tab)
        .task(id: phase) {
            guard phase != .background else { return }
            while !Task.isCancelled { await model.load(); try? await Task.sleep(for: .seconds(20)) }
        }
        .task { await Push.shared.ask() }
        .onChange(of: Push.shared.tap, initial: true) { _, t in
            guard let t else { return }
            Push.shared.tap = nil
            Task { await model.open(t) }
        }
        .onChange(of: Push.shared.arrived) { Task { await model.load() } }
        #if DEBUG
        .onAppear { Demo.admin = model }
        #endif
    }
}

struct Route: Hashable { let id: String; var section = ClientView.Section.website }

struct AdminStack<Root: View>: View {
    @Environment(AdminModel.self) private var model
    let tab: AdminModel.Tab
    @ViewBuilder let root: Root
    var body: some View {
        NavigationStack(path: Binding(get: { model.paths[tab] ?? [] }, set: { model.paths[tab] = $0 })) {
            root.background(Backdrop()).toolbar(.hidden, for: .navigationBar)
                .navigationDestination(for: Route.self) { r in
                    if let c = model.client(r.id) { ClientView(client: c, section: r.section).environment(model).toolbar(.hidden, for: .tabBar) }
                }
        }
    }
}

struct AdminTitle: View {
    @Environment(Store.self) private var store
    let title: String
    @State private var ask = false
    var body: some View {
        HStack(spacing: 10) {
            Text(title).font(.bright(30, .heavy)).foregroundStyle(Color.ink)
            Text("ADMIN").font(.bright(11, .heavy)).foregroundStyle(Color.brandDeep).padding(.horizontal, 9).padding(.vertical, 5).background(Color.tint, in: .capsule)
            Spacer()
            Button { ask = true } label: { Image(systemName: "rectangle.portrait.and.arrow.right").font(.system(size: 16, weight: .semibold)).foregroundStyle(Color.ink).frame(width: 44, height: 44).glass(Circle()) }
                .buttonStyle(.bouncy).accessibilityLabel("Log out")
        }
        .padding(.top, 8)
        .alert("Log out?", isPresented: $ask) { Button("Cancel", role: .cancel) {}; Button("Log out", role: .destructive) { store.api.signOut() } }
    }
}

struct AdminNote: View {
    @Environment(AdminModel.self) private var model
    let empty: String
    let isEmpty: Bool
    var body: some View {
        if !model.note.isEmpty { Text(model.note).font(.bright(14, .semibold)).foregroundStyle(Color.danger) }
        else if !model.loaded { ProgressView().frame(maxWidth: .infinity).padding(40) }
        else if isEmpty { Text(empty).font(.bright(16)).foregroundStyle(Color.soft).frame(maxWidth: .infinity).padding(40) }
    }
}

struct Initial: View {
    let name: String
    let color: Color
    var body: some View {
        Text(name.prefix(1).uppercased()).font(.bright(18, .heavy)).foregroundStyle(.white).frame(width: 46, height: 46).background(color.gradient, in: .circle).accessibilityHidden(true)
    }
}

struct PhaseLabel: View {
    let client: Client
    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(client.phase.color).frame(width: 7, height: 7)
            Text(client.phase.rawValue).foregroundStyle(client.phase.ink).fontWeight(.bold)
            if client.draft { Text("· Draft") }
            if !client.ago.isEmpty { Text("· \(client.ago)").lineLimit(1) }
        }.font(.bright(13)).foregroundStyle(Color.soft)
    }
}

struct AccountsTab: View {
    @Environment(AdminModel.self) private var model
    @State private var filter: Client.Phase?
    @State private var search = ""
    @FocusState private var searching: Bool
    private var shown: [Client] {
        let q = search.trimmingCharacters(in: .whitespaces)
        return model.clients.filter { (filter == nil || $0.phase == filter) && (q.isEmpty || $0.name.localizedCaseInsensitiveContains(q) || $0.id.localizedCaseInsensitiveContains(q)) }
    }
    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                AdminTitle(title: "Accounts")
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass").foregroundStyle(Color.soft)
                    TextField("Search customers", text: $search).font(.bright(17)).focused($searching).autocorrectionDisabled().textInputAutocapitalization(.never)
                    if !search.isEmpty { Button { search = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Color.soft.opacity(0.6)).frame(width: 44, height: 44) }.accessibilityLabel("Clear search") }
                }.padding(.leading, 16).padding(.trailing, 4).frame(minHeight: 50).background(.white, in: .rect(cornerRadius: 16, style: .continuous)).shadow(color: .ink.opacity(0.05), radius: 8, y: 3)
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        pill("All", nil, model.clients.count)
                        ForEach(Client.Phase.allCases, id: \.self) { p in pill(p.rawValue, p, model.clients.filter { $0.phase == p }.count) }
                    }.padding(.vertical, 2)
                }.scrollIndicators(.hidden).scrollClipDisabled()
                AdminNote(empty: "No accounts found", isEmpty: shown.isEmpty)
                ForEach(shown) { c in
                    NavigationLink(value: Route(id: c.id)) {
                        HStack(spacing: 14) {
                            Initial(name: c.name, color: c.phase.color)
                            VStack(alignment: .leading, spacing: 4) { Text(c.name).font(.bright(17, .bold)).foregroundStyle(Color.ink).lineLimit(1); PhaseLabel(client: c) }
                            Spacer(minLength: 0)
                            if model.waiting(c.id) { Image(systemName: "bubble.left.fill").foregroundStyle(Color.brand).symbolEffect(.bounce, value: model.last[c.id]?.date).accessibilityLabel("Waiting for a reply") }
                            Image(systemName: "chevron.right").font(.system(size: 12, weight: .bold)).foregroundStyle(Color.soft.opacity(0.4))
                        }.card(14)
                    }.buttonStyle(.bouncy).transition(.scale(scale: 0.9).combined(with: .opacity))
                }
            }.padding(.horizontal, 20).padding(.bottom, 30)
        }
        .scrollDismissesKeyboard(.immediately).refreshable { await model.load() }
        .animation(.bouncy, value: filter).animation(.bouncy, value: search)
        .sensoryFeedback(.selection, trigger: filter)
    }
    private func pill(_ title: String, _ value: Client.Phase?, _ count: Int) -> some View {
        let on = filter == value
        return Button { filter = value } label: {
            HStack(spacing: 6) {
                if let value { Circle().fill(on ? .white : value.color).frame(width: 7, height: 7) }
                Text(title); Text("\(count)").opacity(0.7).contentTransition(.numericText(value: Double(count)))
            }
            .font(.bright(14, .bold)).foregroundStyle(on ? .white : Color.ink).padding(.horizontal, 14).frame(minHeight: 40)
            .background(on ? AnyShapeStyle(Color.brand.gradient) : AnyShapeStyle(.white), in: .capsule)
        }.buttonStyle(.bouncy).accessibilityAddTraits(on ? .isSelected : [])
    }
}

struct ThreadsTab: View {
    @Environment(AdminModel.self) private var model
    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                AdminTitle(title: "Messages")
                AdminNote(empty: "No messages yet", isEmpty: model.threads.isEmpty)
                ForEach(model.threads) { c in
                    let m = model.last[c.id]!, waiting = model.waiting(c.id)
                    NavigationLink(value: Route(id: c.id, section: .messages)) {
                        HStack(spacing: 14) {
                            Initial(name: c.name, color: waiting ? .brand : Color(hex: 0x9AA5AE))
                            VStack(alignment: .leading, spacing: 4) {
                                HStack { Text(c.name).font(.bright(17, .bold)).foregroundStyle(Color.ink).lineLimit(1); Spacer(); Text(m.date.formatted(.relative(presentation: .named, unitsStyle: .abbreviated))).font(.bright(12)).foregroundStyle(Color.soft) }
                                Text((m.fromCustomer ? "" : "You: ") + (m.body.hasPrefix("http") && !m.body.contains(" ") ? "Photo or link" : m.body)).font(.bright(15, waiting ? .semibold : .medium)).foregroundStyle(waiting ? Color.ink : Color.soft).lineLimit(1)
                            }
                            if waiting { Circle().fill(Color.brand).frame(width: 10, height: 10).accessibilityLabel("Waiting for a reply") }
                        }.card(14)
                    }.buttonStyle(.bouncy)
                }
            }.padding(.horizontal, 20).padding(.bottom, 30)
        }.refreshable { await model.load() }
    }
}

struct ActivityTab: View {
    @Environment(AdminModel.self) private var model
    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                AdminTitle(title: "Activity")
                if Push.shared.status == .off || Push.shared.status == .blocked { NotificationsRow(detail: "New clients, messages and payments").card(16) }
                AdminNote(empty: "Nothing yet", isEmpty: model.clients.isEmpty)
                ForEach(model.clients.prefix(40)) { c in
                    NavigationLink(value: Route(id: c.id)) {
                        HStack(spacing: 14) {
                            Image(systemName: c.phase.icon).font(.system(size: 17, weight: .semibold)).foregroundStyle(c.phase.ink).frame(width: 44, height: 44).background(c.phase.color.opacity(0.13), in: .rect(cornerRadius: 14, style: .continuous))
                            VStack(alignment: .leading, spacing: 4) { Text(c.name).font(.bright(16, .bold)).foregroundStyle(Color.ink).lineLimit(1); PhaseLabel(client: c) }
                            Spacer(minLength: 0)
                        }.card(14)
                    }.buttonStyle(.bouncy)
                }
            }.padding(.horizontal, 20).padding(.bottom, 30)
        }.refreshable { await model.load() }
    }
}

// MARK: one customer

struct ClientView: View {
    enum Section: String, CaseIterable { case website = "Website", messages = "Messages", account = "Account" }
    @Environment(AdminModel.self) private var model
    @Environment(\.scenePhase) private var phase
    @State private var store: Store
    @State private var section: Section
    @Namespace private var tabs
    let client: Client

    init(client: Client, section: Section) {
        self.client = client
        _store = State(initialValue: Store(client: client.id, data: client.data))
        _section = State(initialValue: section)
    }

    var body: some View {
        // The same three tabs as the web dashboard.
        VStack(spacing: 12) {
            HStack(spacing: 0) {
                ForEach(Section.allCases, id: \.self) { t in
                    Button { withAnimation(.bouncy) { section = t } } label: {
                        HStack(spacing: 6) {
                            Text(t.rawValue).font(.bright(15, .bold))
                            if t == .messages, store.messages.last?.mine == false { Circle().fill(Color.brand).frame(width: 8, height: 8).accessibilityLabel("Waiting for a reply") }
                        }
                        .foregroundStyle(section == t ? Color.ink : Color.soft).frame(maxWidth: .infinity, minHeight: 44)
                        .background { if section == t { Capsule().fill(.white).shadow(color: .ink.opacity(0.1), radius: 6, y: 2).matchedGeometryEffect(id: "tab", in: tabs) } }.contentShape(.capsule)
                    }.buttonStyle(.bouncy).accessibilityAddTraits(section == t ? .isSelected : [])
                }
            }.padding(4).background(Color.ink.opacity(0.07), in: .capsule).padding(.horizontal, 20).padding(.top, 4)
            switch section {
            case .website: SiteStage().transition(.blurReplace)
            case .messages: MessagesTab().transition(.blurReplace)
            case .account: ClientAccount(client: client).transition(.blurReplace)
            }
        }
        .environment(store).background(Backdrop())
        .navigationTitle(store.form.name.isEmpty ? client.name : store.form.name).navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { ShareLink(item: Client.brief(id: client.id, raw: store.raw)) { Image(systemName: "square.and.arrow.up").foregroundStyle(Color.brandDeep) }.accessibilityLabel("Share business brief") } }
        .sensoryFeedback(.selection, trigger: section)
        .task { await store.checkLive() }
        .task(id: section) {
            while !Task.isCancelled { await store.loadMessages(); try? await Task.sleep(for: .seconds(section == .messages ? 4 : 20)) }
        }
        .onChange(of: phase) { _, now in if now == .background { save() } }
        .onDisappear { save() }
    }

    /// Edits wait a moment before saving, so finish them when the screen closes.
    private func save() {
        let store = store, model = model
        Task {
            do { try await store.save(); await model.load() } catch { model.note = "Your last changes to \(client.name) didn’t save. Open it and try again." }
        }
    }
}

struct ClientAccount: View {
    enum Ask: String { case email = "Change login email", password = "Set password", domain = "Connect a domain" }
    enum Sure { case reset, cancel, delete }
    @Environment(Store.self) private var store
    @Environment(AdminModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let client: Client
    @State private var info: JSON?
    @State private var ask: Ask?
    @State private var sure: Sure?
    @State private var text = ""
    @State private var busy = false
    @State private var alert: String?

    private var login: JSON { info?["login"] as? JSON ?? [:] }
    private var plan: JSON? { info?["subscription"] as? JSON }
    private var loginEmail: String { login["email"] as? String ?? "" }
    private var domain: String {
        let d = [store.record["customDomain"], store.record["domain"]].compactMap { $0 as? String }.first { !$0.isEmpty } ?? ""
        return d.localizedCaseInsensitiveContains("brightsite.app") ? "" : d
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                box("Login email", info == nil ? "Loading…" : loginEmail.isEmpty ? "No login" : loginEmail,
                    (login["lastSignIn"] as? String).flatMap(Message.parse).map { "Last signed in \($0.formatted(.relative(presentation: .named)))" } ?? "") {
                    if !loginEmail.isEmpty {
                        action("Change email", "envelope.fill") { start(.email) }
                        action("Set password", "key.fill") { start(.password) }
                        action("Email a reset link", "paperplane.fill") { sure = .reset }
                    }
                }
                box("Contact", store.form.fullName.isEmpty ? "No name yet" : store.form.fullName, [store.form.phone.isEmpty ? "No phone number" : store.form.phone, store.form.email].filter { !$0.isEmpty }.joined(separator: "\n")) {
                    if let u = URL(string: "tel:" + store.form.phone.filter { $0.isNumber || $0 == "+" }), store.form.phone.contains(where: \.isNumber) { Link(destination: u) { label("Call", "phone.fill") }.buttonStyle(Bouncy(scale: 0.97)) }
                }
                box("Domain", domain.isEmpty ? "No domain yet" : domain, domain.isEmpty ? "Connect one they already own" : store.record["domainConnected"] as? Bool == true ? "Connected" : "Waiting for nameservers") {
                    action(domain.isEmpty ? "Add domain" : "Change domain", "globe") { start(.domain) }
                }
                box("Plan", planTitle, planText) {
                    if let plan, plan["error"] == nil, plan["status"] as? String != "canceled" {
                        if plan["cancelAtPeriodEnd"] as? Bool == true { action("Keep plan", "arrow.uturn.backward") { run { try await call(["action": "cancel-plan", "undo": true]); await load(); return "Their plan will carry on." } } }
                        else { action("Cancel at end of period", "xmark.circle.fill", .danger) { sure = .cancel } }
                    }
                }
                VStack { action("Delete account", "trash.fill", .danger) { sure = .delete } }.card(16)
            }.padding(.horizontal, 20).padding(.top, 6).padding(.bottom, 30)
        }
        .overlay { if busy { ProgressView().controlSize(.large).padding(28).glass(RoundedRectangle(cornerRadius: 24)) } }
        .disabled(busy)
        .task { await load() }.refreshable { await load() }
        .alert(ask?.rawValue ?? "", isPresented: Binding(get: { ask != nil }, set: { if !$0 { ask = nil } }), presenting: ask) { a in
            switch a {
            case .email: TextField("New login email", text: $text).keyboardType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled()
            case .password: SecureField("At least 8 characters", text: $text).textContentType(.newPassword)
            case .domain: TextField("e.g. willowbeauty.co.uk", text: $text).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
            }
            Button("Cancel", role: .cancel) {}
            Button("Save") { submit(a) }
        }
        .alert(sureTitle, isPresented: Binding(get: { sure != nil }, set: { if !$0 { sure = nil } }), presenting: sure) { s in
            Button("Go back", role: .cancel) {}
            switch s {
            case .reset: Button("Send") { run { let r = try await call(["action": "send-reset"]); return "Reset link sent to \(r["email"] as? String ?? loginEmail)." } }
            case .cancel: Button("Cancel plan", role: .destructive) { run { try await call(["action": "cancel-plan"]); await load(); return "Their plan ends at the end of this period." } }
            case .delete: Button("Delete", role: .destructive) { delete() }
            }
        } message: { s in
            switch s {
            case .reset: Text("This emails \(loginEmail) a link to reset their password.")
            case .cancel: Text("Their website goes offline when the billing period ends.")
            case .delete: Text("This permanently removes \(client.name): their login, messages and website record. It also cancels any subscription and takes their website offline. This can’t be undone.")
            }
        }
        .alert(alert ?? "", isPresented: Binding(get: { alert != nil }, set: { if !$0 { alert = nil } })) { Button("OK") {} }
    }

    private var sureTitle: String { switch sure { case .reset: "Send reset link?"; case .cancel: "Cancel plan?"; case .delete: "Delete account?"; case nil: "" } }
    private var planTitle: String {
        guard let info else { return "Loading…" }
        guard let p = info["subscription"] as? JSON, p["error"] == nil else { return store.paying ? "Paid" : "No plan yet" }
        let money = (p["amount"] as? NSNumber).map { "£" + String(format: "%.2f", $0.doubleValue / 100) } ?? ""
        return money + ((p["interval"] as? String).map { " / \($0)" } ?? "") + " · " + (p["status"] as? String ?? "").capitalized
    }
    private var planText: String {
        guard let plan else { return "" }
        let end = (plan["renews"] as? String).flatMap(Message.parse).map { "\(plan["cancelAtPeriodEnd"] as? Bool == true ? "Ends" : "Renews") \($0.formatted(.dateTime.day().month(.wide).year()))" }
        return [end, plan["card"] as? String].compactMap { $0 }.joined(separator: "\n")
    }

    private func box(_ title: String, _ value: String, _ detail: String, @ViewBuilder _ actions: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.bright(13)).foregroundStyle(Color.soft)
            Text(value).font(.bright(18, .bold)).foregroundStyle(Color.ink).contentTransition(.opacity).textSelection(.enabled)
            if !detail.isEmpty { Text(detail).font(.bright(14)).foregroundStyle(Color.soft).textSelection(.enabled) }
            actions()
        }.card(16)
    }
    private func label(_ title: String, _ icon: String, _ color: Color = .brandDeep) -> some View {
        HStack(spacing: 12) { Image(systemName: icon).frame(width: 24); Text(title); Spacer() }.font(.bright(15, .bold)).foregroundStyle(color).frame(minHeight: 44).contentShape(.rect)
    }
    private func action(_ title: String, _ icon: String, _ color: Color = .brandDeep, _ tap: @escaping () -> Void) -> some View {
        Button(action: tap) { label(title, icon, color) }.buttonStyle(Bouncy(scale: 0.97))
    }

    private func start(_ a: Ask) { text = ""; ask = a }
    @discardableResult private func call(_ j: JSON) async throws -> JSON { try await store.api.admin(j.merging(["slug": client.id]) { a, _ in a }) }
    private func load() async {
        do { let j = try await call(["action": "account-info"]); withAnimation(.smooth) { info = j } }
        catch is CancellationError {} catch { if (error as? URLError)?.code != .cancelled { alert = "Couldn’t load their login and plan. Pull down to try again." } }
    }
    private func run(_ work: @escaping () async throws -> String) {
        busy = true
        Task { defer { busy = false }; do { alert = try await work() } catch { alert = error.localizedDescription } }
    }
    private func submit(_ a: Ask) {
        let v = text.trimmingCharacters(in: .whitespacesAndNewlines)
        switch a {
        case .email:
            guard v.contains("@") else { alert = "Enter a valid email address."; return }
            run { try await call(["action": "update-login", "email": v]); await load(); return "Login email changed." }
        case .password:
            guard text.count >= 8 else { alert = "Use at least 8 characters for the password."; return }
            let p = text; text = ""
            run { try await call(["action": "update-login", "password": p]); return "Password set. Let them know." }
        case .domain:
            run {
                let r = try await call(["domain": v])
                store.record["customDomain"] = v.lowercased().replacingOccurrences(of: #"^https?://|^www\.|/.*$"#, with: "", options: .regularExpression).replacingOccurrences(of: #"^www\."#, with: "", options: .regularExpression)
                store.record["domainConnected"] = r["connected"] as? Bool ?? false
                if r["connected"] as? Bool == true { return "Connected. The website loads on this domain within a few minutes." }
                return "Almost there. Where they bought the domain, set the nameservers to:\n\((r["nameservers"] as? [String] ?? []).joined(separator: "\n"))\nIt connects by itself after that."
            }
        }
    }
    private func delete() {
        busy = true
        Task {
            defer { busy = false }
            do {
                _ = try await call(["action": "delete-account"])
                store.deleted = true
                dismiss(); await model.load()
            } catch { alert = error.localizedDescription }
        }
    }
}
