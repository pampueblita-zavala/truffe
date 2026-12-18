import AppKit
import Combine
import SwiftUI

final class FloatingPanel: NSPanel {
    override var canBecomeKey: Bool { true }

    init(rect: NSRect) {
        super.init(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isMovableByWindowBackground = true
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    let store = Store()
    var panel: FloatingPanel!
    var dogWindow: FloatingPanel?
    var statusItem: NSStatusItem!
    var timer: Timer?
    var bag = Set<AnyCancellable>()
    var topLeft = NSPoint.zero
    var dogHide: DispatchWorkItem?
    var dogItemId: String?
    // Balades de rappel
    var lastWalk = Date()
    var reminded: [String: Date] = [:]
    var snoozed: [String: Date] = [:]

    func applicationDidFinishLaunching(_ n: Notification) {
        let vf = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        topLeft = NSPoint(x: vf.minX + 10, y: vf.maxY - 60)

        let host = NSHostingController(rootView: PanelView(store: store))
        host.sizingOptions = [.preferredContentSize]
        panel = FloatingPanel(rect: NSRect(x: topLeft.x, y: topLeft.y - 300, width: 290, height: 300))
        panel.contentViewController = host
        panel.orderFrontRegardless()

        NotificationCenter.default.addObserver(forName: NSWindow.didResizeNotification, object: panel, queue: .main) { [weak self] _ in
            self?.pinTop()
        }
        NotificationCenter.default.addObserver(forName: NSWindow.didMoveNotification, object: panel, queue: .main) { [weak self] _ in
            guard let self else { return }
            self.topLeft = NSPoint(x: self.panel.frame.minX, y: self.panel.frame.maxY)
        }

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.image = NSImage(systemSymbolName: "pawprint", accessibilityDescription: "Truffe")
        statusItem.button?.imagePosition = .imageLeading
        let menu = NSMenu()
        menu.addItem(withTitle: "Afficher ou masquer le panneau", action: #selector(togglePanel), keyEquivalent: "")
        menu.addItem(withTitle: "Trier les conversations en pause", action: #selector(review), keyEquivalent: "")
        menu.addItem(withTitle: "Faire courir Truffe", action: #selector(testDog), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quitter Truffe", action: #selector(quit), keyEquivalent: "q")
        menu.items.forEach { $0.target = self }
        statusItem.menu = menu

        store.$items
            .receive(on: RunLoop.main)
            .sink { [weak self] items in
                self?.updateStatus()
                // La demande a reçu une réponse (ici ou dans Claude) : le chien s'en va.
                if let self, let id = self.dogItemId, !items.contains(where: { $0.id == id && $0.statut.prioritaire }) {
                    self.hideDog()
                }
            }
            .store(in: &bag)

        store.$backlog
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in DispatchQueue.main.async { self?.updateStatus() } }
            .store(in: &bag)

        store.onHide = { [weak self] in self?.panel.orderOut(nil) }

        store.onStillWaiting = { [weak self] item in
            let open = Item(id: item.id, title: item.title, statut: .bloque, detail: item.detail,
                            since: item.since, cliId: item.cliId, decisionUntil: nil, stamp: item.stamp)
            self?.runDog("C'est envoyé ! Si Claude attend encore ton OK, c'est par ici", item: open)
            self?.dogItemId = nil
        }

        store.onNewBlocked = { [weak self] nouveaux in
            guard let first = nouveaux.first else { return }
            let extra = nouveaux.count > 1 ? " (+\(nouveaux.count - 1))" : ""
            self?.store.expanded = true
            self?.panel.orderFrontRegardless()
            self?.runDog("Ouaf ! « \(first.title) » attend ton OK\(extra)", item: first)
        }

        store.refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.store.refresh() }
        Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in self?.maybeWalk() }
    }

    func pinTop() {
        let f = panel.frame
        let target = NSPoint(x: topLeft.x, y: topLeft.y - f.height)
        if abs(f.minX - target.x) > 0.5 || abs(f.minY - target.y) > 0.5 {
            panel.setFrameOrigin(target)
        }
    }

    func updateStatus() {
        let n = store.prioriteCount
        statusItem.button?.title = n > 0 ? " \(n)" : ""
        // Patte de la barre de menus aux couleurs de l'humeur
        // Couleur seulement pour alerter (réponse ou blocage) ; sinon patte monochrome du système.
        let alert = store.mood == .attend || store.mood == .urgent
        var conf = NSImage.SymbolConfiguration(pointSize: 14, weight: .semibold)
        if alert { conf = conf.applying(NSImage.SymbolConfiguration(paletteColors: [store.mood.nsColor])) }
        let img = NSImage(systemSymbolName: "pawprint.fill", accessibilityDescription: "Truffe")?
            .withSymbolConfiguration(conf)
        img?.isTemplate = !alert
        statusItem.button?.image = img
    }

    func runDog(_ message: String, item: Item?, snooze: (() -> Void)? = nil, primary: (String, () -> Void)? = nil) {
        let vf = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let rect = NSRect(x: vf.minX + 10, y: vf.minY + 10, width: 560, height: 140)
        dogWindow?.orderOut(nil)
        let w = FloatingPanel(rect: rect)
        w.isMovableByWindowBackground = false
        let scene = DogScene(message: message, item: item, store: store,
                             onOpen: { [weak self] in
                                 if let item { openItem(item) }
                                 self?.hideDog()
                             },
                             onDone: { [weak self] in self?.hideDog() },
                             onSnooze: snooze.map { s in { [weak self] in s(); self?.hideDog() } },
                             primary: primary)
        w.contentView = NSHostingView(rootView: scene)
        w.orderFrontRegardless()
        dogWindow = w
        dogItemId = item?.id
        dogHide?.cancel()
        let hide = DispatchWorkItem { [weak self] in self?.hideDog() }
        dogHide = hide
        // Le chien reste tant que la fenêtre de décision est ouverte (au moins 12 s).
        let stay = max(12, (item?.decisionUntil?.timeIntervalSinceNow ?? 0) + 2)
        DispatchQueue.main.asyncAfter(deadline: .now() + stay, execute: hide)
    }

    /// Si quelque chose attend depuis plus de 15 min, Truffe repasse (au plus toutes les 20 min,
    /// et pas plus d'une fois par heure pour la même chose). « Plus tard » = 2 h de calme.
    @objc func review() {
        store.startReview()
        panel.orderFrontRegardless()
    }

    /// Une fois par jour, à partir de 8 h : « On fait le tri des conversations en pause ? »
    func maybeMorningReview() -> Bool {
        let now = Date()
        guard Calendar.current.component(.hour, from: now) >= 8,
              store.lastReviewDay != Store.today(),
              dogWindow?.isVisible != true else { return false }
        let n = store.count(.sommeil)
        guard n > 0 else { return false }
        store.lastReviewDay = Store.today()   // une seule fois par jour, même si tu dis « plus tard »
        store.save()
        lastWalk = now
        let msg = n == 1 ? "Bonjour ! 1 conversation est en pause. On fait le tri ?"
                         : "Bonjour ! \(n) conversations sont en pause. On fait le tri ?"
        runDog(msg, item: nil, snooze: {}, primary: ("Trier", { [weak self] in self?.review() }))
        return true
    }

    func maybeWalk() {
        if maybeMorningReview() { return }
        let now = Date()
        guard dogWindow?.isVisible != true, now.timeIntervalSince(lastWalk) > 20 * 60 else { return }
        let candidate = store.items
            .filter { $0.statut.prioritaire }
            .filter { now.timeIntervalSince($0.since) > 15 * 60 && now.timeIntervalSince($0.since) < 24 * 3600 }
            .filter { (snoozed[$0.id] ?? .distantPast) < now }
            .filter { now.timeIntervalSince(reminded[$0.id] ?? .distantPast) > 3600 }
            .first
        guard let it = candidate else { return }
        lastWalk = now
        reminded[it.id] = now
        let wait = ago(it.since, now: now)
        let msg = it.statut == .bloque
            ? "Psst… « \(it.title) » est bloqué depuis \(wait)"
            : "Psst… « \(it.title) » attend ta réponse depuis \(wait)"
        runDog(msg, item: it, snooze: { [weak self] in self?.snoozed[it.id] = Date().addingTimeInterval(2 * 3600) })
    }

    func hideDog() {
        dogHide?.cancel()
        dogItemId = nil
        dogWindow?.orderOut(nil)
    }

    @objc func togglePanel() {
        if panel.isVisible { panel.orderOut(nil) } else { panel.orderFrontRegardless() }
    }

    @objc func testDog() { runDog("Ouaf ! Je surveille tes agents.", item: nil) }

    @objc func quit() { NSApp.terminate(nil) }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
// Papier glacé : toujours en apparence claire.
app.appearance = NSAppearance(named: .aqua)
app.run()
