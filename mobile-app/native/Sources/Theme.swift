import SwiftUI

extension Color {
    init(hex: UInt32) { self.init(red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255) }
    static let brand = Color(hex: 0x3B82F6)
    static let brandDeep = Color(hex: 0x2563EB)
    static let canvas = Color(hex: 0xF7F3EE)
    static let ink = Color(hex: 0x1C2832)
    static let soft = Color(hex: 0x1C2832).opacity(0.72)
    static let tint = Color(hex: 0xEEF4FF)
    static let danger = Color(hex: 0xB42318)
}

extension Font {
    /// The BrightSite typeface. Grows with the phone's text size setting.
    static func bright(_ size: CGFloat, _ weight: Font.Weight = .medium) -> Font {
        let face = switch weight { case .heavy, .black: "AvenirNext-Heavy"; case .bold: "AvenirNext-Bold"; case .semibold: "AvenirNext-DemiBold"; default: "AvenirNext-Medium" }
        return .custom(face, size: size, relativeTo: .body)
    }
}

extension Animation {
    static let pop = Animation.bouncy(duration: 0.45, extraBounce: 0.12)
    static let slide = Animation.spring(duration: 0.5, bounce: 0.22)
}

/// Every tappable thing squashes a little under the finger and springs back.
struct Bouncy: ButtonStyle {
    var scale = 0.95
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .animation(configuration.isPressed ? .snappy(duration: 0.15) : .bouncy(duration: 0.45, extraBounce: 0.2), value: configuration.isPressed)
            .sensoryFeedback(.impact(weight: .light, intensity: 0.7), trigger: configuration.isPressed) { $1 }
    }
}
extension ButtonStyle where Self == Bouncy { static var bouncy: Bouncy { Bouncy() } }

extension View {
    /// Liquid Glass where the phone has it, frosted material where it doesn't.
    @ViewBuilder func glass(_ shape: some Shape = Capsule()) -> some View {
        if #available(iOS 26.0, *) { glassEffect(.regular.interactive(), in: shape) } else { background(.ultraThinMaterial, in: shape) }
    }
    func card(_ padding: CGFloat = 18) -> some View {
        self.padding(padding).frame(maxWidth: .infinity, alignment: .leading)
            .background(.white, in: .rect(cornerRadius: 22, style: .continuous))
            .shadow(color: .ink.opacity(0.06), radius: 15, y: 8)
    }
}

struct BigButton: View {
    let title: String
    var icon: String?
    var busy = false
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if busy { ProgressView().tint(.white) }
                else { if let icon { Image(systemName: icon) }; Text(title) }
            }
            .font(.bright(17, .bold)).foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(LinearGradient(colors: [Color(hex: 0x4B8FFA), .brandDeep], startPoint: .topLeading, endPoint: .bottomTrailing), in: .rect(cornerRadius: 18, style: .continuous))
            .shadow(color: .brandDeep.opacity(0.28), radius: 12, y: 8)
            .contentShape(.rect)
        }
        .buttonStyle(.bouncy).disabled(busy)
        .accessibilityLabel(title)
    }
}

struct SoftButton: View {
    let title: String
    let icon: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Label(title, systemImage: icon).font(.bright(15, .bold)).foregroundStyle(Color.brandDeep)
                .frame(maxWidth: .infinity, minHeight: 50)
                .background(Color.tint, in: .rect(cornerRadius: 16, style: .continuous))
        }.buttonStyle(.bouncy)
    }
}

enum Caps { case sentences, words, never }

struct Field: View {
    let label: String
    var optional = false
    var prompt = ""
    @Binding var text: String
    var keyboard: UIKeyboardType = .default
    var content: UITextContentType?
    var caps: Caps = .sentences
    var secure = false
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                Text(label).font(.bright(14, .semibold)).foregroundStyle(Color.soft)
                if optional { Text("optional").font(.bright(12)).foregroundStyle(Color.soft.opacity(0.8)) }
            }.accessibilityHidden(true)
            Group {
                if secure { SecureField(prompt, text: $text) } else { TextField(prompt, text: $text) }
            }
            .focused($focused)
            .font(.bright(17)).foregroundStyle(Color.ink)
            .keyboardType(keyboard).textContentType(content)
            .textInputAutocapitalization(caps == .never ? .never : caps == .words ? .words : .sentences).autocorrectionDisabled(caps == .never)
            .padding(.horizontal, 16).frame(minHeight: 52)
            .background(.white, in: .rect(cornerRadius: 16, style: .continuous))
            .shadow(color: focused ? .brand.opacity(0.25) : .ink.opacity(0.04), radius: focused ? 12 : 6, y: focused ? 4 : 2)
            .scaleEffect(focused ? 1.015 : 1)
            .animation(.pop, value: focused)
            .accessibilityLabel(label)
            .onTapGesture { focused = true }
        }
    }
}

struct Tick: View {
    let title: String
    @Binding var on: Bool
    var body: some View {
        Button { withAnimation(.pop) { on.toggle() } } label: {
            HStack(spacing: 10) {
                Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.system(size: 22))
                    .foregroundStyle(on ? Color.brand : Color.soft.opacity(0.4))
                    .contentTransition(.symbolEffect(.replace))
                Text(title).font(.bright(14, .semibold)).foregroundStyle(Color.soft)
            }.frame(minHeight: 36)
        }
        .buttonStyle(.bouncy).sensoryFeedback(.selection, trigger: on)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Wraps pills onto as many rows as they need, each only as wide as its words.
struct Flow: Layout {
    var gap: CGFloat = 8
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(proposal.width ?? 320, subviews).size
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (v, p) in zip(subviews, arrange(bounds.width, subviews).points) { v.place(at: CGPoint(x: bounds.minX + p.x, y: bounds.minY + p.y), proposal: .unspecified) }
    }
    private func arrange(_ width: CGFloat, _ views: Subviews) -> (points: [CGPoint], size: CGSize) {
        var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0, out: [CGPoint] = []
        for v in views {
            let s = v.sizeThatFits(.unspecified)
            if x > 0, x + s.width > width { x = 0; y += row + gap; row = 0 }
            out.append(CGPoint(x: x, y: y)); x += s.width + gap; row = max(row, s.height)
        }
        return (out, CGSize(width: width, height: y + row))
    }
}

struct StagePill: View {
    let stage: Stage
    @State private var pulse = false
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        HStack(spacing: 7) {
            Circle().fill(stage.color).frame(width: 7, height: 7)
                .background { if stage.pulses && !still { Circle().fill(stage.color).scaleEffect(pulse ? 3.2 : 1).opacity(pulse ? 0 : 0.5) } }
            Text(stage.label).font(.bright(13, .bold)).foregroundStyle(stage.ink).contentTransition(.numericText())
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(stage.color.opacity(0.13), in: .capsule)
        .shadow(color: stage.color.opacity(0.25), radius: 8, y: 3)
        .onAppear { withAnimation(.easeOut(duration: 2.2).repeatForever(autoreverses: false)) { pulse = true } }
        .animation(.bouncy, value: stage)
    }
}

struct Backdrop: View {
    var body: some View {
        Color.canvas.overlay(alignment: .bottomLeading) {
            Circle().fill(Color.brand.opacity(0.10)).frame(width: 380).blur(radius: 90).offset(x: -170, y: 130)
        }.ignoresSafeArea()
    }
}

struct Confetti: View {
    @State private var start = Date.now
    private let bits = (0..<70).map { _ in (x: Double.random(in: -1...1), y: Double.random(in: 0.6...1.3), spin: Double.random(in: -7...7), size: Double.random(in: 6...11), hue: Int.random(in: 0...4)) }
    private let colors: [Color] = [.brand, Color(hex: 0xF59E0B), Color(hex: 0x22B866), Color(hex: 0x8B5CF6), Color(hex: 0xF4583F)]
    var body: some View {
        TimelineView(.animation) { time in
            Canvas { ctx, size in
                let t = time.date.timeIntervalSince(start)
                for b in bits {
                    let x = size.width / 2 + b.x * size.width * 0.62 * min(1, t * 1.5)
                    let y = size.height * 0.45 - b.y * size.height * 0.62 * t + size.height * 0.52 * t * t
                    var c = ctx
                    c.translateBy(x: x, y: y); c.rotate(by: .radians(b.spin * t)); c.opacity = max(0, min(1, 2.6 - t))
                    c.fill(Path(roundedRect: CGRect(x: -b.size / 2, y: -b.size / 4, width: b.size, height: b.size / 2), cornerRadius: 1.5), with: .color(colors[b.hue]))
                }
            }
        }.allowsHitTesting(false).ignoresSafeArea().accessibilityHidden(true)
    }
}
