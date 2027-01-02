import SwiftUI

/// A quiet raised surface with a luminous top edge. Content sits on these; floating controls use `floatingGlass`.
struct PanelStyle: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    var radius: CGFloat
    var padding: CGFloat
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content.sealed()
            .padding(padding)
            .background(Ink.surface, in: shape)
            .overlay(shape.strokeBorder(EdgeLight.gradient(scheme), lineWidth: 1).allowsHitTesting(false))
            .shadow(color: .black.opacity(scheme == .dark ? 0.28 : 0.05), radius: 18, y: 8)
    }
}

enum EdgeLight {
    static func gradient(_ scheme: ColorScheme) -> LinearGradient {
        let colors: [Color] = scheme == .dark ? [.white.opacity(0.16), .white.opacity(0.04)] : [.black.opacity(0.05), .black.opacity(0.11)]
        return LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom)
    }
}

/// Liquid Glass where the system has it, a material otherwise, and a solid fill when transparency is turned down.
struct GlassStyle: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var solid
    @Environment(\.colorScheme) private var scheme
    var radius: CGFloat
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        if solid {
            content.background(Ink.raised, in: shape).overlay(shape.strokeBorder(Ink.hairline, lineWidth: 1))
        } else {
            #if compiler(>=6.2)
            if #available(macOS 26.0, *) {
                content.glassEffect(.regular, in: shape)
            } else {
                material(content, shape)
            }
            #else
            material(content, shape)
            #endif
        }
    }
    private func material(_ content: Content, _ shape: RoundedRectangle) -> some View {
        content
            .background(.ultraThinMaterial, in: shape)
            .overlay(shape.strokeBorder(EdgeLight.gradient(scheme), lineWidth: 1))
            .shadow(color: .black.opacity(scheme == .dark ? 0.35 : 0.1), radius: 24, y: 10)
    }
}

/// A soft light that follows the pointer. It costs nothing while the pointer is still.
struct PointerLight: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.colorScheme) private var scheme
    @State private var spot: CGPoint?
    func body(content: Content) -> some View {
        content
            .background {
                GeometryReader { proxy in
                    let size = proxy.size, centre = spot ?? CGPoint(x: size.width / 2, y: 0)
                    RadialGradient(colors: [Color.white.opacity(scheme == .dark ? 0.055 : 0.9), .clear], center: UnitPoint(x: centre.x / max(1, size.width), y: centre.y / max(1, size.height)), startRadius: 0, endRadius: 420)
                        .opacity(spot == nil ? 0 : 1)
                        .animation(.easeOut(duration: 0.5), value: spot == nil)
                }
                .allowsHitTesting(false)
            }
            .onContinuousHover { phase in
                guard !still else { return }
                switch phase { case .active(let point): spot = point; case .ended: spot = nil }
            }
    }
}

extension View {
    func panel(radius: CGFloat = 18, padding: CGFloat = 20) -> some View { modifier(PanelStyle(radius: radius, padding: padding)) }
    /// Behind the content instead of around it, because glass keeps clicks on the exact middle of its height to itself.
    func floatingGlass(radius: CGFloat = 20) -> some View { background { Color.clear.modifier(GlassStyle(radius: radius)) } }
    func pointerLight() -> some View { modifier(PointerLight()) }
    func sealed() -> some View { Sealed { self } }
    /// Where the pointer is inside a drawing, with the drawing's size. Nil once it has left.
    func onPointer(_ move: @escaping (CGPoint?, CGSize) -> Void) -> some View {
        overlay {
            GeometryReader { proxy in
                Color.clear.contentShape(Rectangle()).onContinuousHover { phase in
                    if case .active(let point) = phase { move(point, proxy.size) } else { move(nil, proxy.size) }
                }
            }
        }
    }
}

/// As large as its content, but silent about the alignment inside. Stacks and frames ask about that at every level, and
/// each question travels through everything they hold: a third of the time a moving slider took.
private struct Sealed: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { subviews.first?.sizeThatFits(proposal) ?? .zero }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) { subviews.first?.place(at: bounds.origin, proposal: proposal) }
    func explicitAlignment(of guide: HorizontalAlignment, in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGFloat? { nil }
    func explicitAlignment(of guide: VerticalAlignment, in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGFloat? { nil }
}

/// A fixed width of room for something that changes many times a second. It lies on top of its room instead of inside it,
/// so a new number in it is nobody else's business: otherwise each one makes the page measure everything on it again.
/// Only a new height travels on.
struct Room<Content: View>: View {
    var width: CGFloat
    @ViewBuilder var content: Content
    @State private var height: CGFloat = 0
    var body: some View {
        Color.clear.frame(width: width, height: height).overlay(alignment: .top) {
            content.frame(width: width).fixedSize(horizontal: false, vertical: true)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        }
    }
}

struct Hairline: View { var body: some View { Rectangle().fill(Ink.hairline).frame(height: 1) } }

/// Heading, optional explanation and trailing controls, used by every section so their baselines line up.
struct SectionHeader<Trailing: View>: View {
    var title: String
    var detail: String?
    var trailing: Trailing
    init(_ title: String, _ detail: String? = nil, @ViewBuilder trailing: () -> Trailing) { self.title = title; self.detail = detail; self.trailing = trailing() }
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Gap.m) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.sectionTitle).foregroundStyle(Ink.text).accessibilityAddTraits(.isHeader)
                if let detail { Text(detail).font(.note).foregroundStyle(Ink.secondary).fixedSize(horizontal: false, vertical: true) }
            }
            Spacer(minLength: Gap.m)
            trailing
        }
    }
}
extension SectionHeader where Trailing == EmptyView { init(_ title: String, _ detail: String? = nil) { self.init(title, detail) { EmptyView() } } }

private struct ContentWidth: EnvironmentKey { static let defaultValue: CGFloat = 1_040 }
extension EnvironmentValues {
    /// The width a screen's content really has, so columns can fold before they overlap.
    var contentWidth: CGFloat { get { self[ContentWidth.self] } set { self[ContentWidth.self] = newValue } }
    /// Whether this is part of a page that scrolls.
    var isInPage: Bool { get { self[InPage.self] } set { self[InPage.self] = newValue } }
}
struct Fitted<Content: View>: View {
    @Environment(\.contentWidth) private var width
    @ViewBuilder var content: (CGFloat) -> Content
    var body: some View { content(width) }
}

/// The scrolling page every screen sits on. It takes the space it is given before anything inside is measured,
/// so columns can fold in time, and nothing inside can push the window around or make it lay itself out again.
struct Page<Content: View>: View {
    var measure: CGFloat
    @ViewBuilder var content: () -> Content
    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                content().sealed().padding(.horizontal, Gap.xl).padding(.bottom, Gap.xxl)
                    .frame(maxWidth: measure, alignment: .leading).frame(maxWidth: .infinity)
            }
            .scrollContentBackground(.hidden)
            // 16 points stay free for a scroll bar that is always shown.
            .environment(\.contentWidth, max(0, min(measure, proxy.size.width - 16) - 2 * Gap.xl)).environment(\.isInPage, true)
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
    }
}

private struct InPage: EnvironmentKey { static let defaultValue = false }

private struct Seen: ViewModifier {
    var action: () -> Void
    @Environment(\.isInPage) private var isInPage
    func body(content: Content) -> some View {
        content.onAppear { if !isInPage { action() } }.onScrollVisibilityChange(threshold: 0.3) { if isInPage, $0 { action() } }
    }
}
extension View {
    /// Runs once this can be seen. In a page that may be only after scrolling to it, and until then nobody would notice it move.
    func onSeen(_ action: @escaping () -> Void) -> some View { modifier(Seen(action: action)) }
}

/// Takes its content from 0 to 1 as soon as someone can see it, so charts draw themselves and maps fill up.
struct Drawing<Content: View>: View {
    var animation = Animation.spring(duration: 0.9, bounce: 0.1)
    @ViewBuilder var content: (Double) -> Content
    @State private var progress = 0.0
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View { content(progress).onSeen { withAnimation(still ? nil : animation) { progress = 1 } } }
}

/// The common frame of a screen: title, actions, then scrolling content with a steady measure.
struct ScreenScaffold<Actions: View, Content: View>: View {
    var title: String
    var subtitle: String?
    var actions: Actions
    var content: Content
    init(_ title: String, subtitle: String? = nil, @ViewBuilder actions: () -> Actions, @ViewBuilder content: () -> Content) {
        self.title = title; self.subtitle = subtitle; self.actions = actions(); self.content = content()
    }
    var body: some View {
        Page(measure: 1_180) {
            VStack(alignment: .leading, spacing: Gap.xl) {
                HStack(alignment: .firstTextBaseline, spacing: Gap.m) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(title).font(.screenTitle).foregroundStyle(Ink.text).accessibilityAddTraits(.isHeader)
                        if let subtitle { Text(subtitle).font(.system(size: 13)).foregroundStyle(Ink.secondary) }
                    }
                    Spacer()
                    actions
                }
                content
            }
            .padding(.top, Gap.l)
        }
    }
}

struct EmptyNote: View {
    var symbol: String
    var title: String
    var text: String
    var action: (label: String, run: () -> Void)?
    var body: some View {
        VStack(spacing: Gap.s) {
            Image(systemName: symbol).font(.system(size: 26, weight: .light)).foregroundStyle(Ink.tertiary)
            Text(title).font(.sectionTitle).foregroundStyle(Ink.text)
            Text(text).font(.system(size: 13)).foregroundStyle(Ink.secondary).multilineTextAlignment(.center).frame(maxWidth: 420)
            if let action { Button(action.label, action: action.run).buttonStyle(PrimaryButtonStyle()).padding(.top, Gap.s) }
        }
        .frame(maxWidth: .infinity).padding(.vertical, Gap.xl)
    }
}
