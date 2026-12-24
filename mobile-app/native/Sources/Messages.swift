import SwiftUI
import PhotosUI

struct MessagesTab: View {
    @Environment(Store.self) private var store
    @State private var text = ""
    @State private var photo: PhotosPickerItem?
    @State private var uploading = false
    @State private var note = ""
    @State private var editing: Message?
    @State private var sends = 0
    @FocusState private var typing: Bool

    private var name: String { !store.form.fullName.isEmpty ? store.form.fullName : store.form.name.isEmpty ? "Customer" : store.form.name }
    private var ready: Bool { !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        chat.onAppear { Push.shared.chatOpen = store.slug }
            .onDisappear { if Push.shared.chatOpen == store.slug { Push.shared.chatOpen = nil } }
    }
    private var chat: some View {
        ScrollView {
            LazyVStack(spacing: 10) {
                VStack(spacing: 6) {
                    Text(store.isClient ? String(name.prefix(1)).uppercased() : "T").font(.bright(24, .heavy)).foregroundStyle(.white).frame(width: 60, height: 60).background(Color.brand.gradient, in: .circle)
                    Text(store.isClient ? name : "Tom").font(.bright(20, .heavy)).foregroundStyle(Color.ink)
                    Text(store.isClient ? "Customer" : "Your designer").font(.bright(14)).foregroundStyle(Color.soft)
                }.padding(.vertical, 14)
                Bubble(message: Message(id: "welcome", mine: store.isClient, body: store.welcome, date: .now), showTime: false) { Button("Copy", systemImage: "doc.on.doc") { UIPasteboard.general.string = store.welcome } }
                ForEach(store.messages) { m in
                    Bubble(message: m) {
                        if m.imageURL == nil { Button("Copy", systemImage: "doc.on.doc") { UIPasteboard.general.string = m.body } }
                        if m.mine && !m.pending {
                            if m.imageURL == nil { Button("Edit", systemImage: "pencil") { editing = m; text = m.body; typing = true } }
                            Button("Delete", systemImage: "trash", role: .destructive) { delete(m) }
                        }
                    }
                        .transition(.asymmetric(insertion: .scale(scale: 0.5, anchor: m.mine ? .bottomTrailing : .bottomLeading).combined(with: .opacity), removal: .scale(scale: 0.8).combined(with: .opacity)))
                }
            }.padding(.horizontal, 16).padding(.bottom, 12)
        }
        .defaultScrollAnchor(.bottom, for: .sizeChanges)
        .defaultScrollAnchor(.bottom, for: .initialOffset)
        .scrollDismissesKeyboard(.interactively)
        .background(Backdrop())
        .safeAreaInset(edge: .bottom) { composer }
        .task { await store.loadMessages() }
        .onChange(of: photo) { _, item in if let item { photo = nil; attach(item) } }
        .sensoryFeedback(.impact(weight: .medium), trigger: sends)
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 6) {
            if editing != nil {
                HStack { Label("Editing message", systemImage: "pencil"); Spacer(); Button("Cancel") { withAnimation(.pop) { editing = nil; text = "" } } }
                    .font(.bright(13, .bold)).foregroundStyle(Color.brandDeep).padding(.horizontal, 8).transition(.move(edge: .bottom).combined(with: .opacity))
            }
            if !note.isEmpty { Text(note).font(.bright(13, .semibold)).foregroundStyle(Color.danger).padding(.horizontal, 8) }
            HStack(alignment: .bottom, spacing: 8) {
                PhotosPicker(selection: $photo, matching: .images) {
                    Group { if uploading { ProgressView() } else { Image(systemName: "plus").font(.system(size: 19, weight: .semibold)) } }
                        .foregroundStyle(Color.ink).frame(width: 46, height: 46).glass(Circle())
                }.buttonStyle(.bouncy).disabled(uploading).accessibilityLabel("Send a photo")
                HStack(alignment: .bottom, spacing: 4) {
                    TextField(store.isClient ? "Message \(store.firstName == "there" ? "customer" : store.firstName)" : "Message Tom", text: $text, axis: .vertical).focused($typing).font(.bright(17)).lineLimit(1...6).padding(.vertical, 11).padding(.leading, 16)
                    if ready {
                        Button { send() } label: {
                            Image(systemName: "arrow.up").font(.system(size: 16, weight: .heavy)).foregroundStyle(.white).frame(width: 34, height: 34).background(Color.brand, in: .circle)
                        }.buttonStyle(Bouncy(scale: 0.8)).padding(6).transition(.scale.combined(with: .opacity)).accessibilityLabel("Send")
                    }
                }.frame(minHeight: 46).glass(RoundedRectangle(cornerRadius: 23, style: .continuous))
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .animation(.pop, value: ready).animation(.pop, value: editing)
    }

    private func send() {
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else { return }
        sends += 1; text = ""; note = ""
        if let m = editing {
            editing = nil
            Task { do { try await store.api.editMessage(m.id, body); await store.loadMessages() } catch { note = "That didn’t save. Please try again." } }
            return
        }
        Task { if !(await store.send(body)) { text = text.isEmpty ? body : text; note = "That didn’t send. Check your connection and try again." } }
    }

    private func delete(_ m: Message) {
        Task { do { try await store.api.deleteMessage(m.id); await store.loadMessages() } catch { note = "That didn’t delete. Please try again." } }
    }

    private func attach(_ item: PhotosPickerItem) {
        uploading = true; note = ""
        Task {
            defer { uploading = false }
            guard let data = try? await item.loadTransferable(type: Data.self), let url = try? await store.upload(data, kind: "message"), await store.send(url) else {
                note = "That photo didn’t send. Please try again."; return
            }
        }
    }
}

struct Bubble<Menu: View>: View {
    let message: Message
    var showTime = true
    @ViewBuilder var menu: Menu
    var body: some View {
        VStack(alignment: message.mine ? .trailing : .leading, spacing: 3) {
            // The long press belongs to the bubble alone, so only the bubble lifts up.
            Group {
                if let url = message.imageURL {
                    Photo(url: url.absoluteString).frame(width: 220, height: 220).background(.white).clipShape(.rect(cornerRadius: 22, style: .continuous))
                } else {
                    Text(message.body).font(.bright(16)).foregroundStyle(message.mine ? .white : Color.ink).tint(message.mine ? .white : .brandDeep)
                        .padding(.horizontal, 16).padding(.vertical, 11)
                        .background(message.mine ? AnyShapeStyle(Color.brand.gradient) : AnyShapeStyle(.white), in: .rect(cornerRadius: 22, style: .continuous))
                }
            }
            .contentShape(.contextMenuPreview, .rect(cornerRadius: 22, style: .continuous))
            .contextMenu { menu }
            .shadow(color: .ink.opacity(message.imageURL == nil ? 0.05 : 0), radius: 6, y: 3)
            if showTime {
                Text(message.pending ? "Sending…" : message.date.formatted(Calendar.current.isDateInToday(message.date) ? .dateTime.hour().minute() : .dateTime.day().month().hour().minute()))
                    .font(.bright(11)).foregroundStyle(Color.soft).padding(.horizontal, 8).contentTransition(.opacity)
            }
        }
        .padding(message.mine ? .leading : .trailing, 54)
        .frame(maxWidth: .infinity, alignment: message.mine ? .trailing : .leading)
    }
}
