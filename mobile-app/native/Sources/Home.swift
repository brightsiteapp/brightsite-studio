import SwiftUI
import WebKit

struct HomeView: View {
    @Environment(Store.self) private var store
    @State private var party = false
    var body: some View {
        @Bindable var store = store
        TabView(selection: $store.tab) {
            Tab("Website", systemImage: "macwindow", value: Store.Tab.website) { WebsiteTab().environment(store) }
            Tab("Messages", systemImage: "bubble.left.and.bubble.right.fill", value: Store.Tab.messages) { MessagesTab().environment(store) }
                .badge(store.unread ? 1 : 0)
            Tab("Account", systemImage: "person.fill", value: Store.Tab.account) { AccountTab().environment(store) }
        }
        .sensoryFeedback(.selection, trigger: store.tab)
        .fullScreenCover(item: $store.builderStep) { BuilderView(step: $0).environment(store) }
        .overlay { if party { Confetti() } }
        .sensoryFeedback(.success, trigger: party) { $1 }
        .onChange(of: store.sentCelebration) { _, on in
            guard on else { return }
            store.sentCelebration = false; party = true
            Task { try? await Task.sleep(for: .seconds(3)); party = false; await Push.shared.ask() } // they've just sent their details, so they know what they'd hear about
        }
        .task { if !store.needsSending { await Push.shared.ask() } }
        .onChange(of: Push.shared.tap, initial: true) { _, t in
            guard let t else { return }
            Push.shared.tap = nil
            Task { await store.open(t) }
        }
        .onChange(of: Push.shared.arrived) { Task { await store.refresh() } }
        // New messages and a finished preview show up without reopening the app.
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(store.tab == .messages ? 4 : 20))
                if !Task.isCancelled { await store.loadMessages() }
            }
        }
    }
}

struct WebsiteTab: View {
    @Environment(Store.self) private var store
    @State private var open: Step?
    @State private var busy = false
    @State private var note = ""
    @Namespace private var zoom

    var body: some View {
        VStack(spacing: 14) {
            HStack {
                Image("Logo").resizable().scaledToFit().frame(width: 150).accessibilityLabel("BrightSite")
                Spacer(minLength: 10)
                StagePill(stage: store.stage)
            }.padding(.horizontal, 20).padding(.top, 8)
            // Until the details are sent there's no website to look at, so the list is the page. After that it's the preview.
            if store.needsSending { details.transition(.blurReplace) } else { SiteStage().transition(.blurReplace) }
        }
        .background(Backdrop())
        .sheet(item: $open) { SectionSheet(step: $0).environment(store).presentationCornerRadius(32).navigationTransition(.zoom(sourceID: $0, in: zoom)) }
        .task {
            while !Task.isCancelled { try? await Task.sleep(for: .seconds(20)); if !Task.isCancelled { await store.refresh() } }
        }
    }

    private var details: some View {
        ScrollView {
            VStack(spacing: 16) {
                sendCard
                if !note.isEmpty { Text(note).font(.bright(14, .semibold)).foregroundStyle(Color.danger) }
                SectionList(title: "Your details", open: $open, zoom: zoom)
            }.padding(.horizontal, 20).padding(.bottom, 30)
        }.refreshable { await store.refresh() }
    }

    private var sendCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(store.allDone ? "Ready to send" : "Finish your details").font(.bright(22, .heavy)).contentTransition(.opacity)
                    Text(store.allDone ? "Your designer will build your website from this." : "The more you add, the better your website will be.").font(.bright(15)).opacity(0.92)
                }
                Spacer()
                StrengthRing(value: store.strength, held: open != nil || store.builderStep != nil)
            }
            if let tip = store.nextTip {
                Button { open = tip.step } label: {
                    HStack { Image(systemName: "bolt.fill"); Text("\(tip.tip) for +\(tip.points)%").contentTransition(.opacity); Spacer(); Image(systemName: "chevron.right").font(.system(size: 12, weight: .bold)) }
                        .font(.bright(14, .bold)).padding(.horizontal, 14).frame(minHeight: 44).background(.white.opacity(0.18), in: .rect(cornerRadius: 14, style: .continuous))
                }.buttonStyle(.bouncy)
            } else { Text("Brilliant, you’ve added everything we need.").font(.bright(14, .bold)) }
            Button {
                if store.allDone { send() } else { store.builderStep = Step.allCases.first { !store.done.contains($0) } ?? .business }
            } label: {
                Group { if busy { ProgressView().tint(.brand) } else { Label(store.allDone ? "Send to designer" : store.done.isEmpty ? "Start BrightBuilder" : "Continue", systemImage: store.allDone ? "paperplane.fill" : "arrow.right") } }
                    .font(.bright(16, .bold)).foregroundStyle(Color.brandDeep).frame(maxWidth: .infinity, minHeight: 50).background(.white, in: .rect(cornerRadius: 16, style: .continuous))
            }.buttonStyle(.bouncy).disabled(busy)
        }
        .foregroundStyle(.white).padding(20)
        .background(LinearGradient(colors: [Color(hex: 0x4B8FFA), .brandDeep], startPoint: .topLeading, endPoint: .bottomTrailing), in: .rect(cornerRadius: 26, style: .continuous))
        .shadow(color: .brandDeep.opacity(0.28), radius: 18, y: 10)
    }

    private func send() {
        busy = true; note = ""
        Task { defer { busy = false }; do { try await store.sendToDesigner() } catch { note = "That didn’t send. Check your connection and try again." } }
    }
}

/// The website itself: one row of buttons and a phone or desktop preview that fits the screen, so the page never scrolls.
/// Laid out like the web dashboard, and shared by customers and the admin.
struct SiteStage: View {
    @Environment(Store.self) private var store
    @Environment(\.openURL) private var openURL
    @State private var desktop = false
    @State private var editing = false
    @State private var stats = false
    @State private var asking = false
    @State private var busy = false
    @State private var note = ""
    @Namespace private var pick

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                mainButton
                Spacer(minLength: 0)
                HStack(spacing: 0) { size("iphone", "Phone view", false); size("desktopcomputer", "Desktop view", true) }
                    .padding(3).background(Color.ink.opacity(0.07), in: .rect(cornerRadius: 14, style: .continuous))
                Spacer(minLength: 0)
                Button { stats = true } label: { Image(systemName: "chart.bar.fill").foregroundStyle(Color.brand).frame(width: 44, height: 44).background(Color.ink.opacity(0.07), in: .rect(cornerRadius: 13, style: .continuous)) }
                    .buttonStyle(.bouncy).disabled(!canSeeStats).opacity(canSeeStats ? 1 : 0.4).accessibilityLabel("Analytics")
                Button { editing = true } label: { Label("Edit", systemImage: "square.and.pencil").foregroundStyle(Color.ink).padding(.horizontal, 12).frame(minHeight: 44).background(Color.ink.opacity(0.07), in: .rect(cornerRadius: 13, style: .continuous)) }.buttonStyle(.bouncy)
            }.font(.bright(15, .bold)).lineLimit(1).dynamicTypeSize(...DynamicTypeSize.large)
            HStack {
                if store.isClient { StagePill(stage: store.stage) }
                else { Text("Welcome, \(store.firstName)").font(.bright(17, .heavy)).foregroundStyle(Color.brand).lineLimit(1) }
                Spacer()
                if let url = store.previewURL {
                    Button { openURL(url) } label: { Label("Open", systemImage: "arrow.up.right").font(.bright(14, .bold)).foregroundStyle(Color.ink).padding(.horizontal, 14).frame(minHeight: 40).background(.white, in: .rect(cornerRadius: 12, style: .continuous)).shadow(color: .ink.opacity(0.06), radius: 6, y: 3) }.buttonStyle(.bouncy)
                }
            }.frame(minHeight: 40)
            if !note.isEmpty { Text(note).font(.bright(14, .semibold)).foregroundStyle(Color.danger) }
            GeometryReader { g in
                Group {
                    if desktop { browser(g.size).transition(.scale(scale: 0.85).combined(with: .opacity)) }
                    else { phone(g.size).transition(.scale(scale: 0.85).combined(with: .opacity)) }
                }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: desktop ? .top : .center)
            }
        }
        .padding(.horizontal, 20).padding(.bottom, 16)
        .sheet(isPresented: $editing) { EditSheet().environment(store).presentationCornerRadius(32) }
        .sheet(isPresented: $stats) { StatsSheet().environment(store).presentationDetents([.large]).presentationCornerRadius(32) }
        .confirmationDialog("Take your website offline?", isPresented: $asking, titleVisibility: .visible) {
            Button("Take offline", role: .destructive) { toggle(false) }
        } message: { Text("Visitors won’t be able to see it until you put it back online.") }
        .sensoryFeedback(.success, trigger: store.live) { $1 }
        .sensoryFeedback(.selection, trigger: desktop)
    }

    private var canSeeStats: Bool { store.live || store.isClient }

    @ViewBuilder private var mainButton: some View {
        if store.isClient {
            pill("Upload", filled: true) {
                var u = URLComponents(string: "https://brightsite.app/account/admin.html")!
                u.queryItems = [.init(name: "client", value: store.slug), .init(name: "upload", value: "1")]
                openURL(u.url!)
            }.accessibilityLabel("Upload their website")
        } else if store.live { pill("Take Offline", filled: false) { asking = true } }
        else { pill("Make Live", filled: true) { if store.paying { toggle(true) } else { dashboard() } }.disabled(store.previewURL == nil).opacity(store.previewURL == nil ? 0.45 : 1) }
    }
    private func pill(_ title: String, filled: Bool, _ tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            Text(title).opacity(busy ? 0 : 1).overlay { if busy { ProgressView().tint(filled ? .white : .brand) } }
                .foregroundStyle(filled ? .white : Color.soft).padding(.horizontal, 14).frame(minHeight: 44)
                .background(filled ? AnyShapeStyle(Color.brand.gradient) : AnyShapeStyle(.white), in: .capsule)
        }.buttonStyle(.bouncy).disabled(busy)
    }
    private func size(_ icon: String, _ label: String, _ value: Bool) -> some View {
        Button { withAnimation(.bouncy) { desktop = value } } label: {
            Image(systemName: icon).foregroundStyle(desktop == value ? Color.ink : Color.soft).frame(width: 38, height: 38)
                .background { if desktop == value { RoundedRectangle(cornerRadius: 11, style: .continuous).fill(.white).matchedGeometryEffect(id: "pick", in: pick) } }.contentShape(.rect)
        }.buttonStyle(.bouncy).accessibilityLabel(label).accessibilityAddTraits(desktop == value ? .isSelected : [])
    }

    /// A plain phone: the same thin edge all the way round.
    private func phone(_ room: CGSize) -> some View {
        let h = min(room.height, room.width / 0.48), w = h * 0.48, edge: CGFloat = 6, corner = w * 0.13
        return screen(CGSize(width: w - edge * 2, height: h - edge * 2), as: 390)
            .clipShape(.rect(cornerRadius: corner - edge, style: .continuous))
            .padding(edge).background(Color.ink, in: .rect(cornerRadius: corner, style: .continuous))
            .shadow(color: .ink.opacity(0.18), radius: 20, y: 10)
    }
    private func browser(_ room: CGSize) -> some View {
        let h = min(room.height, room.width * 0.78)
        return VStack(spacing: 0) {
            HStack(spacing: 6) {
                ForEach([0xFF5F57, 0xFEBC2E, 0x28C840] as [UInt32], id: \.self) { Circle().fill(Color(hex: $0)).frame(width: 9, height: 9) }
                Text(store.previewURL?.host() ?? "preview.brightsite.app").font(.bright(12)).foregroundStyle(.white.opacity(0.75)).lineLimit(1).frame(maxWidth: .infinity, minHeight: 20).background(.white.opacity(0.12), in: .rect(cornerRadius: 5))
            }.padding(.horizontal, 12).frame(height: 34).background(Color(hex: 0x2B2D30))
            screen(CGSize(width: room.width, height: h - 34), as: 1280)
        }.clipShape(.rect(cornerRadius: 16, style: .continuous)).shadow(color: .ink.opacity(0.15), radius: 18, y: 10)
    }
    @ViewBuilder private func screen(_ s: CGSize, as width: CGFloat) -> some View {
        if let url = store.previewURL {
            WebPreview(url: url).frame(width: width, height: width * s.height / s.width).scaleEffect(s.width / width, anchor: .topLeading).frame(width: s.width, height: s.height, alignment: .topLeading).background(.white).clipped()
        } else { Building(client: store.isClient).frame(width: s.width, height: s.height) }
    }

    private func toggle(_ on: Bool) {
        busy = true; note = ""
        Task { defer { busy = false }; do { try await store.setLive(on) } catch { note = (error as? APIError)?.message ?? "Couldn’t connect. Please try again." } }
    }
    /// Opens the Account tab of the web dashboard, never a payment page.
    static func accountPage(_ login: String?) -> URL {
        let safe = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        guard let link = login?.addingPercentEncoding(withAllowedCharacters: safe), let url = URL(string: "https://brightsite.app/account/callback.html#open=account&login=\(link)") else { return URL(string: "https://brightsite.app/account/login.html")! }
        return url
    }
    private func dashboard() {
        busy = true
        Task {
            defer { busy = false }
            let link = (try? await store.api.admin(["action": "web-login-link"]))?["url"] as? String
            openURL(Self.accountPage(link))
        }
    }
}

struct Building: View {
    let client: Bool
    @State private var glow = false
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        VStack(spacing: 10) {
            Image("LogoB").resizable().scaledToFit().frame(width: 62).shadow(color: .brand.opacity(glow ? 1 : 0.5), radius: glow ? 26 : 12).scaleEffect(glow ? 1.04 : 1).padding(.bottom, 12).accessibilityHidden(true)
            Text(client ? "Building the preview" : "Building your preview").font(.bright(19, .heavy)).foregroundStyle(.white)
            Text(client ? "Upload their website and it shows here." : "We’ll email you as soon as it’s ready to review.").font(.bright(14)).foregroundStyle(.white.opacity(0.7))
        }
        .multilineTextAlignment(.center).minimumScaleFactor(0.7).padding(18).frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RadialGradient(colors: [Color(hex: 0x1F3A68), Color(hex: 0x141B22)], center: .center, startRadius: 10, endRadius: 330))
        .onAppear { if !still { withAnimation(.easeInOut(duration: 1.8).repeatForever()) { glow = true } } }
    }
}

struct EditSheet: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var open: Step?
    @Namespace private var zoom
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 10) {
                        Strength(value: store.strength, held: open != nil) { shown, gain, pops in
                            VStack(spacing: 10) {
                                HStack { Text("Website strength").foregroundStyle(Color.ink); Spacer(); PopNumber(shown: shown, gain: gain, pops: pops, size: 19).foregroundStyle(Color.brandDeep) }.font(.bright(16, .bold))
                                GeometryReader { g in
                                    Capsule().fill(Color.brand.opacity(0.15))
                                        .overlay(alignment: .leading) { Capsule().fill(Color.brand.gradient).frame(width: max(10, g.size.width * Double(shown) / 100)) }.clipShape(.capsule)
                                }.frame(height: 10).accessibilityHidden(true)
                            }
                        }
                        if let t = store.nextTip { Text("\(t.tip) for +\(t.points)%").font(.bright(14)).foregroundStyle(Color.soft) }
                    }.card(16)
                    SectionList(title: store.isClient ? "Their details" : "Your details", open: $open, zoom: zoom)
                }.padding(20)
            }
            .background(Backdrop()).navigationTitle(store.isClient ? "Edit their website" : "Edit your website").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Close") { dismiss() }.font(.bright(17, .bold)) } }
            .sheet(item: $open) { SectionSheet(step: $0).environment(store).presentationCornerRadius(32).navigationTransition(.zoom(sourceID: $0, in: zoom)) }
        }
    }
}

struct SectionList: View {
    @Environment(Store.self) private var store
    let title: String
    @Binding var open: Step?
    let zoom: Namespace.ID
    @State private var shown = false
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack { Text(title).font(.bright(20, .heavy)).foregroundStyle(Color.ink); Spacer(); SaveNote() }.padding(.top, 8)
            ForEach(Array(Step.allCases.enumerated()), id: \.element) { i, step in
                let done = store.done.contains(step)
                Button { open = step } label: {
                    HStack(spacing: 14) {
                        Image(systemName: step.icon).font(.system(size: 17, weight: .semibold)).foregroundStyle(Color.brand)
                            .frame(width: 44, height: 44).background(Color.tint, in: .rect(cornerRadius: 14, style: .continuous))
                        Text(step.title).font(.bright(17, .bold)).foregroundStyle(Color.ink)
                        Spacer()
                        Text(done ? "Done" : "To do").font(.bright(13, .bold)).foregroundStyle(Color(hex: done ? 0x1A7446 : 0xB0432F))
                            .contentTransition(.numericText()).padding(.horizontal, 11).padding(.vertical, 6)
                            .background(Color(hex: done ? 0xE4F5EA : 0xFDEEEA), in: .capsule)
                    }.card(14)
                }
                .buttonStyle(.bouncy).matchedTransitionSource(id: step, in: zoom)
                .offset(y: shown ? 0 : 40).opacity(shown ? 1 : 0)
                .animation(.bouncy(duration: 0.55).delay(Double(i) * 0.05), value: shown)
                .scrollTransition { v, phase in v.scaleEffect(phase.isIdentity ? 1 : 0.94).opacity(phase.isIdentity ? 1 : 0.6) }
            }
        }
        .onAppear { shown = true }
    }
}

/// Remembers the last strength you saw. When it goes up the meter slides to the new score and the number pops.
/// While another screen covers it, it waits, so the moment isn't missed.
struct Strength<Content: View>: View {
    let value: Int
    var held = false
    @ViewBuilder let content: (_ shown: Int, _ gain: Int, _ pops: Int) -> Content
    @State private var shown: Int?
    @State private var gain = 0
    @State private var pops = 0
    var body: some View {
        content(shown ?? value, gain, pops)
            .onAppear { if shown == nil { shown = value } }
            .task(id: "\(value) \(held)") {
                guard !held, let old = shown, old != value else { return }
                try? await Task.sleep(for: .seconds(0.45)) // lets a closing screen get out of the way
                guard !Task.isCancelled else { return }
                gain = value - old
                withAnimation(.spring(duration: 0.8, bounce: 0.35)) { shown = value }
                if gain > 0 { pops += 1 }
            }
            .sensoryFeedback(.success, trigger: pops)
            .accessibilityElement(children: .ignore).accessibilityLabel("Website strength \(value) percent")
    }
}

struct PopNumber: View {
    let shown: Int
    let gain: Int
    let pops: Int
    let size: CGFloat
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        Text("\(shown)%").font(.bright(size, .heavy)).monospacedDigit().contentTransition(.numericText(value: Double(shown)))
            .keyframeAnimator(initialValue: 1.0, trigger: still ? 0 : pops) { v, s in v.scaleEffect(s) } keyframes: { _ in
                KeyframeTrack { CubicKeyframe(1.0, duration: 0.2); SpringKeyframe(1.55, duration: 0.2, spring: .snappy); SpringKeyframe(1.0, duration: 0.6, spring: .bouncy(extraBounce: 0.25)) }
            }
            .overlay {
                Text("+\(gain)%").font(.bright(size * 0.8, .heavy)).fixedSize()
                    .keyframeAnimator(initialValue: Rise(), trigger: still ? 0 : pops) { v, r in v.scaleEffect(r.scale).offset(y: r.y).opacity(r.opacity) } keyframes: { _ in
                        KeyframeTrack(\.y) { LinearKeyframe(-size * 0.6, duration: 0.25); CubicKeyframe(-size * 2.1, duration: 1.0) }
                        KeyframeTrack(\.scale) { LinearKeyframe(0.4, duration: 0.2); SpringKeyframe(1, duration: 0.5, spring: .bouncy) }
                        KeyframeTrack(\.opacity) { LinearKeyframe(0, duration: 0.2); LinearKeyframe(1, duration: 0.15); LinearKeyframe(1, duration: 0.5); LinearKeyframe(0, duration: 0.4) }
                    }.allowsHitTesting(false)
            }
    }
    struct Rise { var y: CGFloat = 0; var scale = 0.4; var opacity = 0.0 }
}

struct StrengthRing: View {
    let value: Int
    var held = false
    @State private var drawn = false
    var body: some View {
        Strength(value: value, held: held) { shown, gain, pops in
            ZStack {
                Circle().stroke(.white.opacity(0.25), lineWidth: 6)
                Circle().trim(from: 0, to: drawn ? Double(shown) / 100 : 0).stroke(.white, style: .init(lineWidth: 6, lineCap: .round)).rotationEffect(.degrees(-90))
                PopNumber(shown: shown, gain: gain, pops: pops, size: 15)
            }.frame(width: 62, height: 62)
        }
        .onAppear { withAnimation(.spring(duration: 1, bounce: 0.25).delay(0.2)) { drawn = true } }
    }
}

struct WebPreview: UIViewRepresentable {
    let url: URL
    func makeUIView(context: Context) -> WKWebView {
        let v = WKWebView(); v.scrollView.showsVerticalScrollIndicator = false; v.load(URLRequest(url: url)); return v
    }
    func updateUIView(_ v: WKWebView, context: Context) {
        if context.coordinator.url != url { context.coordinator.url = url; if v.url != nil { v.load(URLRequest(url: url)) } }
    }
    func makeCoordinator() -> Box { Box(url) }
    final class Box { var url: URL; init(_ u: URL) { url = u } }
}
