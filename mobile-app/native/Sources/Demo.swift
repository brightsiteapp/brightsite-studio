import SwiftUI
import UIKit

#if DEBUG
/// Pretend data for checking every screen without touching a real account.
/// Only in development builds, and only when started with BS_DEMO set to a folder for the pictures.
@MainActor
enum Demo {
    static let folder = ProcessInfo.processInfo.environment["BS_DEMO"]
    static var active: Bool { folder != nil }
    static var row: JSON = [:]
    static var hasRow = false
    static var isLive = false
    static var down = false
    static var calls: [String] = []
    static var admin: AdminModel?
    static let asAdmin = ProcessInfo.processInfo.environment["BS_ADMIN"] != nil
    static var bodies: [JSON] = []
    static var clients: [JSON] = []
    static var chat: [JSON] = [["id": "m1", "sender": "admin", "body": "Morning! Love the photos you’ve added.", "created_at": "2026-12-23T09:12:00.123456+00:00"]]

    static func respond(method: String, url: URL, body: Data?) -> Data? {
        guard active else { return nil }
        let u = url.absoluteString
        let json = body.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? JSON ?? [:]
        calls.append("\(method) \(url.host() ?? "")\(url.path()) \(json["action"] as? String ?? "")")
        if !json.isEmpty { bodies.append(json) }
        var out: Any = [:] as JSON
        if asAdmin { return try? JSONSerialization.data(withJSONObject: respondAdmin(method, u, json)) }
        if u.contains("/rpc/upsert_business") { row = json["p_data"] as? JSON ?? [:]; hasRow = true; out = ["id": json["p_id"] ?? "", "data": row] }
        else if u.contains("/v1/businesses") { out = hasRow ? [["id": "sisko-hair", "data": row]] : [JSON]() }
        else if u.contains("/v1/messages") {
            if method == "POST" { chat.append(["id": "m\(chat.count + 1)", "sender": "customer", "body": json["body"] ?? "", "created_at": ISO8601DateFormatter().string(from: .now)]) }
            out = chat
        }
        else if u.contains("/status/") { out = ["live": isLive, "hasSite": true, "url": "https://sites.brightsite.app/sisko-hair"] as JSON }
        else if u.hasSuffix("/publish") { isLive = json["live"] as? Bool ?? false; out = ["url": "https://sites.brightsite.app/sisko-hair"] }
        else if u.contains("/stats/") {
            var days: [JSON] = []
            for i in 0..<7 {
                let date = String(ISO8601DateFormatter().string(from: .now.addingTimeInterval(Double(i - 6) * 86400)).prefix(10))
                let pages: JSON = ["/": ["views": 6 + i], "/prices": ["views": 3]]
                let clicks: JSON = ["phone": i % 3, "directions": 1]
                let devices: JSON = ["mobile": [3, 5, 4, 6, 9, 5, 10][i], "desktop": [1, 2, 1, 3, 3, 3, 4][i]]
                days.append(["date": date, "views": 9 + i * 4, "visitors": [4, 7, 5, 9, 12, 8, 14][i], "pages": pages, "clicks": clicks, "devices": devices, "forms": i == 4 ? 2 : 0])
            }
            out = ["days": days] as JSON
        }
        return try? JSONSerialization.data(withJSONObject: out)
    }

    private static func told(_ kind: String) -> Int { bodies.filter { $0["kind"] as? String == kind }.count }

    private static func snap(_ name: String, wait: Double = 1.6) async {
        try? await Task.sleep(for: .seconds(wait))
        guard let folder, let w = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.windows.first }).first else { return }
        let img = UIGraphicsImageRenderer(bounds: w.bounds).image { _ in w.drawHierarchy(in: w.bounds, afterScreenUpdates: true) }
        try? img.pngData()?.write(to: URL(filePath: folder).appending(path: "\(name).png"))
    }

    private static func respondAdmin(_ method: String, _ u: String, _ json: JSON) -> Any {
        if u.contains("/admin-businesses") {
            if method == "GET" { return clients }
            let i = clients.firstIndex { $0["id"] as? String == json["slug"] as? String }
            switch json["action"] as? String {
            case "account-info":
                let login: JSON = ["email": "jane@example.com", "lastSignIn": "2026-12-23T09:12:00.000Z"]
                let plan: JSON = ["status": "active", "cancelAtPeriodEnd": false, "renews": "2027-01-20T00:00:00.000Z", "amount": 1900, "interval": "month", "card": "visa •••• 4242"]
                return ["login": login, "subscription": plan] as JSON
            case "save-raw":
                var data = clients[i!]["data"] as! JSON
                data["raw"] = (data["raw"] as? JSON ?? [:]).merging(json["raw"] as! JSON) { $1 }
                clients[i!]["data"] = data
                return ["ok": true, "data": data] as JSON
            case "delete-account": clients.remove(at: i!); return ["ok": true]
            default: return ["ok": true]
            }
        }
        if u.contains("/v1/messages") {
            if method == "POST" { chat.append(["id": "m\(chat.count + 1)", "business_id": json["business_id"] ?? "", "sender": json["sender"] ?? "", "body": json["body"] ?? "", "created_at": ISO8601DateFormatter().string(from: .now)]) }
            if u.contains("business_id=eq.") { return chat.filter { u.contains("eq.\($0["business_id"] as? String ?? "?")&") } }
            return Array(chat.reversed())
        }
        if u.contains("/status/") { return ["live": u.hasSuffix("oak-joinery"), "hasSite": true] as JSON }
        return [:] as JSON
    }

    static func runAdmin(_ store: Store) async {
        for s in UIApplication.shared.connectedScenes { (s as? UIWindowScene)?.sizeRestrictions.map { $0.minimumSize = .init(width: 402, height: 874); $0.maximumSize = .init(width: 402, height: 874) } }
        var checks: [String] = []
        func check(_ name: String, _ ok: Bool) { checks.append("\(ok ? "PASS" : "FAIL") \(name)") }
        func client(_ id: String, _ name: String, _ hours: Double, _ data: JSON, _ raw: JSON = [:]) -> JSON {
            ["id": id, "updatedAt": ISO8601DateFormatter().string(from: .now.addingTimeInterval(-hours * 3600)), "data": data.merging(["name": name, "raw": raw.merging(["name": name]) { a, _ in a }]) { a, _ in a }]
        }
        clients = [
            client("sisko-hair", "Sisko Hair", 2, [:], ["fullName": "Jane Smith", "phone": "01482 000000", "sentToDesigner": true, "secret": "keep", "address": "1 High Street"]),
            client("oak-joinery", "Oak Joinery", 30, ["published": true, "liveUrl": "https://brightsite.app", "planActive": true], ["fullName": "Sam Oak"]),
            client("paws-park", "Paws Park", 80, ["demoUrl": "https://brightsite.app"]), client("new-shop", "New Shop", 200, ["stub": true], ["draft": true]),
        ]
        chat = [["id": "m1", "business_id": "oak-joinery", "sender": "admin", "body": "All live now!", "created_at": "2026-12-22T09:12:00Z"], ["id": "m2", "business_id": "sisko-hair", "sender": "customer", "body": "Could the logo be bigger?", "created_at": "2026-12-23T19:12:00Z"]]
        store.api.pretendLogin("brightsiteapp@gmail.com")
        await store.start(); check("admin email opens the admin area", store.screen == .admin)
        await snap("a1-accounts", wait: 3)
        guard let m = admin else { check("admin area appeared", false); finish(checks); return }
        check("four accounts loaded", m.clients.count == 4)
        check("statuses", m.clients.map(\.phase) == [.toBuild, .live, .preview, .new])
        check("one customer waiting for a reply", m.waitingCount == 1 && m.waiting("sisko-hair"))
        m.tab = .messages; await snap("a2-messages"); m.tab = .activity; await snap("a3-activity")
        for (n, s) in [("a4-client-website", ClientView.Section.website), ("a5-client-messages", .messages), ("a6-client-account", .account)] {
m.tab = .accounts; m.paths[.accounts] = [Route(id: "sisko-hair", section: s)]; await snap(n, wait: 3); m.paths[.accounts] = []; try? await Task.sleep(for: .seconds(0.8))
        }
        check("login and plan were asked for", bodies.contains { $0["action"] as? String == "account-info" })
        m.paths[.accounts] = [Route(id: "oak-joinery")]; await snap("a7-client-live", wait: 6); m.paths[.accounts] = []
        let c = Store(client: "sisko-hair", data: m.client("sisko-hair")!.data)
        bodies = []; try? await c.save(); check("opening without editing saves nothing", bodies.isEmpty)
        c.form.phone = "01482 111111"; try? await c.save()
        let sent = bodies.first { $0["action"] as? String == "save-raw" }?["raw"] as? JSON ?? [:]
        check("only the edited field is sent (\(sent.keys.sorted()))", sent.keys.sorted() == ["phone"] && sent["phone"] as? String == "01482 111111")
        let kept = (clients[0]["data"] as? JSON)?["raw"] as? JSON ?? [:]
        check("everything else kept", kept["secret"] as? String == "keep" && kept["address"] as? String == "1 High Street")
        check("admin's own email never filled in", c.form.ownerEmail.isEmpty)
        bodies = []; _ = await c.send("Done, take a look")
        check("reply sent as Tom", bodies.contains { $0["sender"] as? String == "admin" } && bodies.contains { $0["action"] as? String == "push-customer" })
        check("both sides of the chat right way round", c.messages.map(\.mine) == [false, true])
        await m.load(); check("no longer waiting after a reply", m.waitingCount == 0)
        check("brief has their details", Client.brief(id: "sisko-hair", raw: kept).contains("Phone: 01482 111111"))
        await m.open(.init(slug: "sisko-hair", tab: "messages", admin: true)); check("tapping an alert opens that customer's chat", m.tab == .accounts && m.paths[.accounts] == [Route(id: "sisko-hair", section: .messages)])
        await snap("a8-from-alert"); check("no banner for the chat on screen", !Push.shared.show(.init(slug: "sisko-hair", tab: "messages", admin: true)) && Push.shared.show(.init(slug: "oak-joinery", tab: "messages", admin: true)))
        m.paths[.accounts] = []; try? await Task.sleep(for: .seconds(0.8))
        await m.open(.init(slug: "gone", tab: "website", admin: true)); check("an alert for a deleted customer opens the list", m.paths[.accounts] == [])
        var up = m.client("sisko-hair")!.data; up["demoUrl"] = "https://brightsite.app"; c.update(from: up); check("a new upload shows without reopening the customer", c.previewURL != nil && c.stage == .ready)
        c.deleted = true; bodies = []; c.form.phone = "x"; try? await c.save(); check("nothing saved to a deleted account", bodies.isEmpty)
        store.api.signOut(); check("logging out leaves the admin area", store.screen == .login)
        finish(checks)
    }
    private static func finish(_ checks: [String]) {
        try? checks.joined(separator: "\n").write(toFile: (folder ?? "") + "/checks.txt", atomically: true, encoding: .utf8); exit(0)
    }

    private static var started = false
    /// Runs apart from the screens, so covering or closing one can't cut it short.
    static func run(_ store: Store) async {
        guard active, !started else { return }
        started = true
        Task { await checkAll(store) }
    }
    private static func checkAll(_ store: Store) async {
        if asAdmin { await runAdmin(store); return }
        for s in UIApplication.shared.connectedScenes { (s as? UIWindowScene)?.sizeRestrictions.map { $0.minimumSize = .init(width: 402, height: 874); $0.maximumSize = .init(width: 402, height: 874) } }
        var checks: [String] = []
        func check(_ name: String, _ ok: Bool) { checks.append("\(ok ? "PASS" : "FAIL") \(name)") }
        await snap("00-splash", wait: 0.2)
        store.screen = .login; await snap("01-login", wait: 2.5)
        store.api.pretendLogin()
        await store.start(); check("new account asks for a name", store.screen == .name); await snap("02-name")
        try? await store.createBusiness(name: "Sisko Hair"); check("name leads to the choice", store.screen == .choose && store.slug == "sisko-hair"); await snap("03-choose")
        row["customThing"] = "keep"; var r = row["raw"] as? JSON ?? [:]; r["unknown"] = "keep"; row["raw"] = r
        store.startBuilder(); await snap("04-step1", wait: 2)
        check("stage starts as Add your info", store.stage == .todo)
        store.form.ownerEmail = "jane@example.com"; store.form.fullName = "Jane Smith"; store.form.type = "Hair & Beauty"
        store.form.services = [ServiceGroup(name: "Cuts", items: [ServiceItem(name: "Cut & finish", time: "45 mins", price: "£38"), ServiceItem(name: "Fringe trim", time: "10 mins", price: "£8")])]
        store.form.phone = "01482 000000"; store.form.offers = [Offer(name: "New customers", value: "10% off your first visit")]
        store.form.reviews = [Review(title: "Best cut in town", text: "Really friendly and my hair looks amazing.", name: "Sarah")]
        for step in Step.allCases {
            store.builderStep = nil; try? await Task.sleep(for: .seconds(0.9)); store.builderStep = step; await snap("05-\(step.number)-\(step.rawValue)")
            store.finish(step)
        }
        check("same email copied to business email", store.form.email == "jane@example.com")
        store.builderStep = nil; await snap("06-website-ready", wait: 2)
        check("all done, not sent: still Add your info", store.allDone && store.stage == .todo)
        check("strength adds up (\(store.strength))", store.strength == 15 + 10 + 10 + 5 + 5 + 5 + 5)
        check("points total 100", store.strengthItems.map(\.points).reduce(0, +) == 100)
        store.form.logo = "https://brightsite.app/img/brightsite-logo.png"; await snap("06-pop", wait: 0.62); await snap("06-popped", wait: 1); store.form.logo = ""; try? await Task.sleep(for: .seconds(1.2))
        try? await store.save()
        let saved = row["raw"] as? JSON ?? [:]
        check("unknown fields kept", row["customThing"] as? String == "keep" && saved["unknown"] as? String == "keep")
        check("services saved as name, price, time", ((saved["serviceGroups"] as? [JSON])?.first?["items"] as? [[String]])?.first == ["Cut & finish", "£38", "45 mins"])
        check("hours saved like the website", (saved["hours"] as? [String])?.first == "Monday: 9:00am–6:00pm" && (saved["hours"] as? [String])?.last == "Sunday: Closed")
        check("clock both ways", Clock.text(Clock.date("12:30pm")) == "12:30pm" && Clock.text(Clock.date("12:05am")) == "12:05am" && Clock.text(Clock.date("5:45pm")) == "5:45pm")
        check("form survives a reload", { var a = Form(raw: saved, accountEmail: ""); a.services = store.form.services; a.offers = store.form.offers; a.reviews = store.form.reviews; return a == store.form }())
        check("no alert to Tom before details are sent", !calls.contains { $0.contains("notify-admin") && $0.contains("details") } && told("details") == 0 && told("signup") == 1)
        try? await store.sendToDesigner(); await snap("07-sent", wait: 0.7)
        check("sending moves to Being built", store.stage == .building && saved["sentToDesigner"] == nil && (row["raw"] as? JSON)?["sentToDesigner"] as? Bool == true)
        check("welcome email asked for", calls.contains { $0.contains("send-welcome") })
        _ = await store.send("Could the logo be a bit bigger please?"); await snap("08-messages", wait: 3.5)
        check("message sent once", store.messages.filter(\.mine).count == 1 && !store.messages.contains(where: \.pending))
        try? await store.save(); try? await Task.sleep(for: .seconds(0.3)); check("saving with no change tells nobody", told("details") == 0)
        store.form.phone = "01482 222222"; try? await store.save(); try? await Task.sleep(for: .seconds(0.3)); check("a change after sending tells Tom", told("details") == 1)
        Push.shared.tap = Push.read(["slug": "sisko-hair", "tab": "account"]); try? await Task.sleep(for: .seconds(0.8)); check("tapping an alert opens its tab", store.tab == .account && Push.shared.tap == nil)
        let top = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.windows.first?.rootViewController }.first
        let sheet = UIHostingController(rootView: SectionSheet(step: .business).environment(store)); sheet.modalPresentationStyle = .fullScreen; top?.present(sheet, animated: false)
        try? await Task.sleep(for: .seconds(1)); store.form.phone = "01482 333333"; try? await store.save(); await snap("08b-saved", wait: 0.9); await snap("08c-saved-gone", wait: 2.2); sheet.dismiss(animated: false)
        await store.refresh(); let fills = store.fills; await store.refresh(); await store.refresh(); check("checking for news doesn't redraw anything", store.fills == fills)
        // Close each pop-up without pressing Save, the way a swipe does.
        func swipeAway(_ v: some View) async { let c = UIHostingController(rootView: v); c.modalPresentationStyle = .fullScreen; top?.present(c, animated: false); try? await Task.sleep(for: .seconds(0.6)); c.dismiss(animated: false); try? await Task.sleep(for: .seconds(0.5)) }
        let old = ServiceGroup(name: "Cuts", items: [ServiceItem(name: "Trim")]); var typed = old; typed.items.append(ServiceItem(price: "£20")); typed.items.append(ServiceItem())
        var kept: [ServiceGroup?] = []
        await swipeAway(CategorySheet(group: typed, original: old, isNew: false) { kept.append($0) }); check("swiping services away keeps them", kept.count == 1 && kept[0]?.items.map(\.price) == ["", "£20"])
        kept = []; await swipeAway(CategorySheet(group: old, original: old, isNew: false) { kept.append($0) })
        let empty = ServiceGroup(items: [ServiceItem()]); await swipeAway(CategorySheet(group: empty, original: ServiceGroup(id: empty.id), isNew: true) { kept.append($0) }); check("nothing typed adds nothing", kept.isEmpty)
        var lines: [[String]?] = []
        await swipeAway(ItemSheet(title: "Offer", labels: ["Offer", "Details"], prompts: ["", ""], values: ["Half price ", ""], original: ["", ""], isNew: true) { lines.append($0) }); check("swiping an offer or review away keeps it", lines == [["Half price", ""]])
        // A pop-up left open while the app refreshes must still save to the same category.
        let id = store.form.services[0].id; try? await store.save(); let before = store.fills
        await store.refresh(); check("a refresh after saving redraws nothing", store.fills == before)
        var web = row["raw"] as? JSON ?? [:]; web["address"] = "2 New Road"; row["raw"] = web
        await store.refresh(); check("a change made on the website arrives", store.form.address == "2 New Road")
        check("lists keep their identity", store.form.services[0].id == id)
        down = true; store.form.address = "3 Typed Lane"; try? await store.save(); await store.refresh()
        check("a failed save keeps what was typed", store.saveState == .failed && store.form.address == "3 Typed Lane")
        down = false; await store.refresh(); check("and sends it once there's signal", store.saveState == .saved && (row["raw"] as? JSON)?["address"] as? String == "3 Typed Lane")
        store.form.address = "4 Quick Street"; await store.finishSaving(); check("leaving the app straight after typing saves", (row["raw"] as? JSON)?["address"] as? String == "4 Quick Street")
        store.tab = .website; await snap("09-building")
        row["previewUrl"] = "https://brightsite.app"; await store.refresh(); check("preview shows Preview ready", store.stage == .ready); await snap("10-preview", wait: 5)
        check("Make live opens the account page", SiteStage.accountPage("https://a.b/v?t=1&r=x").absoluteString == "https://brightsite.app/account/callback.html#open=account&login=https%3A%2F%2Fa.b%2Fv%3Ft%3D1%26r%3Dx")
        row["planActive"] = true; await store.refresh(); check("paid but off shows Offline", store.stage == .offline)
        try? await store.setLive(true); check("goes live", store.stage == .live && row["published"] as? Bool == true); await snap("11-live", wait: 3)
        store.tab = .account; await snap("12-account")
        let stats = UIHostingController(rootView: StatsSheet().environment(store)); stats.modalPresentationStyle = .fullScreen; top?.present(stats, animated: false); await snap("13-analytics", wait: 2.5); stats.dismiss(animated: false)
        store.api.signOut(); check("logging out clears everything", store.screen == .login && store.slug.isEmpty && store.form == Form())
        try? (checks + [""] + calls).joined(separator: "\n").write(toFile: (folder ?? "") + "/checks.txt", atomically: true, encoding: .utf8)
        exit(0)
    }
}
#else
enum Demo { static let active = false }
#endif
