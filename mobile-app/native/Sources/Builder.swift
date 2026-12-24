import SwiftUI
import PhotosUI

/// Automatic or BrightBuilder.
struct ChooseView: View {
    @Environment(Store.self) private var store
    @State private var shown = false
    @State private var auto = false
    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                Image("Logo").resizable().scaledToFit().frame(height: 20).padding(.top, 24).accessibilityLabel("BrightSite")
                Text("Welcome, \(store.form.name)").font(.bright(16, .bold)).foregroundStyle(Color.brand).padding(.top, 30)
                Text("How would you like to build your website?").font(.bright(29, .heavy)).foregroundStyle(Color.ink).multilineTextAlignment(.center)
                Text("You can change anything later.").font(.bright(16)).foregroundStyle(Color.soft).padding(.bottom, 10)
                choice(0) { auto = true } label: {
                    Image(systemName: "wand.and.stars").font(.system(size: 30)).foregroundStyle(Color.brand).symbolEffect(.bounce, value: shown)
                    Text("Automatic").font(.bright(23, .heavy))
                    Text("Share your Google, Facebook or website link and our designer builds it for you.").font(.bright(16))
                }
                choice(1) { store.startBuilder() } label: {
                    Image("BrightBuilder").resizable().scaledToFit().frame(height: 20).accessibilityLabel("BrightBuilder")
                    Text("Seven. Simple. Steps.").font(.bright(23, .heavy))
                    Text("Under 10 minutes. Enter your details, hours, services and photos yourself.").font(.bright(16))
                }
            }.padding(.horizontal, 24).padding(.bottom, 40)
        }
        .scrollBounceBehavior(.basedOnSize)
        .onAppear { shown = true }
        .sheet(isPresented: $auto) { AutoSheet().environment(store).presentationDetents([.large]).presentationCornerRadius(32) }
    }

    private func choice(_ i: Int, action: @escaping () -> Void, @ViewBuilder label: () -> some View) -> some View {
        Button(action: action) {
            VStack(spacing: 9) { label() }.multilineTextAlignment(.center).foregroundStyle(Color.ink).frame(maxWidth: .infinity).padding(.vertical, 12).card()
        }
        .buttonStyle(.bouncy)
        .offset(y: shown ? 0 : 70).opacity(shown ? 1 : 0)
        .animation(.bouncy(duration: 0.65, extraBounce: 0.1).delay(0.1 + Double(i) * 0.09), value: shown)
    }
}

struct AutoSheet: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var busy = false
    @State private var note = ""
    private var ready: Bool {
        func has(_ s: String) -> Bool { !s.trimmingCharacters(in: .whitespaces).isEmpty }
        return has(store.form.fullName) && (has(store.form.google) || has(store.form.facebook) || has(store.form.website))
    }
    var body: some View {
        @Bindable var store = store
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("Add your name and at least one link. Our designer will take it from there.").font(.bright(16)).foregroundStyle(Color.soft)
                    Field(label: "Full name", prompt: "e.g. Jane Smith", text: $store.form.fullName, content: .name, caps: .words)
                    Field(label: "Google Business link", optional: true, prompt: "https://g.page/your-business", text: $store.form.google, keyboard: .URL, caps: .never)
                    Field(label: "Facebook link", optional: true, prompt: "facebook.com/yourbusiness", text: $store.form.facebook, keyboard: .URL, caps: .never)
                    Field(label: "Existing website", optional: true, prompt: "yoursite.com", text: $store.form.website, keyboard: .URL, caps: .never)
                    if !note.isEmpty { Text(note).font(.bright(14, .semibold)).foregroundStyle(Color.danger) }
                    BigButton(title: "Send to designer", icon: "paperplane.fill", busy: busy) {
                        guard ready else { return }
                        busy = true
                        Task {
                            defer { busy = false }
                            do { try await store.sendToDesigner(); dismiss() } catch { note = "That didn’t send. Check your connection and try again." }
                        }
                    }.opacity(ready ? 1 : 0.45).animation(.smooth, value: ready)
                }.padding(24)
            }
            .background(Backdrop()).scrollDismissesKeyboard(.interactively)
            .navigationTitle("Share your links").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark") { dismiss() } } }
        }
    }
}

/// BrightBuilder: seven steps that spring sideways, a bar that fills, and Next always under the thumb.
struct BuilderView: View {
    @Environment(Store.self) private var store
    @State var step: Step
    @State private var forward = true
    @State private var busy = false
    @State private var note = ""

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 14) {
                HStack {
                    Button { back() } label: {
                        Label("Back", systemImage: "chevron.left").font(.bright(15, .bold)).foregroundStyle(Color.ink).padding(.horizontal, 15).frame(minHeight: 42).glass()
                    }.buttonStyle(.bouncy)
                    Spacer()
                    StrengthChip()
                }
                GeometryReader { g in
                    Capsule().fill(Color.brand.opacity(0.14)).overlay(alignment: .leading) {
                        Capsule().fill(LinearGradient(colors: [Color(hex: 0x5B9BFF), .brandDeep], startPoint: .leading, endPoint: .trailing))
                            .frame(width: g.size.width * CGFloat(step.number) / 7)
                    }
                }.frame(height: 7).accessibilityHidden(true)
            }.padding(.horizontal, 22).padding(.top, 10).padding(.bottom, 6)

            ZStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Step \(step.number) of 7").font(.bright(14, .bold)).foregroundStyle(Color.brand)
                        Text(step.title).font(.bright(29, .heavy)).foregroundStyle(Color.ink)
                        Text(step.hint).font(.bright(16)).foregroundStyle(Color.soft).padding(.bottom, 14)
                        StepFields(step: step)
                    }.padding(22).padding(.bottom, 20)
                }
                .scrollDismissesKeyboard(.interactively)
                .id(step)
                .transition(.asymmetric(insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity),
                                        removal: .move(edge: forward ? .leading : .trailing).combined(with: .opacity)))
            }
        }
        .background(Backdrop())
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 8) {
                if !note.isEmpty { Text(note).font(.bright(14, .semibold)).foregroundStyle(Color.danger) }
                BigButton(title: step == .reviews ? "Send to designer" : "Next", icon: step == .reviews ? "paperplane.fill" : nil, busy: busy) { next() }
            }
            .padding(.horizontal, 22).padding(.top, 18).padding(.bottom, 8)
            .background(LinearGradient(colors: [.canvas.opacity(0), .canvas], startPoint: .top, endPoint: .init(x: 0.5, y: 0.45)).ignoresSafeArea())
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: step)
    }

    private func next() {
        store.finish(step)
        let all = Step.allCases
        if step != .reviews { forward = true; withAnimation(.slide) { step = all[step.number] }; return }
        busy = true; note = ""
        Task {
            defer { busy = false }
            do { try await store.sendToDesigner() } catch { withAnimation(.bouncy) { note = "That didn’t send. Check your connection and try again." } }
        }
    }
    private func back() {
        guard step != .business else { withAnimation(.bouncy) { store.builderStep = nil }; return }
        forward = false
        withAnimation(.slide) { step = Step.allCases[step.number - 2] }
    }
}

/// One section on its own, opened from the list.
struct SectionSheet: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    let step: Step
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    Text(step.hint).font(.bright(16)).foregroundStyle(Color.soft).padding(.bottom, 14)
                    StepFields(step: step)
                }.padding(22)
            }
            .background(Backdrop()).scrollDismissesKeyboard(.interactively)
            .overlay(alignment: .bottom) { SavePill(saves: store.saves) }
            .navigationTitle(step.title).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { store.finish(step); dismiss() }.font(.bright(17, .bold)) }
            }
        }
    }
}

/// Floats at the bottom while someone edits: "Saved" shows briefly, a failed save stays until it works.
struct SavePill: View {
    @Environment(Store.self) private var store
    @State private var show = false
    @State private var seen: Int
    init(saves: Int) { _seen = State(initialValue: saves) }
    var body: some View {
        ZStack {
            if show { SaveNote().fixedSize().padding(.horizontal, 16).frame(minHeight: 40).background(.white, in: .capsule).shadow(color: .ink.opacity(0.12), radius: 10, y: 4).transition(.move(edge: .bottom).combined(with: .opacity)) }
        }
        .padding(.bottom, 12)
        .onChange(of: store.saveState) { _, now in if now == .failed { withAnimation(.bouncy) { show = true } } }
        .task(id: store.saves) {
            if store.saves == seen { return }
            seen = store.saves
            withAnimation(.bouncy) { show = true }
            try? await Task.sleep(for: .seconds(1.8))
            if !Task.isCancelled, store.saveState != .failed { withAnimation(.smooth) { show = false } }
        }
    }
}

struct SaveNote: View {
    @Environment(Store.self) private var store
    var body: some View {
        switch store.saveState {
        case .idle: EmptyView()
        case .saving: ProgressView().controlSize(.small)
        case .saved: Label("Saved", systemImage: "checkmark.circle.fill").labelStyle(.titleAndIcon).font(.bright(13, .semibold)).foregroundStyle(Color(hex: 0x177A43)).transition(.scale.combined(with: .opacity))
        case .failed: Button("Not saved. Retry") { Task { try? await store.save() } }.font(.bright(13, .bold)).foregroundStyle(Color.danger)
        }
    }
}

struct StrengthChip: View {
    @Environment(Store.self) private var store
    var body: some View {
        Strength(value: store.strength) { shown, pops in
            HStack(spacing: 6) {
                Image(systemName: "bolt.fill").symbolEffect(.bounce, value: pops)
                Text("Strength").font(.bright(14, .bold))
                PopNumber(shown: shown, pops: pops, size: 14)
            }
            .foregroundStyle(Color.brandDeep).padding(.horizontal, 14).frame(minHeight: 38)
            .background { GeometryReader { g in Color.tint.overlay(alignment: .leading) { Color.brand.opacity(0.2).frame(width: g.size.width * Double(shown) / 100) } }.clipShape(.capsule) }
        }
    }
}

struct StepFields: View {
    @Environment(Store.self) private var store
    let step: Step
    var body: some View {
        switch step {
        case .business: BusinessFields()
        case .details: DetailFields()
        case .hours: HoursFields()
        case .prices: ServiceFields()
        case .media: PhotoFields()
        case .extras: ExtraFields()
        case .reviews: ReviewFields()
        }
    }
}

private struct BusinessFields: View {
    @Environment(Store.self) private var store
    @State private var asking = false
    @State private var other = ""
    var body: some View {
        @Bindable var store = store
        VStack(alignment: .leading, spacing: 14) {
            Field(label: "Full name", prompt: "e.g. Jane Smith", text: $store.form.fullName, content: .name, caps: .words)
            Tick(title: "Display full name on website", on: $store.form.showFullName)
            Field(label: "Email", prompt: "you@email.com", text: $store.form.ownerEmail, keyboard: .emailAddress, content: .emailAddress, caps: .never)
            Tick(title: "Same as business email", on: $store.form.sameEmail)
            Field(label: "Business name", prompt: "Your business name", text: $store.form.name, content: .organizationName, caps: .words)
            Text("Business type").font(.bright(14, .semibold)).foregroundStyle(Color.soft)
            Flow {
                ForEach(Form.types, id: \.self) { t in pill(t, on: store.form.type == t) { store.form.type = t } }
                let custom = !store.form.type.isEmpty && !Form.types.contains(store.form.type)
                pill(custom ? store.form.type : "Other", on: custom) { other = custom ? store.form.type : ""; asking = true }
            }
        }
        .onChange(of: store.form.ownerEmail) { old, new in if store.form.sameEmail { store.form.email = new } }
        .onChange(of: store.form.sameEmail) { _, on in if on { store.form.email = store.form.ownerEmail } }
        .alert("Your business type", isPresented: $asking) {
            TextField("e.g. Dog grooming", text: $other)
            Button("Cancel", role: .cancel) {}
            Button("Save") { let t = other.trimmingCharacters(in: .whitespaces); if !t.isEmpty { withAnimation(.pop) { store.form.type = t } } }
        }
        .sensoryFeedback(.selection, trigger: store.form.type)
    }
    private func pill(_ title: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button { withAnimation(.pop) { action() } } label: {
            Text(title).font(.bright(15, .semibold)).foregroundStyle(on ? .white : Color.ink).padding(.horizontal, 15).frame(minHeight: 42)
                .background(on ? Color.brand : .white, in: .capsule).shadow(color: on ? .brand.opacity(0.3) : .ink.opacity(0.05), radius: 6, y: 3)
                .scaleEffect(on ? 1.04 : 1)
        }.buttonStyle(.bouncy).accessibilityAddTraits(on ? .isSelected : [])
    }
}

private struct DetailFields: View {
    @Environment(Store.self) private var store
    var body: some View {
        @Bindable var store = store
        VStack(spacing: 16) {
            Field(label: "Email", prompt: "you@business.co.uk", text: $store.form.email, keyboard: .emailAddress, content: .emailAddress, caps: .never)
            Field(label: "Phone", optional: true, prompt: "e.g. 07700 900123", text: $store.form.phone, keyboard: .phonePad, content: .telephoneNumber)
            Field(label: "Address", optional: true, prompt: "e.g. 12 High Street, London", text: $store.form.address, content: .fullStreetAddress, caps: .words)
            Field(label: "Instagram", optional: true, prompt: "@yourbusiness", text: $store.form.instagram, caps: .never)
            Field(label: "Google Business link", optional: true, prompt: "https://g.page/your-business", text: $store.form.google, keyboard: .URL, caps: .never)
            Field(label: "Facebook", optional: true, prompt: "facebook.com/yourbusiness", text: $store.form.facebook, keyboard: .URL, caps: .never)
            Field(label: "Existing website", optional: true, prompt: "yoursite.com", text: $store.form.website, keyboard: .URL, caps: .never)
        }
    }
}

private struct HoursFields: View {
    @Environment(Store.self) private var store
    var body: some View {
        @Bindable var store = store
        VStack(spacing: 0) {
            ForEach($store.form.hours, id: \.day) { $d in
                HStack(spacing: 8) {
                    Text(d.day.prefix(3)).font(.bright(16, .bold)).foregroundStyle(Color.ink).frame(width: 44, alignment: .leading).accessibilityLabel(d.day)
                    Spacer(minLength: 0)
                    if d.open {
                        HStack(spacing: 4) {
                            time($d.from, "\(d.day) opens"); Text("–").foregroundStyle(Color.soft); time($d.to, "\(d.day) closes")
                        }.transition(.scale(scale: 0.7, anchor: .trailing).combined(with: .opacity))
                    } else { Text("Closed").font(.bright(15)).foregroundStyle(Color.soft).transition(.opacity) }
                    Toggle(d.day, isOn: Binding(get: { d.open }, set: { on in
                        withAnimation(.pop) {
                            store.form.hoursEdited = true; d.open = on
                            if on, d.from.isEmpty { d.from = "9:00am"; d.to = "6:00pm" }
                        }
                    })).labelsHidden().tint(.brand)
                }.frame(minHeight: 60)
                if d.day != "Sunday" { Divider() }
            }
        }.card(14)
    }

    /// The saved value stays text ("9:00am"), the same as the website; the phone shows Apple's time wheel.
    private func time(_ text: Binding<String>, _ label: String) -> some View {
        DatePicker(label, selection: Binding(get: { Clock.date(text.wrappedValue) }, set: { text.wrappedValue = Clock.text($0); store.form.hoursEdited = true }), displayedComponents: .hourAndMinute)
            .labelsHidden().fixedSize()
    }
}

enum Clock {
    static func date(_ s: String) -> Date {
        var h = 9, m = 0
        if let x = s.lowercased().firstMatch(of: /(\d{1,2})(?:[:.](\d{2}))?\s*(am|pm)?/) {
            h = Int(x.1) ?? 9; m = x.2.flatMap { Int($0) } ?? 0
            if x.3 == "pm", h < 12 { h += 12 }
            if x.3 == "am", h == 12 { h = 0 }
        }
        return Calendar.current.date(bySettingHour: min(h, 23), minute: min(m, 59), second: 0, of: .now) ?? .now
    }
    static func text(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: d), h = c.hour ?? 0
        return String(format: "%d:%02d%@", h % 12 == 0 ? 12 : h % 12, c.minute ?? 0, h < 12 ? "am" : "pm")
    }
}

private struct ServiceFields: View {
    @Environment(Store.self) private var store
    @State private var editing: ServiceGroup?
    var body: some View {
        VStack(spacing: 12) {
            ForEach(store.form.services) { g in
                Button { editing = g } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(g.name).font(.bright(17, .bold)).foregroundStyle(Color.ink)
                            Text(g.items.prefix(3).map(\.name).joined(separator: ", ") + (g.items.count > 3 ? " and \(g.items.count - 3) more" : "")).font(.bright(14)).foregroundStyle(Color.soft).lineLimit(2).multilineTextAlignment(.leading)
                        }
                        Spacer(); Image(systemName: "chevron.right").font(.system(size: 13, weight: .bold)).foregroundStyle(Color.soft.opacity(0.5))
                    }.card(16)
                }.buttonStyle(.bouncy).transition(.scale(scale: 0.8).combined(with: .opacity))
            }
            SoftButton(title: "Add category", icon: "plus") { editing = ServiceGroup(items: [ServiceItem()]) }
        }
        .sheet(item: $editing) { g in
            CategorySheet(group: g, original: g, isNew: !store.form.services.contains { $0.id == g.id }) { new in
                withAnimation(.pop) {
                    if let i = store.form.services.firstIndex(where: { $0.id == g.id }) { if let new { store.form.services[i] = new } else { store.form.services.remove(at: i) } }
                    else if let new { store.form.services.append(new) }
                }
            }.presentationDetents([.large]).presentationCornerRadius(32)
        }
    }
}

/// Swiping one of these pop-ups away keeps what was typed. Only Cancel throws it away.
struct CategorySheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var settled = false
    @State var group: ServiceGroup
    let original: ServiceGroup
    let isNew: Bool
    let save: (ServiceGroup?) -> Void
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Field(label: "Category", prompt: "e.g. Massages", text: $group.name, caps: .words)
                    Text("Services").font(.bright(14, .semibold)).foregroundStyle(Color.soft)
                    ForEach($group.items) { $it in
                        VStack(spacing: 0) {
                            HStack {
                                TextField("Service name", text: $it.name).font(.bright(17, .semibold)).frame(minHeight: 44)
                                Button("Remove service", systemImage: "minus.circle.fill") { withAnimation(.pop) { group.items.removeAll { $0.id == it.id } } }
                                    .labelStyle(.iconOnly).font(.system(size: 20)).foregroundStyle(Color.soft.opacity(0.4)).buttonStyle(.bouncy)
                            }
                            Divider()
                            HStack { TextField("Price", text: $it.price).keyboardType(.numbersAndPunctuation); Divider().frame(height: 26); TextField("Time, e.g. 45 mins", text: $it.time) }.font(.bright(16)).frame(minHeight: 44)
                        }.card(12).transition(.scale(scale: 0.8).combined(with: .opacity))
                    }
                    SoftButton(title: "Add service", icon: "plus") { withAnimation(.pop) { group.items.append(ServiceItem()) } }
                    if !isNew { Button("Delete category", role: .destructive) { settled = true; save(nil); dismiss() }.font(.bright(15, .bold)).frame(maxWidth: .infinity, minHeight: 44) }
                }.padding(22)
            }
            .background(Backdrop()).scrollDismissesKeyboard(.interactively)
            .navigationTitle(isNew ? "New category" : "Edit category").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { settled = true; dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { keep(); dismiss() }.disabled(!group.items.contains { !blank($0.name) }) }
            }
        }
        .onDisappear { if group != original { keep() } }
    }
    private func blank(_ s: String) -> Bool { s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private func keep() {
        guard !settled else { return }
        settled = true
        var g = group
        g.items.removeAll { blank($0.name) && blank($0.price) && blank($0.time) } // half-finished ones stay
        guard !g.items.isEmpty || !blank(g.name) else { return }
        if blank(g.name) { g.name = "Services" }
        save(g)
    }
}

private struct PhotoFields: View {
    @Environment(Store.self) private var store
    @State private var logo: PhotosPickerItem?
    @State private var hero: PhotosPickerItem?
    @State private var more: [PhotosPickerItem] = []
    @State private var working: Set<String> = []
    @State private var note = ""
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 3)
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                single("Logo", "A clear version of your logo", "logo", $logo, store.form.logo, fit: true) { store.form.logo = "" }
                single("Main photo", "The big image at the top", "hero", $hero, store.form.hero, fit: false) { store.form.hero = "" }
            }
            HStack {
                Text("Gallery").font(.bright(17, .bold)).foregroundStyle(Color.ink); Spacer()
                Text("\(store.form.gallery.count) of \(Form.maxPhotos)").font(.bright(14)).foregroundStyle(Color.soft).contentTransition(.numericText())
            }
            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(store.form.gallery, id: \.self) { u in
                    Color.white.aspectRatio(1, contentMode: .fit).overlay { Photo(url: u) }.clipShape(.rect(cornerRadius: 18, style: .continuous))
                        .contentShape(.contextMenuPreview, .rect(cornerRadius: 18, style: .continuous))
                        .contextMenu { Button("Remove photo", systemImage: "trash", role: .destructive) { withAnimation(.pop) { store.form.gallery.removeAll { $0 == u } } } }
                        .overlay(alignment: .topTrailing) { remove { store.form.gallery.removeAll { $0 == u } } }
                        .transition(.scale.combined(with: .opacity))
                }
                if store.form.gallery.count < Form.maxPhotos {
                    PhotosPicker(selection: $more, maxSelectionCount: Form.maxPhotos - store.form.gallery.count, matching: .images) {
                        RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.tint).aspectRatio(1, contentMode: .fit)
                            .overlay { if working.contains("gallery") { ProgressView() } else { Image(systemName: "plus").font(.system(size: 24, weight: .semibold)).foregroundStyle(Color.brand) } }
                    }.buttonStyle(.bouncy).disabled(working.contains("gallery")).accessibilityLabel("Add photos")
                }
            }
            if !note.isEmpty { Text(note).font(.bright(14, .semibold)).foregroundStyle(Color.danger) }
        }
        .onChange(of: logo) { _, item in if let item { add([item], "logo") { store.form.logo = $0 }; logo = nil } }
        .onChange(of: hero) { _, item in if let item { add([item], "hero") { store.form.hero = $0 }; hero = nil } }
        .onChange(of: more) { _, items in if !items.isEmpty { add(items, "gallery") { store.form.gallery.append($0) }; more = [] } }
        .sensoryFeedback(.success, trigger: store.form.gallery.count) { $1 > $0 }
    }

    private func add(_ items: [PhotosPickerItem], _ kind: String, done: @escaping (String) -> Void) {
        withAnimation { _ = working.insert(kind); note = "" }
        Task {
            var failed = 0
            for item in items {
                do {
                    guard let data = try await item.loadTransferable(type: Data.self) else { failed += 1; continue }
                    let url = try await store.upload(data, kind: kind)
                    withAnimation(.pop) { done(url) }
                } catch { failed += 1 }
            }
            withAnimation { _ = working.remove(kind); if failed > 0 { note = "\(failed) photo\(failed == 1 ? "" : "s") couldn’t upload. Please try again." } }
        }
    }

    private func single(_ title: String, _ sub: String, _ kind: String, _ pick: Binding<PhotosPickerItem?>, _ url: String, fit: Bool, clear: @escaping () -> Void) -> some View {
        PhotosPicker(selection: pick, matching: .images) {
            RoundedRectangle(cornerRadius: 20, style: .continuous).fill(url.isEmpty ? Color.tint : .white).frame(height: 132)
                .overlay {
                    if working.contains(kind) { ProgressView() }
                    else if !url.isEmpty { Photo(url: url, fit: fit).padding(fit ? 12 : 0) }
                    else {
                        VStack(spacing: 4) {
                            Image(systemName: "plus").font(.system(size: 20, weight: .semibold)).foregroundStyle(Color.brand)
                            Text(title).font(.bright(16, .bold)).foregroundStyle(Color.ink)
                            Text(sub).font(.bright(12)).foregroundStyle(Color.soft).multilineTextAlignment(.center)
                        }.padding(8)
                    }
                }.clipShape(.rect(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(.bouncy).accessibilityLabel(url.isEmpty ? "Add \(title.lowercased())" : "Change \(title.lowercased())")
        .overlay(alignment: .topTrailing) { if !url.isEmpty { remove(clear) } }
    }

    private func remove(_ action: @escaping () -> Void) -> some View {
        Button("Remove photo", systemImage: "xmark") { withAnimation(.pop) { action() } }
            .labelStyle(.iconOnly).font(.system(size: 11, weight: .heavy)).foregroundStyle(.white).frame(width: 26, height: 26).background(.black.opacity(0.55), in: .circle)
            .padding(6).contentShape(.rect).buttonStyle(.bouncy)
    }
}

struct Photo: View {
    let url: String
    var fit = false
    var body: some View {
        AsyncImage(url: URL(string: url), transaction: .init(animation: .smooth)) { p in
            switch p {
            case .success(let i): i.resizable().aspectRatio(contentMode: fit ? .fit : .fill)
            case .failure: Image(systemName: "photo").foregroundStyle(Color.soft.opacity(0.4))
            default: ProgressView()
            }
        }
    }
}

private struct ExtraFields: View {
    @Environment(Store.self) private var store
    @State private var editing: Offer?
    var body: some View {
        @Bindable var store = store
        VStack(alignment: .leading, spacing: 16) {
            ForEach(store.form.offers) { o in
                Button { editing = o } label: {
                    VStack(alignment: .leading, spacing: 4) { Text(o.name).font(.bright(17, .bold)).foregroundStyle(Color.ink); if !o.value.isEmpty { Text(o.value).font(.bright(14)).foregroundStyle(Color.soft) } }.card(16)
                }.buttonStyle(.bouncy).transition(.scale(scale: 0.8).combined(with: .opacity))
            }
            SoftButton(title: "Add offer", icon: "plus") { editing = Offer() }
            Toggle(isOn: $store.form.contactForm.animation(.pop)) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Add a contact form").font(.bright(17, .bold)).foregroundStyle(Color.ink)
                    Text("Messages will arrive in your BrightSite dashboard.").font(.bright(14)).foregroundStyle(Color.soft)
                }
            }.tint(.brand).card()
            Text("Notes").font(.bright(14, .semibold)).foregroundStyle(Color.soft)
            TextField("Add any notes for your designer. Paste in any info or descriptions you want included.", text: $store.form.notes, axis: .vertical)
                .font(.bright(17)).lineLimit(6...).card(16).accessibilityLabel("Notes")
        }
        .sheet(item: $editing) { o in
            ItemSheet(title: "Offer", labels: ["Offer", "Details"], prompts: ["e.g. New customers", "e.g. 10% off your first visit"], values: [o.name, o.value], original: [o.name, o.value], isNew: !store.form.offers.contains { $0.id == o.id }) { v in
                withAnimation(.pop) {
                    let i = store.form.offers.firstIndex { $0.id == o.id }
                    if let v { let n = Offer(id: o.id, name: v[0], value: v[1]); if let i { store.form.offers[i] = n } else { store.form.offers.append(n) } } else if let i { store.form.offers.remove(at: i) }
                }
            }
        }
    }
}

private struct ReviewFields: View {
    @Environment(Store.self) private var store
    @State private var editing: Review?
    var body: some View {
        @Bindable var store = store
        VStack(alignment: .leading, spacing: 16) {
            ForEach(store.form.reviews) { r in
                Button { editing = r } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 2) { ForEach(0..<5, id: \.self) { _ in Image(systemName: "star.fill") } }.font(.system(size: 12)).foregroundStyle(Color(hex: 0xF59E0B)).accessibilityHidden(true)
                        if !r.title.isEmpty { Text(r.title).font(.bright(17, .bold)).foregroundStyle(Color.ink) }
                        if !r.text.isEmpty { Text(r.text).font(.bright(15)).foregroundStyle(Color.soft).lineLimit(4).multilineTextAlignment(.leading) }
                        if !r.name.isEmpty { Text(r.name).font(.bright(13, .semibold)).foregroundStyle(Color.soft) }
                    }.card(16)
                }.buttonStyle(.bouncy).transition(.scale(scale: 0.8).combined(with: .opacity))
            }
            SoftButton(title: "Add review", icon: "plus") { editing = Review() }
            Field(label: "Link to your reviews", optional: true, prompt: "Trustpilot, Google or another site", text: $store.form.reviewLink, keyboard: .URL, caps: .never)
        }
        .sheet(item: $editing) { r in
            ItemSheet(title: "Review", labels: ["Title", "What they said", "Their name"], prompts: ["e.g. Best haircut in town", "Paste the review here", "e.g. Sarah"], values: [r.title, r.text, r.name], original: [r.title, r.text, r.name], isNew: !store.form.reviews.contains { $0.id == r.id }) { v in
                withAnimation(.pop) {
                    let i = store.form.reviews.firstIndex { $0.id == r.id }
                    if let v { let n = Review(id: r.id, title: v[0], text: v[1], name: v[2]); if let i { store.form.reviews[i] = n } else { store.form.reviews.append(n) } } else if let i { store.form.reviews.remove(at: i) }
                }
            }
        }
    }
}

struct ItemSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var settled = false
    let title: String
    let labels: [String]
    let prompts: [String]
    @State var values: [String]
    let original: [String]
    let isNew: Bool
    let save: ([String]?) -> Void
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    ForEach(labels.indices, id: \.self) { i in Field(label: labels[i], prompt: prompts[i], text: $values[i]) }
                    if !isNew { Button("Delete", role: .destructive) { settled = true; save(nil); dismiss() }.font(.bright(15, .bold)).frame(minHeight: 44) }
                }.padding(22)
            }
            .background(Backdrop()).navigationTitle(isNew ? "Add \(title.lowercased())" : "Edit \(title.lowercased())").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { settled = true; dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { keep(); dismiss() }.disabled(tidy.prefix(2).allSatisfy(\.isEmpty)) }
            }
        }
        .onDisappear { if values != original { keep() } }
        .presentationDetents([.medium, .large]).presentationCornerRadius(32)
    }
    private var tidy: [String] { values.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) } }
    private func keep() {
        guard !settled else { return }
        settled = true
        if !tidy.allSatisfy(\.isEmpty) { save(tidy) }
    }
}
