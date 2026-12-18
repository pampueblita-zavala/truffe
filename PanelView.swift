import AppKit
import SwiftUI

func openItem(_ it: Item) {
    guard let u = it.link else { return }
    NSWorkspace.shared.open(u)
    // Ramène Claude devant, même s'il était caché ou sur un autre bureau.
    NSRunningApplication.runningApplications(withBundleIdentifier: "com.anthropic.claudefordesktop")
        .first?.activate()
}

/// Petit bouton texte discret (trier sans encombrer).
struct TextAction: View {
    let title: String
    let help: String
    let action: () -> Void
    @State private var hover = false

    init(_ title: String, help: String, action: @escaping () -> Void) {
        self.title = title; self.help = help; self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .underline(hover)
        }
        .buttonStyle(.plain)
        .foregroundStyle(hover ? Color.primary : Color.secondary)
        .onHover { hover = $0 }
        .help(help)
    }
}

// MARK: - Verre

extension View {
    /// Papier glacé : verre dépoli blanc (Liquid Glass sur macOS 26), sans bordure blanche.
    @ViewBuilder
    func paperGlass(radius: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        if #available(macOS 26.0, *) {
            self.background(shape.fill(Color.white.opacity(0.45)))
                .glassEffect(.regular, in: shape)
                .paperEdge(shape)
        } else {
            self.background(shape.fill(Color.white.opacity(0.55)))
                .background(.regularMaterial, in: shape)
                .paperEdge(shape)
        }
    }

    /// Visible sur du blanc grâce à l'ombre, pas à une bordure : liseré gris presque invisible
    /// + ombre de contact + ombre douce portée.
    fileprivate func paperEdge<S: InsettableShape>(_ shape: S) -> some View {
        self.overlay(shape.strokeBorder(Color.black.opacity(0.10), lineWidth: 0.5))
            .shadow(color: .black.opacity(0.10), radius: 1, y: 1)
            .shadow(color: .black.opacity(0.18), radius: 12, y: 6)
    }
}

struct IconButton: View {
    let symbol: String
    let help: String
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .frame(width: 24, height: 24)
                .background(Circle().fill(Color.primary.opacity(hover ? 0.12 : 0.06)))
        }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .onHover { hover = $0 }
        .help(help)
        .accessibilityLabel(help)
    }
}

// MARK: - Panneau

struct PanelView: View {
    @ObservedObject var store: Store
    @State private var showOthers = false
    @State private var adding = false
    @State private var newTask = ""
    @FocusState private var fieldFocused: Bool

    var body: some View {
        Group {
            if store.expanded { full } else { strip }
        }
        .fixedSize()
        .padding(18) // place pour l'ombre
    }

    // MARK: Barre réduite

    private var strip: some View {
        StripButton(store: store) { store.expanded = true }
    }

    // MARK: Panneau ouvert

    private var waitingCount: Int { store.prioriteCount }

    private var full: some View {
        VStack(alignment: .leading, spacing: 0) {
            header

            if store.reviewing { review }

            ForEach([Statut.bloque, .repondre, .relire, .reprendre], id: \.self) { st in
                section(st)
            }

            others
            tasks
        }
        .frame(width: 300)
        .padding(.bottom, 6)
        .paperGlass(radius: 18)
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 8) {
            MoodDog(mood: store.mood, scale: 1.4)
                .contentShape(Rectangle())
                .onTapGesture { store.expanded = false }
                .help("Replier Truffe")
            VStack(alignment: .leading, spacing: 1) {
                Text("Truffe").font(.system(size: 13, weight: .semibold))
                Text(summary)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            IconButton(symbol: "xmark", help: "Masquer (réouvrir avec la patte dans la barre de menus)") {
                store.onHide?()
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 12)
        .padding(.bottom, 6)
    }

    private var summary: String {
        let todo = store.count(.relire) + store.backlog.count
        switch store.mood {
        case .sieste: return "Rien ne t'attend, je fais la sieste"
        case .aFaire: return todo == 1 ? "Rien d'urgent, 1 chose à regarder" : "Rien d'urgent, \(todo) choses à regarder"
        case .attend, .urgent:
            return waitingCount == 1 ? "1 chose t'attend" : "\(waitingCount) choses t'attendent"
        }
    }

    @ViewBuilder
    private func section(_ st: Statut, header: Bool = true) -> some View {
        let list = store.items.filter { $0.statut == st }
        if !list.isEmpty {
            if header {
                HStack(spacing: 6) {
                    Text(st.label).font(.system(size: 11, weight: .semibold))
                    Text(st.hint).font(.system(size: 11)).foregroundStyle(.secondary)
                    Spacer()
                    Text("\(list.count)").font(.system(size: 11)).foregroundStyle(.secondary)
                }
                .foregroundStyle(.primary)
                .padding(.horizontal, 14)
                .padding(.top, 10)
                .padding(.bottom, 4)
            }
            VStack(spacing: 4) {
                ForEach(list.prefix(6)) { it in Row(item: it, store: store) }
            }
            .padding(.horizontal, 8)
            if list.count > 6 {
                Text("et \(list.count - 6) de plus")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 14)
                    .padding(.top, 4)
            }
        }
    }

    // MARK: Autres sessions (rien à valider)

    @ViewBuilder
    private var others: some View {
        let working = store.items.filter { $0.statut == .enCours }
        let idle = store.items.filter { $0.statut == .sommeil }
        if !working.isEmpty || !idle.isEmpty {
            Button { withAnimation(.easeOut(duration: 0.2)) { showOthers.toggle() } } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .rotationEffect(.degrees(showOthers ? 90 : 0))
                    Text("Rien à valider").font(.system(size: 11, weight: .semibold))
                    Text(othersSummary(working.count, idle.count))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.top, 6)
            .help("Sessions qui n'attendent rien de toi")

            if showOthers {
                if !working.isEmpty {
                    subHeader("L'agent travaille", "rien à faire")
                    VStack(spacing: 4) { ForEach(working) { Row(item: $0, store: store) } }
                        .padding(.horizontal, 8)
                }
                if !idle.isEmpty && !store.reviewing {
                    HStack {
                        subHeader("Pas ouvertes depuis 24 h", "")
                        TextAction("Faire le tri", help: "On relance ou c'est clos ?") { store.startReview() }
                            .padding(.trailing, 14)
                    }
                    VStack(spacing: 4) { ForEach(idle.prefix(8)) { Row(item: $0, store: store) } }
                        .padding(.horizontal, 8)
                }
            }
        }
    }

    // MARK: Tri du matin

    @ViewBuilder
    private var review: some View {
        let idle = store.items.filter { $0.statut == .sommeil }
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Text("Tri du matin").font(.system(size: 11, weight: .semibold))
                Text(idle.isEmpty ? "tout est trié" : "on relance ou c'est clos ?")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                Spacer()
                TextAction(idle.isEmpty ? "Fermer" : "Finir plus tard", help: "Quitter le tri") { store.reviewing = false }
            }
            .padding(.horizontal, 14)
            .padding(.top, 8)
            .padding(.bottom, 4)
            VStack(spacing: 4) { ForEach(idle) { Row(item: $0, store: store) } }
                .padding(.horizontal, 8)
        }
        .padding(.bottom, 6)
        .background(Color.primary.opacity(0.035))
    }

    private func othersSummary(_ w: Int, _ i: Int) -> String {
        var parts: [String] = []
        if w > 0 { parts.append("\(w) en travail") }
        if i > 0 { parts.append("\(i) en pause") }
        return parts.joined(separator: " · ")
    }

    private func subHeader(_ title: String, _ hint: String) -> some View {
        HStack(spacing: 6) {
            Text(title).font(.system(size: 11, weight: .semibold))
            Text(hint).font(.system(size: 11)).foregroundStyle(.secondary)
            Spacer()
        }
        .padding(.horizontal, 14)
        .padding(.top, 6)
        .padding(.bottom, 4)
    }

    // MARK: Mes tâches

    private var tasks: some View {
        VStack(alignment: .leading, spacing: 6) {
            Divider().opacity(0.5).padding(.bottom, 4)
            if !store.backlog.isEmpty {
                Text("Mes tâches").font(.system(size: 11, weight: .semibold))
                ForEach(store.backlog, id: \.self) { t in
                    HStack(alignment: .top, spacing: 8) {
                        Button { store.removeBacklog(t) } label: {
                            Image(systemName: "circle").font(.system(size: 13))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        .help("Cocher comme faite")
                        Text(t).font(.system(size: 12)).lineLimit(2)
                    }
                }
            }
            if adding {
                HStack(spacing: 6) {
                    TextField("Ex. relancer le client Dupont", text: $newTask)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12))
                        .focused($fieldFocused)
                        .onSubmit(addTask)
                        .onExitCommand { adding = false; newTask = "" }
                    Button("Ajouter", action: addTask)
                        .controlSize(.small)
                }
                .onAppear { fieldFocused = true }
            } else {
                Button { adding = true } label: {
                    Label("Ajouter une tâche", systemImage: "plus")
                        .font(.system(size: 12))
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.accentColor)
                .help("Note une tâche à faire aujourd'hui")
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 8)
        .padding(.bottom, 8)
    }

    private func addTask() {
        store.addBacklog(newTask)
        newTask = ""
        adding = false
    }
}

// MARK: - Barre réduite

struct StripButton: View {
    @ObservedObject var store: Store
    let action: () -> Void
    @State private var hover = false

    /// Pastille : rouge si bloqué, orange si une réponse attend, gris s'il y a juste à regarder.
    private var badge: (Int, Color, Color)? {
        switch store.mood {
        case .sieste: return nil
        case .aFaire: return (store.count(.relire) + store.backlog.count, Color(white: 0.83), Color(white: 0.17))
        case .attend: return (store.prioriteCount, Mood.attend.color, Color(red: 0.25, green: 0.14, blue: 0.01))
        case .urgent: return (store.prioriteCount, Mood.urgent.color, .white)
        }
    }

    var body: some View {
        Button(action: action) {
            MoodDog(mood: store.mood, scale: 1.25)
                .scaleEffect(hover ? 1.1 : 1)
                .animation(.spring(response: 0.3, dampingFraction: 0.5), value: hover)
                .frame(width: 58, height: 58)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .paperGlass(radius: 17)
        .overlay(alignment: .topTrailing) {
            if let b = badge, b.0 > 0 {
                Text("\(b.0)")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(b.2)
                    .padding(.horizontal, 5)
                    .frame(minWidth: 19, minHeight: 19)
                    .background(Capsule().fill(b.1))
                    .offset(x: 6, y: -6)
            }
        }
        .onHover { hover = $0 }
        .help(store.prioriteCount > 0 ? "\(store.prioriteCount) chose(s) t'attendent : ouvrir Truffe" : "Ouvrir Truffe")
    }
}

// MARK: - Ligne

struct Row: View {
    let item: Item
    @ObservedObject var store: Store
    @State private var hover = false

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                Circle().fill(item.statut.color).frame(width: 8, height: 8)
                Text(item.title)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 4)
                Text(ago(item.since, now: store.now))
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(hover ? Color.primary : Color.secondary.opacity(0.6))
            }

            Text(item.detail)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .padding(.leading, 16)

            actions.padding(.leading, 16)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(background)
        )
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .onTapGesture { openItem(item) }
        .help("Ouvrir la conversation")
    }

    private var background: Color {
        if item.statut == .bloque { return Statut.bloque.color.opacity(hover ? 0.20 : 0.14) }
        return Color.primary.opacity(hover ? 0.07 : 0.0)
    }

    @ViewBuilder
    private var actions: some View {
        HStack(spacing: 6) {
            switch item.statut {
            case .bloque:
                if let until = item.decisionUntil, until > store.now {
                    Button("Autoriser") { store.decide(item, allow: true) }
                        .buttonStyle(.borderedProminent)
                    Button("Refuser") { store.decide(item, allow: false) }
                    Text("encore \(Int(until.timeIntervalSince(store.now))) s")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                } else {
                    Button("Répondre dans Claude") { openItem(item) }
                }
            case .repondre:
                TextAction("Plus tard", help: "Cacher jusqu'à demain matin") { store.snooze(item) }
                TextAction("Plus utile", help: "Retirer, tant que la conversation ne bouge pas") { store.dismiss(item) }
            case .relire:
                TextAction("Vu", help: "Retirer de la liste") { store.dismiss(item) }
            case .sommeil:
                TextAction("On relance", help: "La garder dans « À reprendre », sans l'ouvrir maintenant") { store.markResume(item) }
                TextAction("C'est clos", help: "La retirer, tant que la conversation ne bouge pas") { store.close(item) }
            case .reprendre:
                TextAction("C'est fait", help: "La retirer de « À reprendre »") { store.close(item) }
            case .enCours:
                EmptyView()
            }
        }
        .controlSize(.small)
        .font(.system(size: 11))
    }
}
