import SwiftUI
import UIKit

struct Message: Identifiable, Equatable {
    var id: String
    var mine: Bool
    var body: String
    var date: Date
    var pending = false

    init(id: String, mine: Bool, body: String, date: Date, pending: Bool = false) {
        self.id = id; self.mine = mine; self.body = body; self.date = date; self.pending = pending
    }
    init?(_ j: JSON, me: String = "customer") {
        guard let body = j["body"] as? String else { return nil }
        let raw = j["created_at"] as? String ?? ""
        self.init(id: j["id"] as? String ?? (j["id"] as? NSNumber)?.stringValue ?? UUID().uuidString,
                  mine: j["sender"] as? String == me, body: body, date: Self.parse(raw) ?? .now)
    }
    static func parse(_ s: String) -> Date? {
        if let d = try? Date(s, strategy: .iso8601.time(includingFractionalSeconds: true)) { return d }
        return try? Date(s, strategy: .iso8601)
    }
    var imageURL: URL? {
        body.range(of: #"^https?://\S+\.(jpe?g|png|webp|gif|heic)(\?\S*)?$"#, options: [.regularExpression, .caseInsensitive]) != nil ? URL(string: body) : nil
    }
    /// The welcome is always shown at the top, so copies saved in the chat are hidden.
    var isWelcome: Bool { (body.hasPrefix("Hey ") && body.contains("welcome to BrightSite")) || body.hasPrefix("Welcome to BrightSite! 👋") }
}

struct Day: Equatable { var day: String; var open: Bool; var from: String; var to: String }
struct ServiceItem: Identifiable, Equatable { var id = UUID(); var name = ""; var time = ""; var price = "" }
struct ServiceGroup: Identifiable, Equatable { var id = UUID(); var name = ""; var items: [ServiceItem] = [] }
struct Offer: Identifiable, Equatable { var id = UUID(); var name = ""; var value = "" }
struct Review: Identifiable, Equatable { var id = UUID(); var title = ""; var text = ""; var name = "" }

enum Step: String, CaseIterable, Identifiable {
    case business, details, hours, prices, media, extras, reviews
    var id: String { rawValue }
    var number: Int { Self.allCases.firstIndex(of: self)! + 1 }
    var title: String {
        switch self {
        case .business: "Business information"
        case .details: "Business details"
        case .hours: "Opening hours"
        case .prices: "Services & prices"
        case .media: "Photos & logo"
        case .extras: "Offers & extras"
        case .reviews: "Reviews"
        }
    }
    var hint: String {
        switch self {
        case .business: "Tell us the essentials. Anything you leave blank simply won’t appear on your website."
        case .details: "Add whichever ways customers should contact you. Leave anything blank to skip it."
        case .hours: "Switch off days you’re closed. Times can be changed later."
        case .prices: "Add a category (e.g. Massages), then the services in it with their prices. Not sure yet? Just press Next."
        case .media: "Add your logo and any photos you want to use. No photos yet? Just press Next and add them later."
        case .extras: "Add any offers, rewards or gift cards you want on your website. Leave it blank to skip."
        case .reviews: "Add customer reviews for your website. Each one is optional."
        }
    }
    var icon: String {
        switch self {
        case .business: "briefcase.fill"
        case .details: "phone.fill"
        case .hours: "clock.fill"
        case .prices: "tag.fill"
        case .media: "photo.fill"
        case .extras: "gift.fill"
        case .reviews: "star.fill"
        }
    }
}

/// Everything the customer can fill in. Field names match what the website saves.
struct Form: Equatable {
    static let types = ["Hair & Beauty", "Aesthetics", "Fitness", "Pets", "Health & Wellness", "Home & Garden", "Food & Drink", "Automotive", "Trades", "Professional Services", "Creative"]
    static let maxPhotos = 20

    var fullName = "", showFullName = false, ownerEmail = "", sameEmail = true
    var name = "", type = ""
    var email = "", phone = "", address = "", instagram = "", facebook = "", google = "", website = ""
    var hours = Form.defaultHours, hoursEdited = false
    var services: [ServiceGroup] = []
    var logo = "", hero = "", gallery: [String] = []
    var offers: [Offer] = [], contactForm = false, notes = ""
    var reviews: [Review] = [], reviewLink = ""

    static var defaultHours: [Day] {
        ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"].enumerated().map {
            Day(day: $1, open: $0 < 5, from: $0 < 5 ? "9:00am" : "", to: $0 < 5 ? "6:00pm" : "")
        }
    }

    init() {}
    init(raw: JSON, accountEmail: String) {
        func s(_ k: String) -> String { raw[k] as? String ?? "" }
        fullName = s("fullName"); showFullName = raw["fullNameDisplay"] as? Bool ?? false
        ownerEmail = s("ownerEmail").isEmpty ? accountEmail : s("ownerEmail")
        sameEmail = raw["sameEmail"] as? Bool ?? true
        name = raw["namePlaceholder"] as? Bool == true ? "" : s("name"); type = s("tagline")
        email = s("email"); phone = s("phone"); address = s("address")
        instagram = s("instagram"); facebook = s("facebook"); website = s("website")
        google = s("googleLink").isEmpty && s("reviewSource") == "Google" ? s("reviewLink") : s("googleLink")
        reviewLink = s("trustpilotLink").isEmpty && s("reviewSource") == "Trustpilot" ? s("reviewLink") : s("trustpilotLink")
        if let h = raw["hoursStructured"] as? [JSON], h.count == 7 {
            hours = h.map { Day(day: $0["day"] as? String ?? "", open: $0["open"] as? Bool ?? false, from: $0["from"] as? String ?? "", to: $0["to"] as? String ?? "") }
        }
        hoursEdited = raw["hoursEdited"] as? Bool ?? false
        services = (raw["serviceGroups"] as? [JSON] ?? []).map { g in
            ServiceGroup(name: g["name"] as? String ?? "Services", items: (g["items"] as? [[Any]] ?? []).map { row in
                func at(_ i: Int) -> String { row.indices.contains(i) ? (row[i] as? String ?? "") : "" }
                return ServiceItem(name: at(0), time: at(2), price: at(1))
            })
        }
        logo = s("logoImage"); hero = s("heroImage"); gallery = raw["gallery"] as? [String] ?? []
        offers = (raw["offers"] as? [JSON] ?? []).map { Offer(name: $0["name"] as? String ?? "", value: $0["value"] as? String ?? "") }
        contactForm = raw["contactForm"] as? Bool ?? false
        let old = s("notes")
        notes = s("designerNotes").isEmpty && !old.hasPrefix("Build choice:") ? old : s("designerNotes")
        reviews = (raw["reviewItems"] as? [JSON] ?? []).map { Review(title: $0["title"] as? String ?? "", text: $0["description"] as? String ?? "", name: $0["name"] as? String ?? "") }
    }

    /// Written over the top of what's already saved, so anything this app doesn't know about is kept.
    func write(into raw: inout JSON) {
        func t(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }
        if !t(name).isEmpty { raw["name"] = t(name); raw["namePlaceholder"] = false }
        raw["tagline"] = type
        raw["fullName"] = t(fullName); raw["fullNameDisplay"] = showFullName
        raw["ownerEmail"] = t(ownerEmail); raw["sameEmail"] = sameEmail
        raw["email"] = t(email); raw["phone"] = t(phone); raw["address"] = t(address)
        raw["instagram"] = t(instagram); raw["facebook"] = t(facebook); raw["website"] = t(website)
        raw["googleLink"] = t(google); raw["trustpilotLink"] = t(reviewLink)
        raw["reviewLink"] = t(reviewLink).isEmpty ? t(google) : t(reviewLink)
        raw["reviewSource"] = !t(reviewLink).isEmpty ? "Trustpilot" as Any : !t(google).isEmpty ? "Google" as Any : NSNull()
        raw["hoursStructured"] = hours.map { ["day": $0.day, "open": $0.open, "from": $0.from, "to": $0.to] as JSON }
        raw["hours"] = hours.map { "\($0.day): " + ($0.open ? "\($0.from.isEmpty ? "?" : $0.from)–\($0.to.isEmpty ? "?" : $0.to)" : "Closed") }
        raw["hoursEdited"] = hoursEdited
        raw["serviceGroups"] = services.map { ["name": $0.name, "items": $0.items.map { [$0.name, $0.price, $0.time] }] as JSON }
        raw["logoImage"] = logo.isEmpty ? NSNull() as Any : logo
        raw["heroImage"] = hero.isEmpty ? NSNull() as Any : hero
        raw["gallery"] = gallery
        raw["offers"] = offers.map { ["name": $0.name, "value": $0.value] }
        raw["contactForm"] = contactForm; raw["designerNotes"] = t(notes)
        raw["reviewItems"] = reviews.map { ["title": $0.title, "description": $0.text, "name": $0.name] }
        raw["reviewQuotes"] = reviews.map { [$0.title, $0.text, $0.name].filter { !$0.isEmpty }.joined(separator: " — ") }
    }
}

struct StrengthItem { let points: Int; let done: Bool; let step: Step; let tip: String }

enum Stage: String {
    case todo, building, ready, live, offline
    var label: String {
        switch self {
        case .todo: "Add your info"
        case .building: "Being built"
        case .ready: "Preview ready"
        case .live: "Live"
        case .offline: "Offline"
        }
    }
    var color: Color {
        switch self {
        case .todo: Color(hex: 0xF4583F)
        case .building: Color(hex: 0xF59E0B)
        case .ready: Color(hex: 0x3B82F6)
        case .live: Color(hex: 0x22B866)
        case .offline: Color(hex: 0x8A949C)
        }
    }
    var ink: Color {
        switch self {
        case .todo: Color(hex: 0xC2321C)
        case .building: Color(hex: 0x97590A)
        case .ready: Color(hex: 0x2563EB)
        case .live: Color(hex: 0x177A43)
        case .offline: Color(hex: 0x5B656D)
        }
    }
    /// Live is seen every day, so it stays still.
    var pulses: Bool { self != .live && self != .offline }
}

enum SaveState: Equatable { case idle, saving, saved, failed }

@MainActor @Observable
final class Store {
    enum Screen: Equatable { case loading, login, failed(String), name, choose, home, admin }
    enum Tab: Hashable { case website, messages, account }

    let api = API.shared
    var screen: Screen = .loading
    var tab: Tab = .website
    var slug = ""
    var record: JSON = [:]
    var form = Form() { didSet { if form != oldValue, !hydrating { scheduleSave() } } }
    var done: Set<Step> = []
    var live = false
    var saveState: SaveState = .idle { didSet { if saveState == .saved { saves += 1 } } }
    /// Finished saves, so each one can be shown even when it's too quick to see happening.
    private(set) var saves = 0
    var messages: [Message] = []
    var unread = false
    var builderStep: Step?
    var sentCelebration = false
    var email: String { api.session?.email ?? "" }

    @ObservationIgnored private var hydrating = false
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var writing: Task<Void, Error>?

    /// True when the admin is looking at a customer's account: saves and messages go through the admin tools.
    let isClient: Bool
    @ObservationIgnored var deleted = false
    @ObservationIgnored private var original: JSON = [:]
    @ObservationIgnored private var loaded: JSON = [:]
    /// How many times the screens were refilled, so the checks can tell nothing redraws for no reason.
    @ObservationIgnored private(set) var fills = 0

    init() { isClient = false; api.onSignedOut = { [weak self] in self?.reset() } }
    init(client id: String, data: JSON) { isClient = true; slug = id; screen = .home; hydrate(data) }

    // MARK: where the website has got to (same rules as the web dashboard)

    var raw: JSON { record["raw"] as? JSON ?? [:] }
    private func url(_ k: String) -> URL? {
        guard let s = record[k] as? String, !s.isEmpty else { return nil }
        return URL(string: s.hasPrefix("http") ? s : "https://\(s)")
    }
    var liveURL: URL? { url("customDomain") ?? url("domain") ?? url("liveUrl") }
    var previewURL: URL? { (live ? liveURL : nil) ?? url("demoUrl") ?? url("previewUrl") ?? url("liveUrl") }
    var paying: Bool { record["planActive"] as? Bool ?? false }
    var sent: Bool { raw["sentToDesigner"] as? Bool == true || raw["draft"] as? Bool == false }
    var needsSending: Bool { previewURL == nil && !sent }
    var allDone: Bool { done.count == Step.allCases.count }
    var stage: Stage {
        if live { return .live }
        if previewURL == nil { return needsSending ? .todo : .building }
        return paying ? .offline : .ready
    }
    var needsChoice: Bool { raw["buildChoice"] == nil && !sent && raw["draft"] == nil && previewURL == nil && !live }
    var firstName: String {
        let first = form.fullName.trimmingCharacters(in: .whitespaces).split(separator: " ").first.map(String.init)
        return first ?? (form.name.isEmpty ? "there" : form.name)
    }
    var welcome: String {
        let next = previewURL != nil ? "Your website is ready to look at. You’ll find it in the Website tab. Have a good look round and tell me if you’d like anything changed, big or small."
            : sent ? "Thanks for sending everything over. I’m working on it now and I’ll email you when there’s something to look at. If I get stuck on anything, I’ll ask you here.\n\nThought of something else, or got an idea? Just drop me a message."
            : "To get started, pop over to the Website tab and tell me a bit about your business. Don’t worry if you haven’t got everything to hand, just add what you can. The more I know, the better I can make it.\n\nAny questions, just message me here."
        return "Hey \(firstName), welcome to BrightSite! I’m Tom and I’ll be designing your website.\n\n\(next)"
    }

    // MARK: website strength: what is really filled in, adding up to 100

    var strengthItems: [StrengthItem] {
        func has(_ s: String) -> Bool { !s.trimmingCharacters(in: .whitespaces).isEmpty }
        let f = form
        return [
            .init(points: 15, done: f.services.contains { !$0.items.isEmpty }, step: .prices, tip: "Add your services"),
            .init(points: 10, done: has(f.logo), step: .media, tip: "Add your logo"),
            .init(points: 10, done: f.gallery.count >= 3, step: .media, tip: "Add 3 photos to your gallery"),
            .init(points: 10, done: !f.reviews.isEmpty || has(f.reviewLink), step: .reviews, tip: "Add a customer review"),
            .init(points: 10, done: has(f.phone), step: .details, tip: "Add your phone number"),
            .init(points: 10, done: has(f.address), step: .details, tip: "Add your address"),
            .init(points: 10, done: has(f.instagram) || has(f.facebook) || has(f.google), step: .details, tip: "Add a social or Google link"),
            .init(points: 5, done: has(f.hero), step: .media, tip: "Add a main photo"),
            .init(points: 5, done: has(f.type), step: .business, tip: "Choose your business type"),
            .init(points: 5, done: f.hoursEdited || done.contains(.hours), step: .hours, tip: "Check your opening hours"),
            .init(points: 5, done: has(f.email), step: .details, tip: "Add your business email"),
            .init(points: 5, done: has(f.name), step: .business, tip: "Add your business name"),
        ]
    }
    var strength: Int { strengthItems.filter(\.done).map(\.points).reduce(0, +) }
    var nextTip: StrengthItem? { strengthItems.first { !$0.done } }

    // MARK: loading

    func start() async {
        guard api.session != nil else { go(.login); return }
        if ["brightsiteapp@gmail.com", "admin@brightsite.app"].contains(email.lowercased()) {
            go(.admin); return
        }
        do {
            guard let row = try await api.loadBusiness() else { go(.name); return }
            slug = row.id
            hydrate(row.data)
            go(needsChoice ? .choose : .home)
            tab = needsSending ? .website : (previewURL != nil ? .website : .messages)
            await checkLive()
            await loadMessages()
        } catch let e as APIError where e.status == 401 {
            if api.session != nil { api.signOut() } else { go(.login) }
        } catch {
            go(.failed("We couldn’t load your account. Check your connection and try again."))
        }
    }

    private func go(_ s: Screen) { withAnimation(.bouncy(duration: 0.55)) { screen = s } }

    private func hydrate(_ data: JSON) {
        hydrating = true
        loaded = data; fills += 1
        record = data
        // Nothing different: leave the form alone. Otherwise lists keep their identities, so a pop-up open on one still saves to it.
        var new = Form(raw: raw, accountEmail: isClient ? "" : email), a = JSON(), b = JSON()
        new.write(into: &a); form.write(into: &b)
        if !(a as NSDictionary).isEqual(to: b) || form.ownerEmail.isEmpty {
            for i in new.services.indices where i < form.services.count { new.services[i].id = form.services[i].id }
            for i in new.offers.indices where i < form.offers.count { new.offers[i].id = form.offers[i].id }
            for i in new.reviews.indices where i < form.reviews.count { new.reviews[i].id = form.reviews[i].id }
            form = new
        }
        let clicked = raw["sectionDoneClicked"] as? [String: Bool] ?? [:]
        done = Set(Step.allCases.filter { clicked[$0.rawValue] == true })
        live = data["published"] as? Bool ?? false
        if isClient { original = written() }
        hydrating = false
    }

    /// Picks up a new preview, payment or change made on the website while the app was closed.
    func refresh() async {
        guard screen == .home, builderStep == nil, saveState != .saving, saveTask == nil else { return }
        // The last changes never reached the server: send them again rather than loading over them.
        if saveState == .failed { try? await save(); return }
        if let row = try? await api.loadBusiness(), saveTask == nil, saveState != .saving, saveState != .failed, builderStep == nil, !(row.data as NSDictionary).isEqual(to: loaded) {
            withAnimation(.smooth) { hydrate(row.data) }
        }
        await checkLive()
        await loadMessages()
    }

    /// Edits wait a moment before saving. Leaving the app mustn't cut that short.
    func finishSaving() async {
        guard saveTask != nil || saveState == .failed else { return }
        let id = UIApplication.shared.beginBackgroundTask()
        try? await save()
        UIApplication.shared.endBackgroundTask(id)
    }

    /// The admin's copy of a customer, after something changed elsewhere, such as an upload on the website.
    func update(from data: JSON) {
        guard isClient, saveTask == nil, saveState != .saving, saveState != .failed, !(data as NSDictionary).isEqual(to: loaded) else { return }
        withAnimation(.smooth) { hydrate(data) }
    }

    func checkLive() async {
        let st = await api.siteStatus(slug)
        guard let isLive = st["live"] as? Bool else { return }
        // Sites hosted elsewhere keep the status that was saved for them.
        if st["hasSite"] as? Bool != true, live, let u = record["liveUrl"] as? String, !u.contains("sites.brightsite.app") { return }
        if let u = st["url"] as? String, record["liveUrl"] as? String != u { record["liveUrl"] = u }
        if isLive != live { withAnimation(.bouncy) { live = isLive } }
    }

    // MARK: saving

    private func scheduleSave() {
        guard !slug.isEmpty else { return }
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.4))
            guard !Task.isCancelled, let self else { return }
            self.saveTask = nil
            try? await self.save()
        }
    }

    private func written() -> JSON {
        var out: JSON = [:]
        form.write(into: &out)
        out["sectionDoneClicked"] = Dictionary(uniqueKeysWithValues: Step.allCases.map { ($0.rawValue, done.contains($0)) })
        return out
    }

    /// Sends only what the admin changed, so anything the customer edits meanwhile isn't overwritten.
    private func saveAsAdmin() async throws {
        guard !deleted else { return }
        let now = written()
        let changed = now.filter { k, v in original[k].map { !([k: $0] as NSDictionary).isEqual(to: [k: v]) } ?? true }
        guard !changed.isEmpty else { return }
        withAnimation(.snappy) { saveState = .saving }
        let j = try await api.admin(["action": "save-raw", "slug": slug, "raw": changed])
        original = now
        if let data = j["data"] as? JSON { record = data }
        withAnimation(.snappy) { saveState = .saved }
    }

    /// Saves run one after another. Each starts from what's on the server now, so nothing set elsewhere is lost.
    func save(_ change: @escaping (inout JSON) -> Void = { _ in }) async throws {
        saveTask?.cancel(); saveTask = nil
        let previous = writing
        let task = Task { @MainActor in
            _ = try? await previous?.value
            if isClient { try await saveAsAdmin(); return }
            withAnimation(.snappy) { saveState = .saving }
            var latest = (try await api.loadBusiness())?.data ?? record
            let before = latest["raw"] as? JSON ?? [:]
            var raw = before
            form.write(into: &raw)
            raw["sectionDoneClicked"] = Dictionary(uniqueKeysWithValues: Step.allCases.map { ($0.rawValue, done.contains($0)) })
            change(&raw)
            latest["raw"] = raw
            if live { latest["needsPublish"] = true }
            let name = raw["name"] as? String ?? latest["name"] as? String ?? ""
            record = try await api.saveBusiness(id: slug, name: name, record: latest)
            loaded = record
            tellTom(before: before)
        }
        writing = task
        do {
            try await task.value
            if !isClient { withAnimation(.snappy) { saveState = .saved } }
        } catch {
            withAnimation(.snappy) { saveState = .failed }
            throw error
        }
    }

    /// Tom hears when details change after they were sent. The server ignores repeats while someone is still editing.
    private func tellTom(before: JSON) {
        guard before["sentToDesigner"] as? Bool == true || before["draft"] as? Bool == false else { return }
        var a = JSON(), b = JSON()
        Form(raw: before, accountEmail: email).write(into: &a); form.write(into: &b)
        guard !(a as NSDictionary).isEqual(to: b) else { return }
        let slug = slug
        Task { _ = try? await api.admin(["action": "notify-admin", "kind": "details", "slug": slug]) }
    }

    /// Opens what a tapped notification was about.
    func open(_ tap: Push.Tap) async {
        guard screen == .home, !tap.admin else { return }
        builderStep = nil
        withAnimation(.bouncy) { tab = tap.tab == "messages" ? .messages : tap.tab == "account" ? .account : .website }
        await refresh()
    }

    func createBusiness(name: String) async throws {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let folded = name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .init(identifier: "en_GB")).lowercased()
        var base = folded.replacingOccurrences(of: "[^a-z0-9]+", with: "-", options: .regularExpression).trimmingCharacters(in: .init(charactersIn: "-"))
        if base.isEmpty { base = "business" }
        base = String(base.prefix(50))
        for attempt in 1...6 {
            let id = attempt == 1 ? base : "\(base)-\(attempt)"
            do {
                let new = try await api.saveBusiness(id: id, name: name, record: ["raw": ["name": name, "email": email, "services": [Any](), "gallery": [Any]()] as JSON])
                slug = id
                hydrate(new)
                api.notifySignup(name: name, email: email, slug: id)
                Task { _ = try? await api.admin(["action": "notify-admin", "kind": "signup", "slug": id]) }
                go(.choose)
                return
            } catch let e as APIError where e.message.localizedCaseInsensitiveContains("another account") { continue }
        }
        throw APIError(message: "That name is taken. Try adding your town to the end.")
    }

    // MARK: building

    func startBuilder() {
        builderStep = Step.allCases.first { !done.contains($0) } ?? .business
        go(.home)
        tab = .website
        Task { try? await save { $0["buildChoice"] = "manual" } }
    }

    func finish(_ step: Step) {
        if step == .business, form.sameEmail, form.email.trimmingCharacters(in: .whitespaces).isEmpty { form.email = form.ownerEmail }
        withAnimation(.bouncy) { _ = done.insert(step) }
        scheduleSave()
    }

    func sendToDesigner() async throws {
        let choice = raw["buildChoice"] as? String ?? "designer"
        try await save { $0["draft"] = false; $0["sentToDesigner"] = true; $0["buildChoice"] = choice; $0["draftIndex"] = nil }
        api.notifySignup(name: form.name, email: form.email.isEmpty ? email : form.email, slug: slug)
        let info: JSON = ["slug": slug, "fullName": form.fullName, "buildChoice": choice]
        Task { try? await api.call("\(API.site)/send-welcome", method: "POST", json: info) }
        withAnimation(.bouncy(duration: 0.6)) { builderStep = nil; screen = .home; tab = .messages; sentCelebration = true }
    }

    func setLive(_ on: Bool) async throws {
        let domain = on && record["domainConnected"] as? Bool == true ? record["customDomain"] as? String ?? "" : ""
        let res = try await api.call("\(API.worker)/publish", method: "POST", json: ["slug": slug, "live": on, "domain": domain]) as? JSON
        var latest = (try await api.loadBusiness())?.data ?? record
        latest["published"] = on; latest["manuallyOffline"] = !on
        if on, let u = res?["url"] as? String { latest["liveUrl"] = u }
        record = try await api.saveBusiness(id: slug, name: form.name, record: latest)
        loaded = record
        withAnimation(.bouncy) { live = on }
        _ = try? await api.admin(["action": "notify-admin", "kind": on ? "online" : "offline", "slug": slug, "from": "app"])
    }

    /// Shrinks the photo before sending it: phone photos are far bigger than a website needs.
    func upload(_ data: Data, kind: String) async throws -> String {
        guard let image = UIImage(data: data) else { throw APIError(message: "That photo couldn’t be read. Try another one.") }
        let scale = min(1, 2200 / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat(); format.scale = 1; format.opaque = kind != "logo"
        let small = UIGraphicsImageRenderer(size: size, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        // logos stay PNG so a see-through background survives
        let png = kind == "logo"
        guard let out = png ? small.pngData() : small.jpegData(compressionQuality: 0.84) else { throw APIError(message: "That photo couldn’t be read. Try another one.") }
        return try await api.upload(out, png: png, slug: slug, kind: kind, admin: isClient)
    }

    // MARK: messages

    func loadMessages() async {
        guard !slug.isEmpty, let rows = try? await api.loadMessages(slug, admin: isClient) else { return }
        let new = rows.filter { !$0.isWelcome }
        let waiting = messages.filter { m in m.pending && !new.contains { $0.mine && $0.body == m.body && $0.date > m.date.addingTimeInterval(-60) } }
        if new + waiting != messages { withAnimation(.bouncy) { messages = new + waiting } }
        if isClient { return }
        let key = "seen-\(slug)"
        let lastReply = new.last { !$0.mine }?.date.timeIntervalSince1970 ?? 0
        if tab == .messages && screen == .home { UserDefaults.standard.set(lastReply, forKey: key) }
        // Only when it changes: setting it redraws the tabs, which flickers an open message menu.
        let now = lastReply > UserDefaults.standard.double(forKey: key)
        if unread != now { unread = now }
    }

    func send(_ text: String) async -> Bool {
        let local = Message(id: "local-\(UUID())", mine: true, body: text, date: .now, pending: true)
        withAnimation(.bouncy) { messages.append(local) }
        do {
            try await api.sendMessage(text, slug: slug, admin: isClient)
            await loadMessages()
            return true
        } catch {
            withAnimation(.bouncy) { messages.removeAll { $0.id == local.id } }
            return false
        }
    }

    private func reset() {
        saveTask?.cancel(); saveTask = nil
        slug = ""; hydrating = true; record = [:]; form = Form(); hydrating = false
        done = []; live = false; messages = []; unread = false; builderStep = nil; saveState = .idle; tab = .website
        go(.login)
    }
}
