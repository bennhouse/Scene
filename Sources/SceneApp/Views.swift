import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Misure fisse della finestra secondo "Linee guida estetica - Reeder.md".
enum Layout {
    static let sidebarWidth: CGFloat = 220
    static let sidebarMargin: CGFloat = 14
    static let footerHeight: CGFloat = 38
    static let detailMinWidth: CGFloat = 500
    static let pageMargin: CGFloat = 28
}

struct ContentView: View {
    @EnvironmentObject var store: SceneStore
    @EnvironmentObject var restorer: Restorer
    @EnvironmentObject var prefs: Prefs
    @State private var selection: UUID?
    @State private var naming: NameSheet?
    @State private var confirmDelete: SavedScene?
    @State private var confirmOverwrite: SavedScene?
    @State private var editingTitle = false
    @State private var fullScreen = false
    @FocusState private var sidebarFocused: Bool
    @State private var trusted = AX.isTrusted
    // Al primo avvio. Non nei test da riga di comando, salvo SCENE_SHOW_WELCOME (per fotografarla).
    @State private var showWelcome = !UserDefaults.standard.bool(forKey: Permissions.welcomeKey)
        && (CLI.args.count <= 1 || ProcessInfo.processInfo.environment["SCENE_SHOW_WELCOME"] != nil)
    private let timer = Timer.publish(every: 2, on: .main, in: .common).autoconnect()
    private let sheetShape = UnevenRoundedRectangle(topLeadingRadius: 10, style: .continuous)

    struct NameSheet: Identifiable {
        let id = UUID()
        var renaming: UUID?
        var name: String
    }

    private var hasPopup: Bool {
        naming != nil || confirmDelete != nil || confirmOverwrite != nil || showWelcome
    }

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                TopBar(
                    fullScreen: fullScreen,
                    hasScenes: !store.scenes.isEmpty,
                    selected: selected,
                    isRunning: restorer.isRunning,
                    supported: CGS.supported,
                    shortcutsBlocked: editingTitle || hasPopup,
                    onNew: { naming = NameSheet(renaming: nil, name: store.nextDefaultName()) },
                    onDelete: { confirmDelete = selected },
                    onDuplicate: { duplicate(selected) },
                    onUpdate: { confirmOverwrite = selected },
                    onExportSelected: {
                        if let s = selected { SceneFiles.export(store, only: [s.id], suggested: s.name) }
                    },
                    onExportAll: {
                        SceneFiles.export(store, only: nil, suggested: "Scene backup")
                    },
                    onImport: {
                        SceneFiles.importScenes(store, restorer: restorer)
                    }
                )

                HStack(spacing: 0) {
                    SceneSidebar(
                        scenes: store.scenes,
                        selection: $selection,
                        sidebarFocused: $sidebarFocused,
                        setupIndex: { store.setupIndex($0) },
                        onRestore: { restore($0) },
                        onRename: { s in selection = s.id; editingTitle = true },
                        onDuplicate: { duplicate($0) },
                        onUpdate: { confirmOverwrite = $0 },
                        onExport: { SceneFiles.export(store, only: [$0.id], suggested: $0.name) },
                        onDelete: { confirmDelete = $0 },
                        onClearSelection: { selection = nil; editingTitle = false; sidebarFocused = true },
                        onMoveSelection: { moveSelection($0) }
                    )
                    .frame(width: Layout.sidebarWidth)

                    // Foglio del contenuto (§3): appoggiato sopra barra e barra laterale,
                    // angolo in alto a sinistra arrotondato 10, bordo `edge` da 1 pt, ombra morbida.
                    VStack(spacing: 0) {
                        if !trusted { PermissionBanner() }
                        if !CGS.supported { UnsupportedBanner() }

                        Group {
                            if let s = selected {
                                SceneDetail(
                                    scene: s,
                                    editingTitle: $editingTitle,
                                    shortcutsBlocked: hasPopup,
                                    restore: { restore(s) },
                                    abort: { restorer.abort() },
                                    onRename: { store.rename(s.id, to: $0) },
                                    onIcon: { store.setIcon(s.id, icon: $0) }
                                )
                            } else {
                                EmptyDetailState(hasScenes: !store.scenes.isEmpty)
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                        footer
                    }
                    .frame(minWidth: Layout.detailMinWidth, maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.page)
                    .clipShape(sheetShape)
                    .overlay(sheetShape.strokeBorder(Color.edge, lineWidth: 1))
                    .background(sheetShape.fill(Color.page).shadow(color: Color.shadow, radius: 6, x: -1, y: 1))
                }
            }
            .ignoresSafeArea(.container, edges: .top)
            .background(Color.window)

            // Pannelli sopra la pagina (§3, §14): scuriscono l'intera finestra, barra in alto compresa.
            if let sheet = naming {
                NamePromptPopup(
                    title: sheet.renaming == nil ? "Capture current scene" : "Rename scene",
                    action: sheet.renaming == nil ? "Save" : "Rename",
                    initialName: sheet.name,
                    onCancel: { withAnimation(Motion.anim(Motion.standard)) { naming = nil } },
                    onDone: { name in
                        withAnimation(Motion.anim(Motion.standard)) { naming = nil }
                        if let id = sheet.renaming {
                            store.rename(id, to: name)
                        } else {
                            Task {
                                // Lascia chiudere il pannello prima di catturare le finestre.
                                try? await Task.sleep(nanoseconds: 250_000_000)
                                let s = await Capture.full(name: name, restorer: restorer)
                                var t = Transaction(); t.disablesAnimations = true
                                withTransaction(t) { store.add(s); selection = s.id }
                                restorer.status = "Saved - \(s.windows.count) window\(s.windows.count == 1 ? "" : "s")"
                            }
                        }
                    }
                )
            } else if let s = confirmDelete {
                ConfirmPopup(
                    title: "Delete \"\(s.name)\"?",
                    message: "The scene will be removed. Open apps and windows are not affected.",
                    action: "Delete",
                    tone: .red,
                    onCancel: { withAnimation(Motion.anim(Motion.standard)) { confirmDelete = nil } },
                    onConfirm: {
                        withAnimation(Motion.anim(Motion.standard)) { confirmDelete = nil }
                        store.delete(s.id)
                        if selection == s.id { selection = store.scenes.first?.id }
                    }
                )
            } else if let s = confirmOverwrite {
                ConfirmPopup(
                    title: "Replace \"\(s.name)\"?",
                    message: "The saved scene will be replaced with the apps and windows open now. This can't be undone.",
                    action: "Replace",
                    tone: .ochre,
                    onCancel: { withAnimation(Motion.anim(Motion.standard)) { confirmOverwrite = nil } },
                    onConfirm: {
                        withAnimation(Motion.anim(Motion.standard)) { confirmOverwrite = nil }
                        overwrite(s)
                    }
                )
            } else if showWelcome {
                WelcomePopup {
                    withAnimation(Motion.anim(Motion.standard)) { showWelcome = false }
                }
            }
        }
        .animation(Motion.anim(Motion.standard), value: hasPopup)
        .background(WindowHook(onWindow: { configureWindow($0) }, onFullScreen: { fs in
            withAnimation(Motion.anim(Motion.standard)) { fullScreen = fs }
        }))
        .tint(.primary)
        .focusEffectDisabled()
        .frame(minWidth: Layout.sidebarWidth + Layout.detailMinWidth, minHeight: 480)
        .onChange(of: selection) { _, _ in editingTitle = false }
        .onReceive(timer) { _ in trusted = AX.isTrusted }
        .onReceive(NotificationCenter.default.publisher(for: .showWelcome)) { _ in
            withAnimation(Motion.anim(Motion.standard)) { showWelcome = true }
        }
        .onAppear {
            if selection == nil { selection = store.scenes.first?.id }
            if !store.canSave {
                restorer.status = "Archive unreadable - not saving"
            }
        }
    }

    private func configureWindow(_ w: NSWindow) {
        WindowChrome.configure(w)
        WindowLevel.attach(w)
        if Shared.firstLaunch {
            Shared.firstLaunch = false
            let visible = (w.screen ?? NSScreen.main)?.visibleFrame ?? .zero
            let size = NSSize(width: min(840, visible.width - 40), height: min(540, visible.height - 40))
            w.setContentSize(size)
            w.center()
        }
    }

    private var selected: SavedScene? { store.scenes.first { $0.id == selection } }

    private func duplicate(_ s: SavedScene?) {
        guard let s, let copy = store.duplicate(s.id) else { return }
        selection = copy.id
    }

    private func moveSelection(_ step: Int) {
        guard !store.scenes.isEmpty else { return }
        let i = store.scenes.firstIndex { $0.id == selection } ?? (step > 0 ? -1 : store.scenes.count)
        let j = min(max(i + step, 0), store.scenes.count - 1)
        selection = store.scenes[j].id
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 0) {
            Hairline()
            if !restorer.waitingApps.isEmpty {
                HStack(spacing: 10) {
                    CardboardDot(symbol: "pause.fill", tone: .ochre, size: 18)
                    Text("Paused: answer the prompt in \(restorer.waitingApps.joined(separator: ", ")). Restoring resumes when the window closes.")
                        .font(.system(size: TypeScale.body))
                        .foregroundStyle(Color.strong)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    QuietButton(title: "Continue Without Waiting") { restorer.skipWait() }
                    CardboardButton(title: "Stop", tone: .red) { restorer.abort() }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                Hairline()
            }

            HStack(alignment: .center, spacing: 6) {
                NeutralCheckbox(isOn: $prefs.closeFirst, label: "Close")
                    .help("Before restoring, close windows on every desktop. Apps can ask to save.")

                CloseModeMenu(selection: $prefs.closeMode, active: prefs.closeFirst)
                    .help("""
                        Windows not in the scene: every window except the scene's own, already in place.
                        Apps not in the scene: quits the apps the scene doesn't use, after checking for \
                        unsaved changes, then closes the other windows not in the scene.
                        The scene's windows: every window of the scene's apps.
                        All windows: every window of every app.
                        """)

                Text("before restoring")
                    .font(.system(size: TypeScale.body))
                    .foregroundStyle(Color.soft)
                    .lineLimit(1)
                    .fixedSize()

                Spacer(minLength: 8)

                if restorer.isRunning {
                    Spinner(size: 11)
                }
                if !restorer.status.isEmpty {
                    Text(restorer.status)
                        .font(.system(size: TypeScale.small).monospacedDigit())
                        .foregroundStyle(Color.quiet)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .help(restorer.status)
                        .layoutPriority(-1)
                }
            }
            .padding(.horizontal, 16)
            .frame(height: Layout.footerHeight - 1)
        }
        .background(Color.page)
    }

    private func restore(_ s: SavedScene) {
        Task { await restorer.restore(s, closeFirst: prefs.closeFirst, mode: prefs.closeMode) }
    }

    private func overwrite(_ s: SavedScene) {
        Task {
            var n = await Capture.full(name: s.name, restorer: restorer)
            n.id = s.id
            n.icon = s.icon
            store.replace(n)
            restorer.status = "Updated - \(n.windows.count) window\(n.windows.count == 1 ? "" : "s")"
        }
    }
}

// MARK: - Top bar (§4)

/// Barra in alto da 40 pt: "+" e "-" dopo i semafori, comandi a destra, parte vuota centrale trascinabile.
private struct TopBar: View {
    let fullScreen: Bool
    let hasScenes: Bool
    let selected: SavedScene?
    let isRunning: Bool
    let supported: Bool
    let shortcutsBlocked: Bool
    let onNew: () -> Void
    let onDelete: () -> Void
    let onDuplicate: () -> Void
    let onUpdate: () -> Void
    let onExportSelected: () -> Void
    let onExportAll: () -> Void
    let onImport: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            IconButton(symbol: "plus", size: 32, symbolSize: 15, weight: .medium,
                       label: "New scene from the open windows (⌘N)", action: onNew)
                .keyboardShortcut(shortcutsBlocked ? nil : KeyboardShortcut("n"))
                .disabled(isRunning || !supported)

            IconButton(symbol: "minus", size: 32, symbolSize: 15, weight: .medium,
                       label: "Delete the selected scene (⌘⌫)", action: onDelete)
                .keyboardShortcut(shortcutsBlocked ? nil : KeyboardShortcut(.delete))
                .disabled(selected == nil)

            DragArea().frame(maxWidth: .infinity, maxHeight: .infinity)

            IconButton(symbol: "plus.square.on.square", size: 32, symbolSize: 15, weight: .medium,
                       label: "Duplicate the selected scene (⌘D)", action: onDuplicate)
                .keyboardShortcut(shortcutsBlocked ? nil : KeyboardShortcut("d"))
                .disabled(selected == nil || isRunning)

            IconButton(symbol: "arrow.clockwise", size: 32, symbolSize: 15, weight: .medium,
                       label: "Update the selected scene with the open windows", action: onUpdate)
                .disabled(selected == nil || isRunning || !supported)

            if !hasScenes {
                IconButton(symbol: "square.and.arrow.down", size: 32, symbolSize: 15, weight: .medium,
                           label: "Import scenes", action: onImport)
            } else {
                IconMenu(symbol: "square.and.arrow.up", size: 32, symbolSize: 15, weight: .medium,
                         label: "Export or import scenes") {
                    Button("Export Selected Scene…", action: onExportSelected)
                        .disabled(selected == nil)
                    Button("Export All Scenes…", action: onExportAll)
                    Divider()
                    Button("Import Scenes…", action: onImport)
                }
            }
        }
        .padding(.leading, fullScreen ? WindowChrome.fullScreenInset : WindowChrome.lightsWidth)
        .padding(.trailing, 10)
        .frame(height: WindowChrome.barHeight)
        .background(DragArea())
    }
}

// MARK: - Sidebar (§3, §6, §9, §13)

private struct SceneSidebar: View {
    let scenes: [SavedScene]
    @Binding var selection: UUID?
    var sidebarFocused: FocusState<Bool>.Binding
    let setupIndex: (SavedScene) -> Int
    let onRestore: (SavedScene) -> Void
    let onRename: (SavedScene) -> Void
    let onDuplicate: (SavedScene) -> Void
    let onUpdate: (SavedScene) -> Void
    let onExport: (SavedScene) -> Void
    let onDelete: (SavedScene) -> Void
    let onClearSelection: () -> Void
    let onMoveSelection: (Int) -> Void

    var body: some View {
        GeometryReader { geo in
            if scenes.isEmpty {
                Color.clear
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(spacing: 2) {
                        ForEach(scenes) { s in
                            SceneRow(scene: s, setup: setupIndex(s), selected: selection == s.id)
                                .onTapGesture {
                                    selection = s.id
                                    sidebarFocused.wrappedValue = true
                                }
                                .accessibilityElement(children: .ignore)
                                .accessibilityLabel("\(s.name), \(s.windows.count) windows, \(s.config.label)")
                                .accessibilityAddTraits(selection == s.id ? [.isButton, .isSelected] : .isButton)
                                .accessibilityAction { selection = s.id }
                                .contextMenu {
                                    Button("Restore") { onRestore(s) }
                                    Button("Rename") { onRename(s) }
                                    Button("Duplicate") { onDuplicate(s) }
                                    Button("Update with Current Windows…") { onUpdate(s) }
                                    Button("Export…") { onExport(s) }
                                    Divider()
                                    Button("Delete", role: .destructive) { onDelete(s) }
                                }
                        }
                    }
                    .padding(.horizontal, Layout.sidebarMargin)
                    .padding(.top, 4)
                    .padding(.bottom, Layout.sidebarMargin)
                    .frame(maxWidth: .infinity, minHeight: geo.size.height, alignment: .top)
                    .contentShape(Rectangle())
                    .onTapGesture { onClearSelection() }
                    .overlayScroller()
                }
                .focusable()
                .focusEffectDisabled()
                .focused(sidebarFocused)
                .onKeyPress(.upArrow) { onMoveSelection(-1); return .handled }
                .onKeyPress(.downArrow) { onMoveSelection(1); return .handled }
            }
        }
        .background(Color.window)
    }
}

struct SceneRow: View {
    let scene: SavedScene
    let setup: Int
    let selected: Bool
    @State private var hover = false

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            SceneIconView(icon: scene.icon, size: 19, color: selected ? .strong : .soft)
            VStack(alignment: .leading, spacing: 3) {
                Text(scene.name)
                    .font(.system(size: TypeScale.body, weight: selected ? .medium : .regular))
                    .foregroundStyle(Color.strong)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    ConfigBadge(scene: scene, setup: setup, compact: true)
                    Text("\(scene.windows.count) window\(scene.windows.count == 1 ? "" : "s")")
                        .font(.system(size: TypeScale.small).monospacedDigit())
                        .foregroundStyle(Color.quiet)
                        .lineLimit(1)
                        .fixedSize()
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        // Selezione piatta e neutra (mai blu, mai ombra): rettangolo arrotondato (raggio 7)
        // staccato di `sidebarMargin` da entrambi i bordi della barra laterale, come in Maintenance.
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(selected ? Color.selection : (hover ? Color.primary.opacity(0.05) : Color.clear))
        )
        .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        .onHover { h in withAnimation(Motion.hover) { hover = h } }
    }
}

// MARK: - Config badge ("cartoncino", §12)

/// Etichetta "cartoncino" per la configurazione di monitor: carta e inchiostro fissi in chiaro e scuro.
struct ConfigBadge: View {
    let scene: SavedScene
    let setup: Int
    var compact = false

    private static let monitorTones: [Cardboard] = [.blue, .teal, .plum, .ochre, .yellow, .red]
    private static let macTones: [Cardboard] = [.ochre, .yellow, .plum, .teal, .blue, .red]

    private var tone: Cardboard {
        let list = scene.config == .monitorPlusMac ? Self.monitorTones : Self.macTones
        return list[setup % list.count]
    }

    private var symbol: String { scene.config == .monitorPlusMac ? "display.2" : "laptopcomputer" }

    /// Nomi dei monitor, mostrati nel tooltip (§1.7, §12).
    private var displayNames: String {
        scene.displays.sorted { !$0.isBuiltin && $1.isBuiltin }.map(\.name).joined(separator: " + ")
    }

    var body: some View {
        Group {
            if compact {
                Image(systemName: symbol)
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(tone.ink)
                    .padding(.horizontal, 5)
                    .frame(height: 16)
                    .background(Capsule().fill(tone.paper))
                    .overlay(Capsule().strokeBorder(tone.ink.opacity(0.18), lineWidth: 0.75))
            } else {
                HStack(spacing: 5) {
                    Image(systemName: symbol)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(tone.ink)
                    Text(scene.config.label)
                        .font(.system(size: TypeScale.small, weight: .medium))
                        .foregroundStyle(tone.ink)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Capsule().fill(tone.paper))
                .overlay(Capsule().strokeBorder(tone.ink.opacity(0.18), lineWidth: 0.75))
            }
        }
        .help(displayNames)
        .accessibilityLabel("\(scene.config.label): \(displayNames)")
    }
}

// MARK: - Scene detail (§5, §6, §9)

struct SceneDetail: View {
    let scene: SavedScene
    @Binding var editingTitle: Bool
    let shortcutsBlocked: Bool
    let restore: () -> Void
    let abort: () -> Void
    let onRename: (String) -> Void
    let onIcon: (String) -> Void
    @EnvironmentObject var restorer: Restorer
    @EnvironmentObject var store: SceneStore
    @State private var collapsed: Set<String> = []
    @State private var animatingSection = false
    @State private var settleWork: DispatchWorkItem?

    private struct GroupItem: Identifiable {
        var id: String { "\(display.uuid)-\(ordinal)" }
        let display: SavedDisplay
        let ordinal: Int
        let windows: [SavedWindow]
    }

    private var groups: [GroupItem] {
        scene.displays.sorted { !$0.isBuiltin && $1.isBuiltin }.flatMap { d in
            Set(scene.windows.filter { $0.displayUUID == d.uuid }.map(\.desktopOrdinal)).sorted().map { o in
                GroupItem(display: d, ordinal: o,
                          windows: scene.windows.filter { $0.displayUUID == d.uuid && $0.desktopOrdinal == o })
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Intestazione della pagina (§5: titolo 21 semibold, azione principale rialzata e neutra).
            HStack(alignment: .center, spacing: 12) {
                TitleEditor(
                    scene: scene,
                    editing: $editingTitle,
                    setup: store.setupIndex(scene),
                    onRename: onRename,
                    onIcon: onIcon
                )
                Spacer(minLength: 12)
                RestoreButton(
                    isRunning: restorer.isRunning,
                    disabled: !CGS.supported,
                    shortcutEnabled: !shortcutsBlocked && !editingTitle,
                    onRestore: restore,
                    onStop: abort
                )
            }
            .padding(.horizontal, Layout.pageMargin)
            .padding(.top, 20)
            .padding(.bottom, 16)

            Hairline()

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if groups.isEmpty {
                        let well = RoundedRectangle(cornerRadius: 10, style: .continuous)
                        Text("This scene has no saved windows.")
                            .font(.system(size: TypeScale.body))
                            .foregroundStyle(Color.quiet)
                            .padding(16)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(well.fill(Color.primary.opacity(0.035)))
                            .overlay(well.strokeBorder(Color.primary.opacity(0.05), lineWidth: 1))
                            .padding(.horizontal, Layout.pageMargin)
                            .padding(.top, 18)
                    } else {
                        ForEach(Array(groups.enumerated()), id: \.element.id) { index, g in
                            DesktopSection(
                                title: "\(g.display.name) - Desktop \(g.ordinal)",
                                note: g.display.isBuiltin ? "Built-in" : "External",
                                windows: g.windows,
                                isFirst: index == 0,
                                isOpen: !collapsed.contains(g.id),
                                rowsInteractive: !animatingSection,
                                onToggle: { toggleSection(g.id) }
                            )
                        }
                    }
                }
                .padding(.bottom, 40)
                .overlayScroller()
            }
        }
        .onChange(of: scene.id) { _, _ in collapsed = [] }
    }

    private func toggleSection(_ id: String) {
        // Blocca passaggi e clic sulle righe mentre l'elenco cambia altezza; sblocca con timer 0,45 s (§9).
        settleWork?.cancel()
        animatingSection = true
        withAnimation(Motion.anim(Motion.standard)) {
            if collapsed.contains(id) { collapsed.remove(id) } else { collapsed.insert(id) }
        }
        let work = DispatchWorkItem { animatingSection = false }
        settleWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: work)
    }
}

/// Sezione richiudibile di un desktop direttamente sulla pagina (§1.5, §6, §9).
private struct DesktopSection: View {
    let title: String
    let note: String
    let windows: [SavedWindow]
    let isFirst: Bool
    let isOpen: Bool
    let rowsInteractive: Bool
    let onToggle: () -> Void
    @State private var hover = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: onToggle) {
                HStack(alignment: .center, spacing: 8) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Color.quiet)
                        .rotationEffect(.degrees(isOpen ? 90 : 0))
                        .frame(width: 12, alignment: .center)
                    Text(title)
                        .font(.system(size: TypeScale.large, weight: .semibold))
                        .foregroundStyle(hover ? Color.strong : Color.soft)
                        .lineLimit(1)
                    Text("\(windows.count)")
                        .font(.system(size: TypeScale.body).monospacedDigit())
                        .foregroundStyle(Color.quiet)
                    if isOpen || hover {
                        Text(note)
                            .font(.system(size: TypeScale.small))
                            .foregroundStyle(Color.quiet)
                            .transition(.opacity)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, Layout.pageMargin)
                .padding(.vertical, 14)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { h in withAnimation(Motion.hover) { hover = h } }
            .padding(.top, isFirst ? 0 : 20)

            if isOpen {
                VStack(spacing: 0) {
                    ForEach(Array(windows.enumerated()), id: \.element.id) { index, w in
                        WindowRow(window: w, striped: !index.isMultiple(of: 2))
                    }
                }
                .allowsHitTesting(rowsInteractive)
                .transition(.opacity)
            }
        }
    }
}

/// Pulsante "Restore": rialzato e neutro (§1.3, §7); durante il ripristino mostra la rotellina
/// e, al passaggio del mouse, "stop" per fermarlo.
private struct RestoreButton: View {
    let isRunning: Bool
    let disabled: Bool
    let shortcutEnabled: Bool
    let onRestore: () -> Void
    let onStop: () -> Void
    @State private var hover = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
        Button {
            if isRunning { onStop() } else { onRestore() }
        } label: {
            HStack(spacing: 6) {
                if isRunning {
                    if hover {
                        Image(systemName: "stop.fill")
                            .font(.system(size: 9, weight: .bold))
                            .frame(width: 12, height: 12)
                        Text("Stop")
                            .font(.system(size: TypeScale.body, weight: .medium))
                    } else {
                        Spinner(size: 11)
                        Text("Restoring")
                            .font(.system(size: TypeScale.body, weight: .medium))
                    }
                } else {
                    Image(systemName: "play.fill")
                        .font(.system(size: 10, weight: .semibold))
                    Text("Restore")
                        .font(.system(size: TypeScale.body, weight: .medium))
                }
            }
            .foregroundStyle(disabled && !isRunning ? Color.primary.opacity(0.35) : Color.strong)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .raised(shape, strong: (!disabled || isRunning) && hover)
            .overlay(shape.fill(Color.primary.opacity((!disabled || isRunning) && hover ? 0.035 : 0)))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .keyboardShortcut(shortcutEnabled && !isRunning ? KeyboardShortcut("r") : nil)
        .disabled(disabled && !isRunning)
        .help(isRunning ? "Stop restoring" : "Restore the scene (⌘R)")
        .accessibilityLabel(isRunning ? "Stop restoring" : "Restore")
        .onHover { h in withAnimation(Motion.hover) { hover = h } }
    }
}

struct WindowRow: View {
    let window: SavedWindow
    var striped: Bool = false
    @State private var hover = false

    /// Titolo senza il nome dell'app ripetuto in fondo («Documento - App» → «Documento»).
    private var shortTitle: String? {
        guard var t = window.title, t != window.appName else { return nil }
        for sep in [" - ", " \u{2013} ", " \u{2014} ", " | "] where t.hasSuffix(sep + window.appName) {
            t = String(t.dropLast(sep.count + window.appName.count))
        }
        return t.trimmingCharacters(in: CharacterSet(charactersIn: " •"))
    }

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: window.appPath))
                .resizable()
                .interpolation(.high)
                .frame(width: 20, height: 20)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(window.appName)
                        .font(.system(size: TypeScale.body, weight: .medium))
                        .foregroundStyle(Color.strong)
                    if let t = shortTitle, !t.isEmpty {
                        Text(t)
                            .font(.system(size: TypeScale.body))
                            .foregroundStyle(Color.soft)
                            .textSelection(.enabled)
                    }
                }
                .lineLimit(1)

                if let s = window.content.summary {
                    Text(s + (window.content.documentFromTitle == true ? " (from title)" : ""))
                        .font(.system(size: TypeScale.small))
                        .foregroundStyle(Color.quiet)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                }
            }

            Spacer(minLength: 8)

            if window.minimized == true {
                Text("Minimized")
                    .font(.system(size: TypeScale.small))
                    .foregroundStyle(Color.quiet)
            }

            Text(verbatim: "\(Int(window.frame.width))×\(Int(window.frame.height))")
                .font(.system(size: TypeScale.small).monospacedDigit())
                .foregroundStyle(Color.quiet)
        }
        .padding(.horizontal, Layout.pageMargin)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(hover ? Color.primary.opacity(0.05) : (striped ? Color.stripe : Color.clear))
        .onHover { h in withAnimation(Motion.hover) { hover = h } }
    }
}

/// Stato vuoto del foglio principale: incavo leggero (§13), allineato a sinistra, niente "+" disegnato.
private struct EmptyDetailState: View {
    let hasScenes: Bool

    var body: some View {
        let well = RoundedRectangle(cornerRadius: 10, style: .continuous)
        VStack(alignment: .leading, spacing: 6) {
            Text(hasScenes ? "No scene selected" : "No saved scenes")
                .font(.system(size: TypeScale.large, weight: .semibold))
                .foregroundStyle(Color.soft)
            Text(hasScenes
                 ? "Choose a scene from the sidebar to inspect its windows or restore it."
                 : "Use the add button in the top bar to save your open windows and desktops.")
                .font(.system(size: TypeScale.body))
                .foregroundStyle(Color.quiet)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(20)
        .frame(maxWidth: 380, alignment: .leading)
        .background(well.fill(Color.primary.opacity(0.035)))
        .overlay(well.strokeBorder(Color.primary.opacity(0.05), lineWidth: 1))
        .padding(.horizontal, Layout.pageMargin)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Footer menu (§1.3, §3)

/// Menu neutro e rialzato per scegliere quali finestre chiudere prima del ripristino.
private struct CloseModeMenu: View {
    @Binding var selection: CloseMode
    let active: Bool
    @State private var hover = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        Menu {
            ForEach(CloseMode.allCases) { mode in
                Button {
                    selection = mode
                } label: {
                    if mode == selection {
                        Label(mode.label, systemImage: "checkmark")
                    } else {
                        Text(mode.label)
                    }
                }
            }
        } label: {
            HStack(spacing: 5) {
                Text(selection.label)
                    .font(.system(size: TypeScale.body, weight: .medium))
                    .foregroundStyle(active ? Color.strong : Color.quiet)
                    .lineLimit(1)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(Color.quiet)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .raised(shape, strong: hover)
            .overlay(shape.fill(Color.primary.opacity(hover ? 0.035 : 0)))
            .contentShape(shape)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .onHover { h in withAnimation(Motion.hover) { hover = h } }
    }
}

// MARK: - Banners (§1.2, §12)

/// macOS ha cambiato le funzioni private con cui Scene legge i desktop.
struct UnsupportedBanner: View {
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                CardboardDot(symbol: "exclamationmark.triangle", tone: .red, size: 18)
                Text("Scene can't read desktops on this version of macOS. Saving and restoring are turned off. Your saved scenes are kept.")
                    .font(.system(size: TypeScale.body))
                    .foregroundStyle(Color.soft)
                    .lineLimit(3)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Layout.pageMargin)
            .padding(.vertical, 10)
            Hairline()
        }
        .background(Color.page)
        .onAppear { Log.write("PRIVATE API unavailable: missing \(CGS.missing)") }
    }
}

struct PermissionBanner: View {
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                CardboardDot(symbol: "exclamationmark.triangle", tone: .ochre, size: 18)
                Text("Scene needs Accessibility access to move windows and switch desktops.")
                    .font(.system(size: TypeScale.body))
                    .foregroundStyle(Color.soft)
                    .lineLimit(3)
                Spacer(minLength: 8)
                QuietButton(title: "Open Settings") { Permissions.openAccessibilitySettings() }
            }
            .padding(.horizontal, Layout.pageMargin)
            .padding(.vertical, 9)
            Hairline()
        }
        .background(Color.page)
    }
}

// MARK: - Title editor (§5, §8)

/// Icona, titolo (21 pt semibold, clic per rinominare) e metadati in testa alla pagina della scena.
struct TitleEditor: View {
    let scene: SavedScene
    @Binding var editing: Bool
    let setup: Int
    let onRename: (String) -> Void
    let onIcon: (String) -> Void
    @State private var showIconPicker = false
    @State private var iconHover = false
    @State private var titleHover = false
    @State private var fieldWidth: CGFloat = 140

    private static func width(for text: String) -> CGFloat {
        let w = (text as NSString).size(withAttributes: [.font: RenameField.font]).width
        return min(max(w + 18, 80), 340)
    }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Button {
                showIconPicker.toggle()
            } label: {
                ZStack {
                    Capsule().fill(Color.primary.opacity(showIconPicker ? 0.12 : (iconHover ? 0.12 : 0.04)))
                    SceneIconView(icon: scene.icon, size: 22, color: iconHover || showIconPicker ? .strong : .soft)
                }
                .frame(width: 34, height: 34)
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .onHover { h in withAnimation(Motion.hover) { iconHover = h } }
            .help("Change icon")
            .accessibilityLabel("Change icon")
            .popover(isPresented: $showIconPicker, arrowEdge: .bottom) {
                IconPicker(icon: scene.icon) {
                    onIcon($0)
                    showIconPicker = false
                }
                .tint(.primary)
                .focusEffectDisabled()
            }

            VStack(alignment: .leading, spacing: 5) {
                if editing {
                    let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
                    RenameField(initial: scene.name, onText: { fieldWidth = Self.width(for: $0) }) { result in
                        if let n = result?.trimmingCharacters(in: .whitespaces), !n.isEmpty, n != scene.name {
                            onRename(n)
                        }
                        editing = false
                    }
                    .frame(width: fieldWidth, height: 26)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(
                        shape.fill(Color.raised)
                            .shadow(color: Color.raisedShadow, radius: 3, y: 1)
                            .overlay(shape.strokeBorder(Color.primary.opacity(0.14), lineWidth: 1))
                    )
                    .onAppear { fieldWidth = Self.width(for: scene.name) }
                } else {
                    Text(scene.name)
                        .font(.system(size: TypeScale.title, weight: .semibold))
                        .foregroundStyle(Color.strong)
                        .lineLimit(1)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(Color.primary.opacity(titleHover ? 0.06 : 0))
                        )
                        .padding(.leading, -6)
                        .contentShape(Rectangle())
                        .onHover { h in withAnimation(Motion.hover) { titleHover = h } }
                        .onTapGesture { editing = true }
                        .help("Click to rename")
                }

                HStack(spacing: 8) {
                    ConfigBadge(scene: scene, setup: setup, compact: false)
                    Text(scene.created.formatted(date: .abbreviated, time: .shortened))
                        .font(.system(size: TypeScale.small))
                        .foregroundStyle(Color.quiet)
                }
            }
        }
    }
}

/// Campo AppKit: prende il fuoco appena compare. Invio conferma, Esc annulla, clic altrove conferma (§8).
struct RenameField: NSViewRepresentable {
    static let font = NSFont.systemFont(ofSize: TypeScale.title, weight: .semibold)
    let initial: String
    var onText: (String) -> Void = { _ in }
    let done: (String?) -> Void   // nil = annullato

    func makeCoordinator() -> Coordinator { Coordinator(onText: onText, done: done) }

    func makeNSView(context: Context) -> NSTextField {
        let f = NSTextField(string: initial)
        f.font = Self.font
        f.textColor = .labelColor
        f.isBezeled = false
        f.isBordered = false
        f.drawsBackground = false
        f.focusRingType = .none
        f.delegate = context.coordinator
        DispatchQueue.main.async {
            f.window?.makeFirstResponder(f)
            f.currentEditor()?.selectAll(nil)
        }
        return f
    }

    func updateNSView(_ nsView: NSTextField, context: Context) {}

    final class Coordinator: NSObject, NSTextFieldDelegate {
        let onText: (String) -> Void
        let done: (String?) -> Void
        private var finished = false
        init(onText: @escaping (String) -> Void, done: @escaping (String?) -> Void) {
            self.onText = onText; self.done = done
        }

        func controlTextDidChange(_ obj: Notification) {
            if let f = obj.object as? NSTextField { onText(f.stringValue) }
        }

        private func finish(_ value: String?) {
            guard !finished else { return }
            finished = true
            done(value)
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            if selector == #selector(NSResponder.cancelOperation(_:)) { finish(nil); return true }
            if selector == #selector(NSResponder.insertNewline(_:)) { finish(textView.string); return true }
            return false
        }

        func controlTextDidEndEditing(_ obj: Notification) {
            finish((obj.object as? NSTextField)?.stringValue)
        }
    }
}

// MARK: - Popups (§3, §8, §14)

private struct NamePromptPopup: View {
    let title: String
    let action: String
    @State private var name: String
    let onCancel: () -> Void
    let onDone: (String) -> Void
    @FocusState private var focused: Bool

    init(title: String, action: String, initialName: String,
         onCancel: @escaping () -> Void, onDone: @escaping (String) -> Void) {
        self.title = title
        self.action = action
        _name = State(initialValue: initialName)
        self.onCancel = onCancel
        self.onDone = onDone
    }

    private var canCommit: Bool { !name.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        let fieldShape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        PopupOverlay(title: title, maxWidth: 360, onClose: onCancel) {
            VStack(alignment: .leading, spacing: 14) {
                ZStack(alignment: .leading) {
                    if name.isEmpty {
                        Text("Scene name")
                            .font(.system(size: TypeScale.large))
                            .foregroundStyle(Color.quiet)
                            .allowsHitTesting(false)
                    }
                    TextField("", text: $name)
                        .textFieldStyle(.plain)
                        .font(.system(size: TypeScale.large))
                        .foregroundStyle(Color.strong)
                        .focused($focused)
                        .focusEffectDisabled()
                        .onSubmit(commit)
                }
                .padding(.horizontal, 12)
                .frame(height: 36)
                .background(
                    fieldShape.fill(Color.raised)
                        .shadow(color: Color.raisedShadow, radius: focused ? 3 : 1.5, y: 1)
                        .overlay(fieldShape.strokeBorder(focused ? Color.primary.opacity(0.14) : Color.raisedEdge, lineWidth: 1))
                )

                HStack(spacing: 8) {
                    Spacer(minLength: 0)
                    QuietButton(title: "Cancel", action: onCancel)
                    RaisedButton(title: action, action: commit)
                        .keyboardShortcut(.defaultAction)
                        .disabled(!canCommit)
                }
            }
            .onAppear {
                DispatchQueue.main.async { focused = true }
            }
        }
    }

    private func commit() {
        let n = name.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty else { return }
        onDone(n)
    }
}

private struct ConfirmPopup: View {
    let title: String
    let message: String
    let action: String
    let tone: Cardboard
    let onCancel: () -> Void
    let onConfirm: () -> Void

    var body: some View {
        PopupOverlay(title: title, maxWidth: 400, onClose: onCancel) {
            VStack(alignment: .leading, spacing: 16) {
                Text(message)
                    .font(.system(size: TypeScale.body))
                    .foregroundStyle(Color.soft)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 8) {
                    Spacer(minLength: 0)
                    QuietButton(title: "Cancel", action: onCancel)
                    CardboardButton(title: action, tone: tone, action: onConfirm)
                        .keyboardShortcut(.defaultAction)
                }
            }
        }
    }
}

// MARK: - Export / Import

/// Pannelli di esportazione e importazione (usati dalla barra in alto e dal menu Archivio).
enum SceneFiles {
    @MainActor
    static func export(_ store: SceneStore, only ids: Set<UUID>?, suggested: String) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = suggested + ".json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try store.exportData(ids).write(to: url, options: .atomic) }
        catch { NSAlert(error: error).runModal() }
    }

    @MainActor
    static func importScenes(_ store: SceneStore, restorer: Restorer) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        var total = 0
        for url in panel.urls {
            do { total += try store.importData(Data(contentsOf: url)) }
            catch {
                let a = NSAlert()
                a.messageText = "Couldn't import \"\(url.lastPathComponent)\""
                a.informativeText = "The file doesn't contain valid scenes."
                a.runModal()
            }
        }
        if total > 0 { restorer.status = total == 1 ? "Imported 1 scene" : "Imported \(total) scenes" }
    }
}

// MARK: - Settings (§1.3, §2, §5, §6)

struct SettingsView: View {
    @EnvironmentObject var prefs: Prefs

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 0) {
                Text("Shortcuts for switching desktops")
                    .font(.system(size: TypeScale.large, weight: .semibold))
                    .foregroundStyle(Color.strong)
                    .padding(.bottom, 8)

                ShortcutField(label: "Desktop to the left", shortcut: $prefs.left)
                Hairline()
                ShortcutField(label: "Desktop to the right", shortcut: $prefs.right)

                HStack(alignment: .center, spacing: 12) {
                    Text("Must match System Settings > Keyboard > Keyboard Shortcuts > Mission Control.")
                        .font(.system(size: TypeScale.small))
                        .foregroundStyle(Color.quiet)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    QuietButton(title: "Use System Shortcuts") {
                        prefs.left = .defaultLeft
                        prefs.right = .defaultRight
                    }
                }
                .padding(.top, 10)
            }

            Hairline()

            VStack(alignment: .leading, spacing: 8) {
                Text("Pause after each desktop switch")
                    .font(.system(size: TypeScale.large, weight: .semibold))
                    .foregroundStyle(Color.strong)

                HStack(spacing: 12) {
                    NeutralSlider(value: $prefs.settleDelay, range: 0.1...1.5, step: 0.05)
                    Text(String(format: "%.2f s", prefs.settleDelay))
                        .font(.system(size: TypeScale.body).monospacedDigit())
                        .foregroundStyle(Color.quiet)
                        .frame(width: 48, alignment: .trailing)
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 18)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
        .background(Color.page)
        .tint(.primary)
        .focusEffectDisabled()
    }
}

struct ShortcutField: View {
    let label: String
    @Binding var shortcut: Shortcut
    @State private var recording = false
    @State private var hover = false
    @State private var monitor: Any?

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
        HStack(spacing: 12) {
            Text(label)
                .font(.system(size: TypeScale.body))
                .foregroundStyle(Color.strong)
            Spacer()
            Button {
                recording ? stop() : start()
            } label: {
                Text(recording ? "Press shortcut…" : shortcut.display)
                    .font(.system(size: TypeScale.body, weight: .medium).monospacedDigit())
                    .foregroundStyle(recording ? Color.soft : Color.strong)
                    .frame(minWidth: 132)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .raised(shape, strong: recording || hover)
                    .overlay(shape.strokeBorder(recording ? Color.primary.opacity(0.22) : Color.clear, lineWidth: 1))
                    .overlay(shape.fill(Color.primary.opacity(hover && !recording ? 0.035 : 0)))
                    .contentShape(shape)
            }
            .buttonStyle(.plain)
            .onHover { h in withAnimation(Motion.hover) { hover = h } }
        }
        .padding(.vertical, 8)
        .onDisappear(perform: stop)
    }

    private func start() {
        recording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
            if e.keyCode == 53 { stop(); return nil }   // Esc annulla
            if let s = Shortcut(event: e) { shortcut = s; stop(); return nil }
            return nil
        }
    }

    private func stop() {
        recording = false
        if let m = monitor { NSEvent.removeMonitor(m); monitor = nil }
    }
}

