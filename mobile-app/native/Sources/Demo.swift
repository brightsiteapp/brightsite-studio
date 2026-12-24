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
    static var calls: [String] = []
    static var chat: [JSON] = [["id": "m1", "sender": "admin", "body": "Morning! Love the photos you’ve added.", "created_at": "2026-12-23T09:12:00.123456+00:00"]]

    static func respond(method: String, url: URL, body: Data?) -> Data? {
        guard active else { return nil }
        let u = url.absoluteString
        let json = body.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? JSON ?? [:]
        calls.append("\(method) \(url.host() ?? "")\(url.path()) \(json["action"] as? String ?? "")")
        var out: Any = [:] as JSON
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
                days.append(["date": date, "views": 9 + i * 4, "visitors": [4, 7, 5, 9, 12, 8, 14][i], "pages": pages, "clicks": clicks, "forms": i == 4 ? 2 : 0])
            }
            out = ["days": days] as JSON
        }
        return try? JSONSerialization.data(withJSONObject: out)
    }

    private static func snap(_ name: String, wait: Double = 1.6) async {
        try? await Task.sleep(for: .seconds(wait))
        guard let folder, let w = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.windows.first }).first else { return }
        let img = UIGraphicsImageRenderer(bounds: w.bounds).image { _ in w.drawHierarchy(in: w.bounds, afterScreenUpdates: true) }
        try? img.pngData()?.write(to: URL(filePath: folder).appending(path: "\(name).png"))
    }

    static func run(_ store: Store) async {
        guard active else { return }
        for s in UIApplication.shared.connectedScenes { (s as? UIWindowScene)?.sizeRestrictions.map { $0.minimumSize = .init(width: 402, height: 874); $0.maximumSize = .init(width: 402, height: 874) } }
        var checks: [String] = []
        func check(_ name: String, _ ok: Bool) { checks.append("\(ok ? "PASS" : "FAIL") \(name)") }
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
        check("all done shows Ready to send", store.stage == .allDone)
        check("strength adds up (\(store.strength))", store.strength == 15 + 10 + 10 + 5 + 5 + 5 + 5)
        check("points total 100", store.strengthItems.map(\.points).reduce(0, +) == 100)
        try? await store.save()
        let saved = row["raw"] as? JSON ?? [:]
        check("unknown fields kept", row["customThing"] as? String == "keep" && saved["unknown"] as? String == "keep")
        check("services saved as name, price, time", ((saved["serviceGroups"] as? [JSON])?.first?["items"] as? [[String]])?.first == ["Cut & finish", "£38", "45 mins"])
        check("hours saved like the website", (saved["hours"] as? [String])?.first == "Monday: 9:00am–6:00pm" && (saved["hours"] as? [String])?.last == "Sunday: Closed")
        check("clock both ways", Clock.text(Clock.date("12:30pm")) == "12:30pm" && Clock.text(Clock.date("12:05am")) == "12:05am" && Clock.text(Clock.date("5:45pm")) == "5:45pm")
        check("form survives a reload", { var a = Form(raw: saved, accountEmail: ""); a.services = store.form.services; a.offers = store.form.offers; a.reviews = store.form.reviews; return a == store.form }())
        try? await store.sendToDesigner(); await snap("07-sent", wait: 0.7)
        check("sending moves to Being built", store.stage == .building && saved["sentToDesigner"] == nil && (row["raw"] as? JSON)?["sentToDesigner"] as? Bool == true)
        check("welcome email asked for", calls.contains { $0.contains("send-welcome") })
        _ = await store.send("Could the logo be a bit bigger please?"); await snap("08-messages", wait: 3.5)
        check("message sent once", store.messages.filter(\.mine).count == 1 && !store.messages.contains(where: \.pending))
        store.tab = .website; await snap("09-building")
        row["previewUrl"] = "https://brightsite.app"; await store.refresh(); check("preview shows Preview ready", store.stage == .ready); await snap("10-preview", wait: 5)
        row["planActive"] = true; await store.refresh(); check("paid but off shows Offline", store.stage == .offline)
        try? await store.setLive(true); check("goes live", store.stage == .live && row["published"] as? Bool == true); await snap("11-live", wait: 3)
        store.tab = .account; await snap("12-account")
        store.api.signOut(); check("logging out clears everything", store.screen == .login && store.slug.isEmpty && store.form == Form())
        try? (checks + [""] + calls).joined(separator: "\n").write(toFile: (folder ?? "") + "/checks.txt", atomically: true, encoding: .utf8)
        exit(0)
    }
}
#else
enum Demo { static let active = false }
#endif
