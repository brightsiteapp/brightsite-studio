import SwiftUI
import AuthenticationServices
import CryptoKit

struct LoginView: View {
    @Environment(Store.self) private var store
    @Environment(\.webAuthenticationSession) private var web
    @State private var signingUp = true
    @State private var email = ""
    @State private var password = ""
    @State private var note = ""
    @State private var busy = false
    @State private var shakes = 0
    @State private var nonce = ""
    @State private var typoShown = ""
    @Namespace private var pill

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Image("Logo").resizable().scaledToFit().frame(height: 26).padding(.top, 36).accessibilityLabel("BrightSite")
                Text(signingUp ? "Your website,\nbuilt for free." : "Welcome back.").font(.bright(34, .heavy)).foregroundStyle(Color.ink)
                    .contentTransition(.opacity).padding(.top, 10)
                Text(signingUp ? "Answer a few quick questions and a real designer builds it for you." : "Log in to manage your website.")
                    .font(.bright(17)).foregroundStyle(Color.soft)
                HStack(spacing: 0) { mode("Sign up", true); mode("Log in", false) }
                    .padding(4).background(Color.ink.opacity(0.06), in: .capsule)
                Field(label: "Email", prompt: "you@example.com", text: $email, keyboard: .emailAddress, content: .emailAddress, caps: .never)
                Field(label: "Password", prompt: signingUp ? "At least 8 characters" : "Your password", text: $password, content: signingUp ? .newPassword : .password, caps: .never, secure: true)
                if !note.isEmpty { Text(note).font(.bright(14, .semibold)).foregroundStyle(Color.danger).transition(.blurReplace) }
                BigButton(title: signingUp ? "Create my account" : "Log in", busy: busy) { submit() }
                    .keyframeAnimator(initialValue: 0.0, trigger: shakes) { v, x in v.offset(x: x) } keyframes: { _ in
                        KeyframeTrack { CubicKeyframe(10, duration: 0.07); CubicKeyframe(-9, duration: 0.08); CubicKeyframe(6, duration: 0.08); SpringKeyframe(0, duration: 0.3, spring: .bouncy) }
                    }
                if !signingUp {
                    Button("Forgot your password?") { forgot() }.font(.bright(14, .semibold)).frame(maxWidth: .infinity)
                }
                HStack { line; Text("or").font(.bright(13)).foregroundStyle(Color.soft); line }
                SignInWithAppleButton(signingUp ? .signUp : .signIn) { r in
                    nonce = UUID().uuidString + UUID().uuidString
                    r.requestedScopes = [.fullName, .email]
                    r.nonce = SHA256.hash(data: Data(nonce.utf8)).map { String(format: "%02x", $0) }.joined()
                } onCompletion: { apple($0) }
                    .signInWithAppleButtonStyle(.black).frame(height: 54).clipShape(.rect(cornerRadius: 18, style: .continuous))
                Button { google() } label: {
                    HStack(spacing: 10) { Image("GoogleG").resizable().frame(width: 20, height: 20); Text("Continue with Google") }
                        .font(.bright(17, .semibold)).foregroundStyle(Color.ink).frame(maxWidth: .infinity, minHeight: 54)
                        .background(.white, in: .rect(cornerRadius: 18, style: .continuous)).shadow(color: .ink.opacity(0.07), radius: 10, y: 4)
                }.buttonStyle(.bouncy)
                Text("By continuing you agree to our [Terms](https://brightsite.app/terms.html) and [Privacy Policy](https://brightsite.app/terms.html#privacy).")
                    .font(.bright(13)).foregroundStyle(Color.soft).frame(maxWidth: .infinity).multilineTextAlignment(.center)
            }
            .padding(.horizontal, 24).padding(.bottom, 30).disabled(busy)
        }
        .scrollDismissesKeyboard(.interactively).scrollBounceBehavior(.basedOnSize)
        .sensoryFeedback(.error, trigger: shakes)
        .animation(.bouncy, value: note)
    }

    private var line: some View { Rectangle().fill(Color.ink.opacity(0.1)).frame(height: 1) }

    private func mode(_ title: String, _ value: Bool) -> some View {
        Button { withAnimation(.pop) { signingUp = value; note = "" } } label: {
            Text(title).font(.bright(15, .bold)).foregroundStyle(signingUp == value ? Color.ink : .soft)
                .frame(maxWidth: .infinity, minHeight: 42)
                .background { if signingUp == value { Capsule().fill(.white).shadow(color: .ink.opacity(0.1), radius: 6, y: 2).matchedGeometryEffect(id: "mode", in: pill) } }
                .contentShape(.capsule)
        }.buttonStyle(.plain).sensoryFeedback(.selection, trigger: signingUp)
        .accessibilityAddTraits(signingUp == value ? .isSelected : [])
    }

    private func fail(_ text: String) { note = text; shakes += 1 }

    private func run(_ work: @escaping () async throws -> Void) {
        busy = true; note = ""
        Task {
            defer { busy = false }
            do { try await work(); await store.start() }
            catch let e as APIError {
                let m = e.message.lowercased()
                fail(m.contains("invalid login") ? "That email or password isn’t right." : m.contains("already registered") ? "That email already has an account. Try logging in." : e.message)
            }
            catch let e as ASWebAuthenticationSessionError where e.code == .canceledLogin {}
            catch { fail("Couldn’t connect. Check your internet and try again.") }
        }
    }

    private func submit() {
        let mail = email.trimmingCharacters(in: .whitespaces).lowercased()
        guard mail.wholeMatch(of: /[a-z0-9._%+\-]+@([a-z0-9\-]+\.)+[a-z]{2,}/) != nil else { fail("Enter your email, like name@example.com."); return }
        guard password.count >= (signingUp ? 8 : 1) else { fail(signingUp ? "Use at least 8 characters for your password." : "Enter your password."); return }
        if signingUp, let better = Self.typo(mail), typoShown != mail { typoShown = mail; fail("Did you mean \(better)? If not, press the button again."); return }
        run { signingUp ? try await store.api.signUp(email: mail, password: password) : try await store.api.logIn(email: mail, password: password) }
    }

    static func typo(_ mail: String) -> String? {
        let parts = mail.split(separator: "@"); guard parts.count == 2 else { return nil }
        let slips = ["gmial.com": "gmail.com", "gmai.com": "gmail.com", "gamil.com": "gmail.com", "gmail.co": "gmail.com", "gmail.con": "gmail.com", "gnail.com": "gmail.com", "hotmial.com": "hotmail.com", "hotmail.con": "hotmail.com", "hotmai.com": "hotmail.com", "outlok.com": "outlook.com", "outlook.con": "outlook.com", "yaho.com": "yahoo.com", "yahoo.con": "yahoo.com", "iclod.com": "icloud.com", "icloud.con": "icloud.com"]
        return slips[String(parts[1])].map { "\(parts[0])@\($0)" }
    }

    private func forgot() {
        let mail = email.trimmingCharacters(in: .whitespaces).lowercased()
        guard mail.contains("@") else { fail("Type your email above first."); return }
        Task { try? await store.api.sendPasswordReset(email: mail); withAnimation { note = "If that email has an account, a reset link is on its way." } }
    }

    private func google() {
        run { try await store.api.finishGoogle(try await web.authenticate(using: API.googleURL, callbackURLScheme: API.callbackScheme)) }
    }

    private func apple(_ result: Result<ASAuthorization, Error>) {
        switch result {
        case .failure(let e): if (e as? ASAuthorizationError)?.code != .canceled { fail("Apple sign-in didn’t work. Please try again.") }
        case .success(let a):
            guard let c = a.credential as? ASAuthorizationAppleIDCredential, let t = c.identityToken.flatMap({ String(data: $0, encoding: .utf8) }) else { fail("Apple sign-in didn’t work. Please try again."); return }
            // Apple only shares the name the very first time, so keep it for the builder.
            let name = [c.fullName?.givenName, c.fullName?.familyName].compactMap { $0 }.joined(separator: " ")
            if !name.isEmpty { UserDefaults.standard.set(name, forKey: "apple-name") }
            run { try await store.api.logInWithApple(token: t, nonce: nonce) }
        }
    }
}

struct NameView: View {
    @Environment(Store.self) private var store
    @State private var name = ""
    @State private var busy = false
    @State private var note = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Spacer()
            Image(systemName: "storefront.fill").font(.system(size: 46)).foregroundStyle(Color.brand).symbolEffect(.bounce, options: .nonRepeating)
            Text("What’s your business called?").font(.bright(32, .heavy)).foregroundStyle(Color.ink)
            Field(label: "Business name", prompt: "e.g. Sisko Hair", text: $name, content: .organizationName, caps: .words)
            if !note.isEmpty { Text(note).font(.bright(14, .semibold)).foregroundStyle(Color.danger) }
            BigButton(title: "Continue", busy: busy) {
                guard name.contains(where: \.isLetter) || name.contains(where: \.isNumber) else { return }
                busy = true
                Task {
                    defer { busy = false }
                    do {
                        try await store.createBusiness(name: name)
                        if let full = UserDefaults.standard.string(forKey: "apple-name") { store.form.fullName = full; UserDefaults.standard.removeObject(forKey: "apple-name") }
                    } catch { note = (error as? APIError)?.message ?? "Couldn’t connect. Check your internet and try again." }
                }
            }.opacity(name.trimmingCharacters(in: .whitespaces).isEmpty ? 0.45 : 1).animation(.smooth, value: name.isEmpty)
            Spacer(); Spacer()
            Button("Log out") { store.api.signOut() }.font(.bright(14, .semibold)).foregroundStyle(Color.soft).buttonStyle(.plain).frame(maxWidth: .infinity)
        }.padding(24)
    }
}
