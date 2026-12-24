import Foundation
import Security

typealias JSON = [String: Any]

struct APIError: LocalizedError {
    let message: String
    var status = 0
    var errorDescription: String? { message }
}

struct Session: Codable, Equatable {
    var accessToken: String
    var refreshToken: String
    var expiresAt: Date
    var userID: String
    var email: String
}

/// Talks to the same Supabase project, upload worker and API as brightsite.app.
/// The key below is the public one the website also ships; the server decides who can see what.
@MainActor
final class API {
    static let shared = API()
    static let supabase = "https://vlisyfshmxdsjuybirxe.supabase.co"
    static let publicKey = "sb_publishable_gYdn5HCo63B0qZj3tG-7ow_myAMHeEB"
    static let worker = "https://brightsite-upload.notify-lead-worker.workers.dev"
    static let site = "https://api.brightsite.app/api"
    static let notify = "https://brightsite-notify-lead.notify-lead-worker.workers.dev/"
    static let callbackScheme = "app.brightsite.mobile"
    static let callback = "app.brightsite.mobile://auth-callback"

    private(set) var session: Session?
    var onSignedOut: () -> Void = {}
    private var refreshing: Task<Session, Error>?

    init() { session = Keychain.load() }

    // MARK: requests

    func send(_ url: String, method: String = "GET", headers: [String: String] = [:], body: Data? = nil) async throws -> (Data, Int) {
        guard let u = URL(string: url) else { throw APIError(message: "That address isn’t valid.") }
        #if DEBUG
        if let fake = Demo.respond(method: method, url: u, body: body) { return (fake, 200) }
        #endif
        var r = URLRequest(url: u, timeoutInterval: 30)
        r.httpMethod = method
        r.httpBody = body
        r.cachePolicy = .reloadIgnoringLocalCacheData
        headers.forEach { r.setValue($1, forHTTPHeaderField: $0) }
        let (data, res) = try await URLSession.shared.data(for: r)
        return (data, (res as? HTTPURLResponse)?.statusCode ?? 0)
    }

    /// Signed-in request. Renews the login first when it's about to run out.
    @discardableResult
    func call(_ url: String, method: String = "GET", json: Any? = nil, data: Data? = nil, headers: [String: String] = [:]) async throws -> Any {
        let token = try await freshSession().accessToken
        var h = ["Authorization": "Bearer \(token)"]
        if url.hasPrefix(Self.supabase) { h["apikey"] = Self.publicKey }
        if json != nil { h["Content-Type"] = "application/json" }
        h.merge(headers) { $1 }
        let body = try json.map { try JSONSerialization.data(withJSONObject: $0) } ?? data
        let (out, status) = try await send(url, method: method, headers: h, body: body)
        return try Self.parse(out, status)
    }

    private static func parse(_ data: Data, _ status: Int) throws -> Any {
        let value = (try? JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed)) ?? [:]
        guard (200..<300).contains(status) else {
            let j = value as? JSON ?? [:]
            let text = (j["message"] ?? j["msg"] ?? j["error_description"] ?? j["error"]) as? String
            throw APIError(message: text ?? "Something went wrong (\(status)).", status: status)
        }
        return value
    }

    // MARK: login

    private func auth(_ path: String, _ json: JSON) async throws -> JSON {
        let body = try JSONSerialization.data(withJSONObject: json)
        let (d, s) = try await send("\(Self.supabase)/auth/v1/\(path)", method: "POST",
                                    headers: ["apikey": Self.publicKey, "Content-Type": "application/json"], body: body)
        return try Self.parse(d, s) as? JSON ?? [:]
    }

    private func store(_ j: JSON) throws -> Session {
        guard let access = j["access_token"] as? String, let refresh = j["refresh_token"] as? String else {
            throw APIError(message: "Account created. Check your email to confirm it, then log in.")
        }
        let user = j["user"] as? JSON ?? [:]
        let s = Session(accessToken: access, refreshToken: refresh,
                        expiresAt: Date().addingTimeInterval((j["expires_in"] as? Double) ?? 3600),
                        userID: user["id"] as? String ?? session?.userID ?? "",
                        email: user["email"] as? String ?? session?.email ?? "")
        session = s
        Keychain.save(s)
        return s
    }

    func logIn(email: String, password: String) async throws {
        _ = try store(try await auth("token?grant_type=password", ["email": email, "password": password]))
    }

    func signUp(email: String, password: String) async throws {
        _ = try store(try await auth("signup", ["email": email, "password": password]))
    }

    func logInWithApple(token: String, nonce: String) async throws {
        _ = try store(try await auth("token?grant_type=id_token", ["provider": "apple", "id_token": token, "nonce": nonce]))
    }

    func sendPasswordReset(email: String) async throws {
        _ = try await auth("recover?redirect_to=https://brightsite.app/account/reset-password", ["email": email])
    }

    static var googleURL: URL {
        var c = URLComponents(string: "\(supabase)/auth/v1/authorize")!
        c.queryItems = [.init(name: "provider", value: "google"), .init(name: "redirect_to", value: callback), .init(name: "prompt", value: "select_account")]
        return c.url!
    }

    /// Google comes back to the app with the login in the part of the link after the #.
    func finishGoogle(_ url: URL) async throws {
        var parts = URLComponents()
        parts.percentEncodedQuery = url.fragment
        let q = Dictionary((parts.queryItems ?? []).map { ($0.name, $0.value ?? "") }) { $1 }
        guard let access = q["access_token"], let refresh = q["refresh_token"] else {
            throw APIError(message: "Google sign-in didn’t finish. Please try again.")
        }
        let (d, s) = try await send("\(Self.supabase)/auth/v1/user", headers: ["apikey": Self.publicKey, "Authorization": "Bearer \(access)"])
        let user = try Self.parse(d, s)
        _ = try store(["access_token": access, "refresh_token": refresh, "expires_in": Double(q["expires_in"] ?? "") ?? 3600, "user": user])
    }

    func changePassword(_ password: String) async throws {
        try await call("\(Self.supabase)/auth/v1/user", method: "PUT", json: ["password": password])
    }

    func signOut() {
        let old = session
        session = nil
        Keychain.clear()
        if let old {
            Task { _ = try? await send("\(Self.supabase)/auth/v1/logout?scope=local", method: "POST", headers: ["apikey": Self.publicKey, "Authorization": "Bearer \(old.accessToken)"]) }
        }
        onSignedOut()
    }

    private func freshSession() async throws -> Session {
        guard let s = session else { throw APIError(message: "Please log in again.", status: 401) }
        if s.expiresAt.timeIntervalSinceNow > 60 { return s }
        // Two requests at once must share one renewal: a refresh token only works once.
        if let refreshing { return try await refreshing.value }
        let task = Task { try store(try await auth("token?grant_type=refresh_token", ["refresh_token": s.refreshToken])) }
        refreshing = task
        defer { refreshing = nil }
        do { return try await task.value } catch let e as APIError where e.status == 400 || e.status == 401 {
            signOut()
            throw APIError(message: "Please log in again.", status: 401)
        }
    }

    #if DEBUG
    func pretendLogin() { session = Session(accessToken: "x", refreshToken: "x", expiresAt: .distantFuture, userID: "u1", email: "jane@example.com") }
    #endif

    // MARK: business

    func loadBusiness() async throws -> (id: String, data: JSON)? {
        guard let id = session?.userID else { return nil }
        let rows = try await call("\(Self.supabase)/rest/v1/businesses?select=id,data&user_id=eq.\(id)&limit=10") as? [JSON] ?? []
        let row = rows.first { ($0["data"] as? JSON)?["stub"] as? Bool != true } ?? rows.first
        guard let row, let slug = row["id"] as? String else { return nil }
        return (slug, row["data"] as? JSON ?? [:])
    }

    func saveBusiness(id: String, name: String, record: JSON) async throws -> JSON {
        let now = ISO8601DateFormatter().string(from: Date())
        var r = record
        r["slug"] = id; r["name"] = name; r["updatedAt"] = now
        let row = try await call("\(Self.supabase)/rest/v1/rpc/upsert_business", method: "POST",
                                 json: ["p_id": id, "p_name": name, "p_user_id": session?.userID ?? "", "p_data": r, "p_updated_at": now]) as? JSON
        return row?["data"] as? JSON ?? r
    }

    func upload(_ image: Data, png: Bool, slug: String, kind: String) async throws -> String {
        let key = "\(slug)/\(kind)_\(Int(Date().timeIntervalSince1970 * 1000))_\(Int.random(in: 100...999)).\(png ? "png" : "jpg")"
        let j = try await call("\(Self.worker)/upload", method: "POST", data: image, headers: ["x-file-name": key, "Content-Type": png ? "image/png" : "image/jpeg"]) as? JSON
        return "\(Self.media)/\(j?["key"] as? String ?? key)"
    }
    static let media = "https://pub-38c2019362f64b6780e0b217ba84be8c.r2.dev"

    func admin(_ json: JSON) async throws -> JSON {
        try await call("\(Self.site)/admin-businesses", method: "POST", json: json) as? JSON ?? [:]
    }

    func siteStatus(_ slug: String) async -> JSON {
        guard let (d, s) = try? await send("\(Self.worker)/status/\(slug)"), s == 200 else { return [:] }
        return (try? JSONSerialization.jsonObject(with: d)) as? JSON ?? [:]
    }

    /// Same sign-up alert the website sends.
    func notifySignup(name: String, email: String, slug: String) {
        var form = URLComponents()
        form.queryItems = [("Stage", "new_signup"), ("Business", name), ("Email", email), ("Slug", slug)].map { .init(name: $0.0, value: $0.1) }
        let body = form.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B").data(using: .utf8)
        Task { _ = try? await send(Self.notify, method: "POST", headers: ["Content-Type": "application/x-www-form-urlencoded"], body: body) }
    }

    // MARK: messages

    private var messages: String { "\(Self.supabase)/rest/v1/messages" }

    func loadMessages(_ slug: String) async throws -> [Message] {
        let rows = try await call("\(messages)?select=id,sender,body,created_at&business_id=eq.\(slug)&order=created_at.asc") as? [JSON] ?? []
        return rows.compactMap(Message.init)
    }
    func sendMessage(_ text: String, slug: String) async throws {
        try await call(messages, method: "POST", json: ["business_id": slug, "sender": "customer", "body": text], headers: ["Prefer": "return=minimal"])
        _ = try? await admin(["action": "notify-admin", "kind": "message", "slug": slug, "text": text])
    }
    func editMessage(_ id: String, _ text: String) async throws {
        try await call("\(messages)?id=eq.\(id)", method: "PATCH", json: ["body": text], headers: ["Prefer": "return=minimal"])
    }
    func deleteMessage(_ id: String) async throws {
        try await call("\(messages)?id=eq.\(id)", method: "DELETE")
    }

    func stats(_ slug: String, days: String) async throws -> [JSON] {
        (try await call("\(Self.worker)/stats/\(slug)?days=\(days)") as? JSON)?["days"] as? [JSON] ?? []
    }
}

/// The login is kept in the phone's keychain, not in plain app storage.
enum Keychain {
    private static let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "app.brightsite.session", kSecAttrAccount as String: "session"]
    static func save(_ s: Session) {
        guard let d = try? JSONEncoder().encode(s) else { return }
        SecItemDelete(base as CFDictionary)
        SecItemAdd(base.merging([kSecValueData as String: d, kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]) { $1 } as CFDictionary, nil)
    }
    static func load() -> Session? {
        var out: CFTypeRef?
        guard SecItemCopyMatching(base.merging([kSecReturnData as String: true]) { $1 } as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return try? JSONDecoder().decode(Session.self, from: d)
    }
    static func clear() { SecItemDelete(base as CFDictionary) }
}
