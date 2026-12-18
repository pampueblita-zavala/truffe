import SwiftUI

// Truffe, petit chien en pixels. Grille 28 x 22.
struct PixelDog: View {
    var frame: Int = 0           // 0 / 1 : pattes qui alternent (course)
    var scale: CGFloat = 2.5
    var lying = false            // couché (sieste)
    var eyesClosed = false
    var tailUp = false
    var collar = Color(red: 0.89, green: 0.29, blue: 0.29)

    private let fur = Color(red: 0.73, green: 0.46, blue: 0.09)
    private let dark = Color(red: 0.39, green: 0.22, blue: 0.02)

    var body: some View {
        Canvas { ctx, _ in
            func px(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ c: Color) {
                ctx.fill(Path(CGRect(x: x * scale, y: y * scale, width: w * scale, height: h * scale)), with: .color(c))
            }
            if lying {
                // couché, tête posée sur les pattes avant
                px(5, 14, 15, 6, fur)
                px(18, 11, 7, 6, fur)
                px(2, 17, 4, 2, fur)
                px(19, 9, 3, 4, dark)
                px(25, 14, 2, 2, dark)
                px(21, 13, 2, 1, eyesClosed ? dark : .black)
                px(8, 14, 2, 6, collar)
                px(19, 18, 8, 2, fur)
                return
            }
            let up: CGFloat = frame == 1 ? -1 : 0
            px(6, 8 + up, 14, 7, fur)
            px(18, 4 + up, 7, 7, fur)
            px(2, (frame == 1 || tailUp) ? 3 : 6, 4, 2, fur)
            if tailUp { px(4, 5, 2, 3, fur) }
            px(19, 2 + up, 3, 4, dark)
            px(25, 7 + up, 2, 2, dark)
            if eyesClosed { px(21, 6 + up, 2, 1, dark) } else { px(22, 6 + up, 1, 1, .black) }
            px(9, 8 + up, 7, 2, collar)
            let legs: [CGFloat] = frame == 1 ? [6, 12, 14, 19] : [8, 10, 16, 18]
            for x in legs { px(x, 15 + up, 2, 5 - up, fur) }
        }
        .frame(width: 28 * scale, height: 22 * scale)
    }
}

/// Truffe qui vit sur le panneau : son attitude suit l'humeur.
struct MoodDog: View {
    let mood: Mood
    var scale: CGFloat = 1.3

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.15)) { t in
            let tick = Int(t.date.timeIntervalSinceReferenceDate / 0.15)
            // Le chien seul fixe la taille : il reste centré là où on le pose.
            dog(tick)
                .frame(width: 28 * scale, height: 22 * scale)
                .overlay(alignment: .topTrailing) {
                    bubbleText(tick).fixedSize().offset(x: 6, y: -8)
                }
        }
        .help(helpText)
    }

    @ViewBuilder
    private func dog(_ tick: Int) -> some View {
        switch mood {
        case .sieste:
            PixelDog(scale: scale, lying: true, eyesClosed: true, collar: Color(red: 0.27, green: 0.27, blue: 0.25))
        case .aFaire:
            PixelDog(scale: scale, tailUp: tick % 4 < 2, collar: Color(red: 0.27, green: 0.27, blue: 0.25))
        case .attend:
            PixelDog(scale: scale, tailUp: tick % 2 == 0, collar: Color(red: 0.27, green: 0.27, blue: 0.25))
                .offset(y: tick % 6 == 0 ? -1 : 0)
        case .urgent:
            let hop = [0.0, -3, -5, -3, 0, 0][tick % 6]
            PixelDog(frame: tick % 2, scale: scale, tailUp: true, collar: Color(red: 0.27, green: 0.27, blue: 0.25))
                .offset(y: hop * scale / 1.3)
        }
    }

    @ViewBuilder
    private func bubbleText(_ tick: Int) -> some View {
        switch mood {
        case .sieste:
            let z = ["z", "zZ", "zZz", ""][(tick / 4) % 4]
            Text(z).font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary)
        case .urgent:
            if tick % 6 < 4 {
                Text("!").font(.system(size: 12, weight: .heavy)).foregroundStyle(Mood.urgent.color)
            }
        default:
            EmptyView()
        }
    }

    private var helpText: String {
        switch mood {
        case .sieste: return "Truffe dort : rien ne t'attend"
        case .aFaire: return "Truffe remue la queue : des choses à regarder"
        case .attend: return "Truffe guette : une réponse t'attend"
        case .urgent: return "Truffe aboie : un agent est bloqué"
        }
    }
}

struct DogScene: View {
    let message: String
    let item: Item?
    @ObservedObject var store: Store
    let onOpen: () -> Void
    let onDone: () -> Void
    var onSnooze: (() -> Void)? = nil
    /// Bouton principal quand la bulle ne concerne pas une session (ex. « Trier »).
    var primary: (String, () -> Void)? = nil

    @State private var x: CGFloat = -80
    @State private var running = true
    @State private var showBubble = false
    @State private var sent = false

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Color.clear
            HStack(alignment: .bottom, spacing: 4) {
                TimelineView(.periodic(from: .now, by: 0.12)) { t in
                    let f = running ? Int(t.date.timeIntervalSinceReferenceDate / 0.12) % 2 : 0
                    PixelDog(frame: f)
                }
                .onTapGesture(perform: onOpen)
                if showBubble { bubble }
            }
            .offset(x: x)
        }
        .onAppear {
            withAnimation(.easeOut(duration: 2.4)) { x = 40 }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.4) {
                running = false
                withAnimation(.spring(response: 0.35, dampingFraction: 0.6)) { showBubble = true }
            }
        }
    }

    private func send(_ item: Item, allow: Bool) {
        store.decide(item, allow: allow)
        withAnimation { sent = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: onDone)
    }

    // Fenêtre de décision encore ouverte pour cette demande ?
    private var canDecide: Bool {
        guard let item, let until = item.decisionUntil else { return false }
        return until > store.now && store.items.contains { $0.id == item.id && $0.statut == .bloque }
    }

    private var bubble: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(message)
                .font(.system(size: 12, weight: .medium))
                .lineLimit(2)
            if let item {
                Text(item.detail)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    if sent {
                        Label("Envoyé à Claude", systemImage: "checkmark.circle.fill")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Statut.enCours.color)
                    } else if canDecide {
                        Button("Autoriser") { send(item, allow: true) }
                            .buttonStyle(.borderedProminent)
                        Button("Refuser") { send(item, allow: false) }
                        Text("\(Int(item.decisionUntil!.timeIntervalSince(store.now)))s")
                            .font(.system(size: 10))
                            .foregroundStyle(.tertiary)
                    } else {
                        Button("Ouvrir dans Claude", action: onOpen)
                    }
                    if let onSnooze, !sent {
                        Button("Plus tard", action: onSnooze)
                    }
                    Button { onDone() } label: { Image(systemName: "xmark") }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        .help("Fermer")
                }
                .controlSize(.small)
            } else if let primary {
                HStack(spacing: 6) {
                    Button(primary.0) { primary.1(); onDone() }
                        .buttonStyle(.borderedProminent)
                    if let onSnooze { Button("Plus tard", action: onSnooze) }
                }
                .controlSize(.small)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: 380, alignment: .leading)
        .paperGlass(radius: 14)
        .padding(.bottom, 30)
        .transition(.scale(scale: 0.6, anchor: .bottomLeading).combined(with: .opacity))
    }
}
