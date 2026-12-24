import SwiftUI

/// The white pill tabs at the top. The pill springs across, and swiping sideways moves between pages too.
struct TopTabs<T: Hashable, Pages: View>: View {
    @Binding var selection: T
    let items: [(tab: T, title: String)]
    /// The tab with something new on it.
    var dot: T?
    @ViewBuilder let pages: Pages
    @Namespace private var space

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 0) {
                ForEach(items, id: \.tab) { item in
                    let on = selection == item.tab
                    Button { withAnimation(.bouncy(duration: 0.5, extraBounce: 0.15)) { selection = item.tab } } label: {
                        HStack(spacing: 6) {
                            Text(item.title).font(.bright(15, .bold)).lineLimit(1).minimumScaleFactor(0.8)
                            if dot == item.tab { Circle().fill(Color.brand).frame(width: 8, height: 8).transition(.scale).accessibilityLabel("New message") }
                        }
                        .foregroundStyle(on ? Color.ink : Color.soft).frame(maxWidth: .infinity, minHeight: 44)
                        .background { if on { Capsule().fill(.white).shadow(color: .ink.opacity(0.1), radius: 6, y: 2).matchedGeometryEffect(id: "pill", in: space) } }
                        .contentShape(.capsule)
                    }.buttonStyle(.bouncy).accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .animation(.bouncy(duration: 0.5, extraBounce: 0.15), value: selection).animation(.bouncy, value: dot)
            .padding(4).background(Color.ink.opacity(0.07), in: .capsule).padding(.horizontal, 20)
            TabView(selection: $selection) { pages }.tabViewStyle(.page(indexDisplayMode: .never))
        }
        .sensoryFeedback(.selection, trigger: selection)
        .onChange(of: selection) { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) } // put the keyboard away
    }
}
