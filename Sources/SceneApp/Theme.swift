// Shared Reeder-style components ("Linee guida estetica - Reeder.md").
import AppKit
import SwiftUI

enum TypeScale {
    static let title: CGFloat = 21
    static let popup: CGFloat = 17
    static let large: CGFloat = 15
    static let body: CGFloat = 13
    static let small: CGFloat = 11
}

extension Color {
    static let strong = Color.primary
    static let soft = Color.primary.opacity(0.75)
    static let quiet = Color(nsColor: .secondaryLabelColor)
    /// The one colour of every hairline and edge in the app, so all rules read the same.
    static let line = Color(nsColor: .sceneLine)
    static let edge = Color.line
    /// Top bar and sidebar background.
    static let window = Color(nsColor: .windowBackgroundColor)
    /// Main content sheet: one step lighter than the bar and sidebar.
    static let page = Color.adaptive(light: NSColor(white: 0.985, alpha: 1), dark: NSColor(white: 0.205, alpha: 1))
    /// Odd rows in lists/tables over `page`.
    static let stripe = Color.adaptive(light: NSColor(white: 0, alpha: 0.025), dark: NSColor(white: 1, alpha: 0.025))
    /// Selected row highlight: flat, square, edge-to-edge, never system blue.
    static let selection = Color.adaptive(light: NSColor(white: 0, alpha: 0.10), dark: NSColor(white: 1, alpha: 0.12))
    /// Raised controls (buttons, fields, menus): lighter still, with edge and soft shadow.
    static let raised = Color.adaptive(light: .white, dark: NSColor(white: 0.27, alpha: 1))
    static let shadow = Color.adaptive(light: NSColor(white: 0, alpha: 0.08), dark: NSColor(white: 0, alpha: 0.40))
    /// Edge and shadow of raised controls (fields, menus, buttons): softer than `edge`/`shadow`,
    /// which stay for sheets, panels and images (Reeder §2, §3).
    static let raisedEdge = Color.adaptive(light: NSColor(white: 0, alpha: 0.08), dark: NSColor(white: 1, alpha: 0.07))
    static let raisedShadow = Color.adaptive(light: NSColor(white: 0, alpha: 0.06), dark: NSColor(white: 0, alpha: 0.25))

    static func adaptive(light: NSColor, dark: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
        })
    }

    init(hex: UInt32) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: 1)
    }
}

extension NSColor {
    static let sceneLine = NSColor(name: nil) {
        $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor(white: 1, alpha: 0.11)
            : NSColor(white: 0, alpha: 0.11)
    }
}

extension View {
    /// A slightly raised surface: lighter fill, hairline edge, soft shadow (§3).
    func raised<S: InsettableShape>(_ shape: S, strong: Bool = false) -> some View {
        background(
            shape.fill(Color.raised)
                .shadow(color: Color.raisedShadow, radius: strong ? 3 : 1.5, y: 1)
                .overlay(shape.strokeBorder(Color.raisedEdge, lineWidth: 1))
        )
    }
}

enum Motion {
    static let standard = Animation.timingCurve(0.3, 0, 0.2, 1, duration: 0.25)
    static let hover = Animation.easeOut(duration: 0.12)
    static let tab = Animation.timingCurve(0.3, 0, 0.2, 1, duration: 0.28)
    static let enter = Animation.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.36)

    static var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    static func anim(_ normal: Animation) -> Animation {
        reduceMotion ? .easeInOut(duration: 0.18) : normal
    }
}

struct Hairline: View {
    var vertical = false
    var body: some View {
        Rectangle().fill(Color.line)
            .frame(width: vertical ? 1 : nil, height: vertical ? nil : 1)
    }
}

/// Text button in the Reeder style: quiet, soft fill on hover (§7).
struct QuietButton: View {
    let title: String
    var size: CGFloat = TypeScale.body
    let action: () -> Void
    @State private var hover = false
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: size, weight: .medium))
                .foregroundStyle(!isEnabled ? Color.primary.opacity(0.30) : (hover ? Color.strong : Color.soft))
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.primary.opacity(isEnabled && hover ? 0.08 : 0)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(Motion.hover) { hover = h } }
    }
}

/// Primary neutral raised button: never system blue (§1.3, §3, §7).
struct RaisedButton: View {
    let title: String
    var symbol: String? = nil
    var size: CGFloat = TypeScale.body
    let action: () -> Void
    @State private var hover = false
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
        Button(action: action) {
            HStack(spacing: 6) {
                if let symbol {
                    Image(systemName: symbol)
                        .font(.system(size: size - 2, weight: .semibold))
                }
                Text(title)
                    .font(.system(size: size, weight: .medium))
            }
            .foregroundStyle(isEnabled ? Color.strong : Color.primary.opacity(0.35))
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .raised(shape, strong: isEnabled && hover)
            .overlay(shape.fill(Color.primary.opacity(isEnabled && hover ? 0.035 : 0)))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(Motion.hover) { hover = h } }
    }
}

/// Destructive or highlighted action in Cardboard tone (e.g. Delete / Replace).
struct CardboardButton: View {
    let title: String
    let tone: Cardboard
    var size: CGFloat = TypeScale.body
    let action: () -> Void
    @State private var hover = false
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
        Button(action: action) {
            Text(title)
                .font(.system(size: size, weight: .medium))
                .foregroundStyle(tone.ink)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(
                    shape.fill(tone.paper)
                        .shadow(color: Color.shadow, radius: isEnabled && hover ? 3 : 1.5, y: 1)
                        .overlay(shape.strokeBorder(tone.ink.opacity(isEnabled && hover ? 0.30 : 0.18), lineWidth: 0.75))
                        .overlay(shape.fill(tone.ink.opacity(isEnabled && hover ? 0.06 : 0)))
                )
                .opacity(isEnabled ? 1 : 0.45)
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(Motion.hover) { hover = h } }
    }
}

/// Round icon button for top bar (32 pt, symbol 15 medium) and inline actions (26 pt, symbol 12 semibold).
struct IconButton: View {
    let symbol: String
    var size: CGFloat = 26
    var symbolSize: CGFloat = 12
    var weight: Font.Weight = .semibold
    var rotation: Double = 0
    let label: String
    let action: () -> Void
    @State private var hover = false
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle().fill(Color.primary.opacity(isEnabled && hover ? 0.12 : 0))
                Image(systemName: symbol)
                    .symbolRenderingMode(.monochrome)
                    .font(.system(size: symbolSize, weight: weight))
                    .rotationEffect(.degrees(rotation))
                    .foregroundStyle(!isEnabled ? Color.primary.opacity(0.28) : (hover ? Color.strong : Color.soft))
            }
            .frame(width: size, height: size)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
        .onHover { h in withAnimation(Motion.hover) { hover = h } }
    }
}

/// Round icon menu matching `IconButton` (hover fill, disabled dimming, accessibility label).
struct IconMenu<Content: View>: View {
    let symbol: String
    var size: CGFloat = 32
    var symbolSize: CGFloat = 15
    var weight: Font.Weight = .medium
    let label: String
    @ViewBuilder let content: () -> Content
    @State private var hover = false
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Menu {
            content()
        } label: {
            ZStack {
                Circle().fill(Color.primary.opacity(isEnabled && hover ? 0.12 : 0))
                Image(systemName: symbol)
                    .symbolRenderingMode(.monochrome)
                    .font(.system(size: symbolSize, weight: weight))
                    .foregroundStyle(!isEnabled ? Color.primary.opacity(0.28) : (hover ? Color.strong : Color.soft))
            }
            .frame(width: size, height: size)
            .contentShape(Circle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .frame(width: size, height: size)
        .help(label)
        .accessibilityLabel(label)
        .onHover { h in withAnimation(Motion.hover) { hover = h } }
    }
}

/// Small spinner in `soft` (the system one can pick up the accent colour, §13).
struct Spinner: View {
    var size: CGFloat = 12
    var color: Color = .soft
    @State private var turning = false

    var body: some View {
        Circle()
            .trim(from: 0.15, to: 0.85)
            .stroke(color, style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
            .frame(width: size, height: size)
            .rotationEffect(.degrees(turning ? 360 : 0))
            .onAppear {
                guard !Motion.reduceMotion else { return }
                withAnimation(.linear(duration: 0.9).repeatForever(autoreverses: false)) { turning = true }
            }
    }
}

/// Muted "cartoncino" tones (§12): the only non-neutral colour in the interface.
/// Paper and ink always pair together, so they read clearly in both light and dark modes.
enum Cardboard: CaseIterable {
    case red, yellow, ochre, blue, plum, teal

    var paper: Color {
        switch self {
        case .red: Color(hex: 0xEAD3CB)
        case .yellow: Color(hex: 0xF3E39A)
        case .ochre: Color(hex: 0xEFD3BC)
        case .blue: Color(hex: 0xCFDAE3)
        case .plum: Color(hex: 0xE0D3DE)
        case .teal: Color(hex: 0xCCE0DA)
        }
    }

    var ink: Color {
        switch self {
        case .red: Color(hex: 0x8E3B2D)
        case .yellow: Color(hex: 0x6F5A0C)
        case .ochre: Color(hex: 0x8A4C22)
        case .blue: Color(hex: 0x3A5A73)
        case .plum: Color(hex: 0x6C4A68)
        case .teal: Color(hex: 0x33655B)
        }
    }
}

/// Compact cardboard dot (flat inside rows and banners, no shadow per §3).
struct CardboardDot: View {
    let symbol: String
    let tone: Cardboard
    var size: CGFloat = 18

    var body: some View {
        ZStack {
            Capsule().fill(tone.paper)
            Capsule().strokeBorder(tone.ink.opacity(0.18), lineWidth: 0.75)
            Image(systemName: symbol)
                .symbolRenderingMode(.monochrome)
                .font(.system(size: size * 0.48, weight: .semibold))
                .foregroundStyle(tone.ink)
        }
        .frame(width: size, height: size)
    }
}

/// Neutral checkbox: never picks up system accent blue (§1.3).
struct NeutralCheckbox: View {
    @Binding var isOn: Bool
    var label: String
    @State private var hover = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 4, style: .continuous)
        Button {
            withAnimation(Motion.anim(Motion.hover)) { isOn.toggle() }
        } label: {
            HStack(spacing: 6) {
                ZStack {
                    if isOn {
                        shape.fill(Color.primary.opacity(hover ? 0.85 : 0.72))
                        Image(systemName: "checkmark")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(Color.page)
                    } else {
                        shape.fill(Color.raised)
                            .shadow(color: Color.raisedShadow, radius: 1, y: 0.5)
                            .overlay(shape.strokeBorder(hover ? Color.primary.opacity(0.24) : Color.raisedEdge, lineWidth: 1))
                    }
                }
                .frame(width: 15, height: 15)
                if !label.isEmpty {
                    Text(label)
                        .font(.system(size: TypeScale.body))
                        .foregroundStyle(Color.soft)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(Motion.hover) { hover = h } }
        .accessibilityLabel(label)
        .accessibilityValue(isOn ? "Checked" : "Unchecked")
        .accessibilityAddTraits(.isButton)
    }
}

/// Neutral slider: never picks up system accent blue (§1.3).
struct NeutralSlider: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    @State private var dragging = false

    private var fraction: Double {
        let span = range.upperBound - range.lowerBound
        guard span > 0 else { return 0 }
        return min(max((value - range.lowerBound) / span, 0), 1)
    }

    var body: some View {
        GeometryReader { geo in
            let thumb: CGFloat = 16
            let travel = max(geo.size.width - thumb, 1)
            let x = CGFloat(fraction) * travel

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.primary.opacity(0.10))
                    .frame(height: 4)
                Capsule()
                    .fill(Color.primary.opacity(0.45))
                    .frame(width: x + thumb / 2, height: 4)
                Circle()
                    .fill(Color.raised)
                    .shadow(color: Color.raisedShadow, radius: dragging ? 3 : 1.5, y: 1)
                    .overlay(Circle().strokeBorder(dragging ? Color.primary.opacity(0.22) : Color.raisedEdge, lineWidth: 1))
                    .frame(width: thumb, height: thumb)
                    .offset(x: x)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { g in
                        dragging = true
                        let raw = Double(min(max((g.location.x - thumb / 2) / travel, 0), 1))
                        let mapped = range.lowerBound + raw * (range.upperBound - range.lowerBound)
                        let snapped = (mapped / step).rounded() * step
                        value = min(max(snapped, range.lowerBound), range.upperBound)
                    }
                    .onEnded { _ in dragging = false }
            )
        }
        .frame(height: 22)
        .accessibilityElement(children: .ignore)
        .accessibilityAdjustableAction { dir in
            switch dir {
            case .increment: value = min(range.upperBound, ((value + step) / step).rounded() * step)
            case .decrement: value = max(range.lowerBound, ((value - step) / step).rounded() * step)
            @unknown default: break
            }
        }
    }
}

/// The dimmed backdrop behind in-window popups (§3, §14): eats clicks (to dismiss) and scroll wheel.
struct DimLayer: NSViewRepresentable {
    let onClick: () -> Void

    func makeNSView(context: Context) -> DimView {
        let v = DimView()
        v.wantsLayer = true
        v.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.32).cgColor
        v.onClick = onClick
        return v
    }

    func updateNSView(_ v: DimView, context: Context) { v.onClick = onClick }

    final class DimView: NSView {
        var onClick: (() -> Void)?
        override func mouseDown(with event: NSEvent) {}
        override func mouseUp(with event: NSEvent) { onClick?() }
        override func scrollWheel(with event: NSEvent) {}
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }
}

/// Reeder popup container over the dimmed window (§3, §14).
struct PopupOverlay<Content: View>: View {
    let title: String
    var maxWidth: CGFloat = 500
    let onClose: () -> Void
    @ViewBuilder let content: () -> Content

    var body: some View {
        ZStack {
            DimLayer(onClick: onClose)
                .ignoresSafeArea()
                .accessibilityLabel("Close")

            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .center, spacing: 10) {
                    IconButton(symbol: "xmark", size: 26, symbolSize: 11, weight: .bold, label: "Close", action: onClose)
                        .keyboardShortcut(.cancelAction)
                        .padding(.leading, -6)
                    Text(title)
                        .font(.system(size: TypeScale.popup, weight: .semibold))
                        .foregroundStyle(Color.strong)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .padding(.bottom, 12)

                content()
            }
            .padding(.horizontal, 22)
            .padding(.top, 16)
            .padding(.bottom, 14)
            .frame(maxWidth: min(maxWidth, 620))
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.page)
                    .shadow(color: .black.opacity(0.28), radius: 24, y: 8)
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.edge, lineWidth: 1))
            )
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .onTapGesture {}
            .padding(.horizontal, 48)
            .padding(.vertical, 32)
        }
        .transition(.opacity)
    }
}

/// The scroll bar floats over the content as a bare knob (no track), whatever the system's
/// "show scroll bars" setting (§16).
struct OverlayScroller: NSViewRepresentable {
    func makeNSView(context: Context) -> Probe { Probe() }
    func updateNSView(_ v: Probe, context: Context) { v.apply() }

    final class Probe: NSView {
        private var observers: [Any] = []
        private var styleWatch: NSKeyValueObservation?
        private weak var watched: NSScrollView?

        override func viewDidMoveToSuperview() {
            super.viewDidMoveToSuperview()
            apply()
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            apply()
        }

        func apply() {
            guard let sv = enclosingScrollView else { return }
            if sv.scrollerStyle != .overlay { sv.scrollerStyle = .overlay }
            sv.autohidesScrollers = true
            if sv.hasHorizontalScroller { sv.hasHorizontalScroller = false }
            if sv.borderType != .noBorder { sv.borderType = .noBorder }
            guard watched !== sv else { return }
            watched = sv
            styleWatch = sv.observe(\.scrollerStyle, options: [.new]) { [weak self] sv, _ in
                guard sv.scrollerStyle != .overlay else { return }
                DispatchQueue.main.async { self?.apply() }
            }
            let nc = NotificationCenter.default
            observers.append(nc.addObserver(forName: NSScroller.preferredScrollerStyleDidChangeNotification,
                                            object: nil, queue: .main) { [weak self] _ in
                DispatchQueue.main.async { self?.apply() }
            })
            if let doc = sv.documentView {
                doc.postsFrameChangedNotifications = true
                observers.append(nc.addObserver(forName: NSView.frameDidChangeNotification, object: doc, queue: nil) { [weak sv] _ in
                    MainActor.assumeIsolated {
                        if let sv, sv.scrollerStyle != .overlay { sv.scrollerStyle = .overlay }
                    }
                })
            }
        }

        deinit { observers.forEach(NotificationCenter.default.removeObserver) }
    }
}

extension View {
    /// Put inside a ScrollView's content: see OverlayScroller.
    func overlayScroller() -> some View { background(OverlayScroller().frame(width: 0, height: 0)) }
}
