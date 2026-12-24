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
            Task { try? await Task.sleep(for: .seconds(3)); party = false }
        }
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
    @Environment(\.openURL) private var openURL
    @State private var open: Step?
    @State private var stats = false
    @State private var asking = false
    @State private var busy = false
    @State private var note = ""
    @Namespace private var zoom

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    HStack(alignment: .center) {
                        Text(store.form.name.isEmpty ? "Your website" : store.form.name).font(.bright(28, .heavy)).foregroundStyle(Color.ink).lineLimit(2).minimumScaleFactor(0.7)
                        Spacer(minLength: 10)
                        StagePill(stage: store.stage)
                    }.padding(.top, 8)
                    if store.needsSending { sendCard.transition(.scale(scale: 0.9).combined(with: .opacity)) }
                    if let url = store.previewURL { SiteCard(url: url, live: store.live).transition(.scale(scale: 0.9).combined(with: .opacity)) }
                    else if store.sent { buildingCard }
                    if store.previewURL != nil { controls }
                    if !note.isEmpty { Text(note).font(.bright(14, .semibold)).foregroundStyle(Color.danger) }
                    SectionList(title: "Your details", open: $open, zoom: zoom)
                }
                .padding(.horizontal, 20).padding(.bottom, 30)
            }
            .background(Backdrop())
            .refreshable { await store.refresh() }
            .toolbar(.hidden, for: .navigationBar)
            .sheet(item: $open) { SectionSheet(step: $0).environment(store).presentationCornerRadius(32).navigationTransition(.zoom(sourceID: $0, in: zoom)) }
            .sheet(isPresented: $stats) { StatsSheet().environment(store).presentationDetents([.large]).presentationCornerRadius(32) }
            .confirmationDialog("Take your website offline?", isPresented: $asking, titleVisibility: .visible) {
                Button("Take offline", role: .destructive) { toggle(false) }
            } message: { Text("Visitors won’t be able to see it until you put it back online.") }
            .sensoryFeedback(.success, trigger: store.live) { $1 }
        }
    }

    private var sendCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(store.allDone ? "Ready to send" : "Finish your details").font(.bright(22, .heavy)).contentTransition(.opacity)
                    Text(store.allDone ? "Your designer will build your website from this." : "The more you add, the better your website will be.").font(.bright(15)).opacity(0.92)
                }
                Spacer()
                StrengthRing(value: store.strength)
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

    private var buildingCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: "hammer.fill").font(.system(size: 28)).foregroundStyle(Stage.building.color).symbolEffect(.wiggle, options: .repeat(.periodic(delay: 3)))
            Text("Your website is being built").font(.bright(21, .heavy)).foregroundStyle(Color.ink)
            Text("We’ll email you when it’s ready to review. You can still add to your details below.").font(.bright(15)).foregroundStyle(Color.soft)
        }.card(20)
    }

    private var controls: some View {
        VStack(spacing: 12) {
            if store.live {
                HStack(spacing: 12) {
                    SoftButton(title: "Analytics", icon: "chart.bar.fill") { stats = true }
                    SoftButton(title: busy ? "One moment…" : "Take offline", icon: "pause.fill") { asking = true }.disabled(busy)
                }
            } else if store.paying {
                BigButton(title: "Put my website online", icon: "bolt.fill", busy: busy) { toggle(true) }
            }
            SoftButton(title: "Ask for a change", icon: "pencil") { withAnimation(.bouncy) { store.tab = .messages } }
        }
    }

    private func send() {
        busy = true; note = ""
        Task { defer { busy = false }; do { try await store.sendToDesigner() } catch { note = "That didn’t send. Check your connection and try again." } }
    }
    private func toggle(_ on: Bool) {
        busy = true; note = ""
        Task { defer { busy = false }; do { try await store.setLive(on) } catch { note = (error as? APIError)?.message ?? "Couldn’t connect. Please try again." } }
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

struct StrengthRing: View {
    let value: Int
    @State private var drawn = 0.0
    var body: some View {
        ZStack {
            Circle().stroke(.white.opacity(0.25), lineWidth: 6)
            Circle().trim(from: 0, to: drawn).stroke(.white, style: .init(lineWidth: 6, lineCap: .round)).rotationEffect(.degrees(-90))
            Text("\(value)%").font(.bright(15, .heavy)).contentTransition(.numericText(value: Double(value)))
        }
        .frame(width: 62, height: 62)
        .onAppear { withAnimation(.spring(duration: 1, bounce: 0.25).delay(0.2)) { drawn = Double(value) / 100 } }
        .onChange(of: value) { withAnimation(.spring(duration: 0.8, bounce: 0.3)) { drawn = Double(value) / 100 } }
        .animation(.pop, value: value)
        .accessibilityElement(children: .ignore).accessibilityLabel("Website strength \(value) percent")
    }
}

struct SiteCard: View {
    @Environment(\.openURL) private var openURL
    let url: URL
    let live: Bool
    var body: some View {
        Button { openURL(url) } label: {
            VStack(spacing: 0) {
                GeometryReader { g in
                    WebPreview(url: url).frame(width: 390, height: 390 * g.size.height / g.size.width).scaleEffect(g.size.width / 390, anchor: .topLeading)
                }.frame(height: 340).clipped().allowsHitTesting(false)
                HStack {
                    Text(url.host() ?? "").lineLimit(1); Spacer()
                    Label(live ? "Visit" : "View preview", systemImage: "arrow.up.right")
                }.font(.bright(15, .bold)).foregroundStyle(Color.brandDeep).padding(16)
            }
            .background(.white).clipShape(.rect(cornerRadius: 26, style: .continuous)).shadow(color: .ink.opacity(0.08), radius: 18, y: 10)
        }.buttonStyle(Bouncy(scale: 0.97)).accessibilityLabel(live ? "Visit your website" : "View your preview")
    }
}

struct WebPreview: UIViewRepresentable {
    let url: URL
    func makeUIView(context: Context) -> WKWebView {
        let v = WKWebView(); v.scrollView.isScrollEnabled = false; v.load(URLRequest(url: url)); return v
    }
    func updateUIView(_ v: WKWebView, context: Context) {
        if context.coordinator.url != url { context.coordinator.url = url; if v.url != nil { v.load(URLRequest(url: url)) } }
    }
    func makeCoordinator() -> Box { Box(url) }
    final class Box { var url: URL; init(_ u: URL) { url = u } }
}
