import Foundation
import SwiftUI
import AppKit

// MARK: - Chemins

let fm = FileManager.default
let home = fm.homeDirectoryForCurrentUser
let truffeDir = home.appendingPathComponent(".claude/truffe")
let pendingDir = truffeDir.appendingPathComponent("pending")
let decisionsDir = truffeDir.appendingPathComponent("decisions")
let liveDir = home.appendingPathComponent(".claude/sessions")
let ccdDir = home.appendingPathComponent("Library/Application Support/Claude/claude-code-sessions")

func readJSON(_ url: URL) -> [String: Any]? {
    guard let d = try? Data(contentsOf: url) else { return nil }
    return (try? JSONSerialization.jsonObject(with: d)) as? [String: Any]
}

func num(_ v: Any?) -> Double { (v as? NSNumber)?.doubleValue ?? 0 }

func ago(_ d: Date, now: Date = Date()) -> String {
    let s = max(0, Int(now.timeIntervalSince(d)))
    if s < 60 { return "à l'instant" }
    if s < 3600 { return "\(s / 60) min" }
    if s < 86400 { return "\(s / 3600) h" }
    return "\(s / 86400) j"
}

// MARK: - Humeur de Truffe (couleur de la patte)

enum Mood {
    case sieste      // rien à faire
    case aFaire      // des choses à regarder, rien d'urgent
    case attend      // une question attend ta réponse
    case urgent      // un agent est bloqué sur une permission

    var color: Color {
        switch self {
        case .sieste: return Color(red: 0.20, green: 0.78, blue: 0.35)
        case .aFaire: return Color(red: 0.55, green: 0.36, blue: 0.96)
        case .attend: return Color(red: 1.00, green: 0.58, blue: 0.00)
        case .urgent: return Color(red: 1.00, green: 0.23, blue: 0.19)
        }
    }

    var nsColor: NSColor { NSColor(color) }
}

// MARK: - Statuts

enum Statut: Int, CaseIterable, Comparable {
    case bloque, repondre, relire, reprendre, enCours, sommeil
    static func < (a: Statut, b: Statut) -> Bool { a.rawValue < b.rawValue }

    var label: String {
        switch self {
        case .bloque: return "Bloqué"
        case .repondre: return "À toi de répondre"
        case .relire: return "À relire"
        case .reprendre: return "À reprendre"
        case .enCours: return "L'agent travaille"
        case .sommeil: return "Pas ouvertes depuis 24 h"
        }
    }

    var hint: String {
        switch self {
        case .bloque: return "attend ton accord"
        case .repondre: return "question ou plan"
        case .relire: return "terminé, à regarder"
        case .reprendre: return "tu as choisi de relancer"
        case .enCours: return "rien à faire"
        case .sommeil: return "on relance ou c'est clos ?"
        }
    }

    var color: Color {
        switch self {
        case .bloque: return Color(red: 0.89, green: 0.29, blue: 0.29)
        case .repondre: return Color(red: 0.94, green: 0.62, blue: 0.15)
        case .relire: return Color(red: 0.22, green: 0.54, blue: 0.87)
        case .reprendre: return Color(red: 0.55, green: 0.36, blue: 0.96)
        case .enCours: return Color(red: 0.39, green: 0.60, blue: 0.13)
        case .sommeil: return Color.gray
        }
    }

    var prioritaire: Bool { self == .bloque || self == .repondre }
}

struct Item: Identifiable, Equatable {
    let id: String
    let title: String
    let statut: Statut
    let detail: String
    let since: Date
    let cliId: String?
    let decisionUntil: Date?
    let stamp: Double

    var link: URL? {
        id.hasPrefix("local_") ? URL(string: "claude://claude.ai/epitaxy/\(id)") : nil
    }
}

private struct Record {
    let id: String
    let title: String
    let archived: Bool
    let lastActivity: Double
    let lastTurn: Double
    let lastFocused: Double
    let cli: String?
    let ask: String?
    let blocked: Bool
    let scheduled: Bool
    let task: String?
}

// MARK: - Store

final class Store: ObservableObject {
    @Published var items: [Item] = []
    @Published var backlog: [String] = []
    @Published var now = Date()
    @Published var expanded = true
    /// Tri du matin des conversations en pause.
    @Published var reviewing = false
    @Published var lastReviewDay = ""
    var onNewBlocked: (([Item]) -> Void)?
    var onHide: (() -> Void)?
    /// Autorisation envoyée, mais Claude attend encore une confirmation de ta part.
    var onStillWaiting: ((Item) -> Void)?

    private var cache: [String: (Date, Record)] = [:]
    private var known: Set<String> = []
    private var dismissed: [String: Double] = [:]
    private var snoozed: [String: Double] = [:]
    private var resume: [String: Double] = [:]
    private let stateURL = truffeDir.appendingPathComponent("etat.json")

    init() {
        try? fm.createDirectory(at: pendingDir, withIntermediateDirectories: true)
        try? fm.createDirectory(at: decisionsDir, withIntermediateDirectories: true)
        if let s = readJSON(stateURL) {
            backlog = s["backlog"] as? [String] ?? []
            dismissed = s["dismissed"] as? [String: Double] ?? [:]
            snoozed = s["snoozed"] as? [String: Double] ?? [:]
            resume = s["resume"] as? [String: Double] ?? [:]
            lastReviewDay = s["lastReviewDay"] as? String ?? ""
        }
    }

    var prioriteCount: Int { items.filter { $0.statut.prioritaire }.count }

    func count(_ s: Statut) -> Int { items.filter { $0.statut == s }.count }

    var mood: Mood {
        if count(.bloque) > 0 { return .urgent }
        if count(.repondre) > 0 { return .attend }
        if count(.relire) + count(.reprendre) > 0 || !backlog.isEmpty { return .aFaire }
        return .sieste
    }

    // MARK: Actions

    func save() {
        let s: [String: Any] = ["backlog": backlog, "dismissed": dismissed, "snoozed": snoozed, "resume": resume, "lastReviewDay": lastReviewDay]
        if let d = try? JSONSerialization.data(withJSONObject: s, options: .prettyPrinted) {
            try? d.write(to: stateURL)
        }
    }

    func addBacklog(_ t: String) {
        let t = t.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        backlog.append(t)
        save()
    }

    func removeBacklog(_ t: String) {
        backlog.removeAll { $0 == t }
        save()
    }

    static func today() -> String {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; return f.string(from: Date())
    }

    /// Tri du matin : « On relance » la garde en « À reprendre » (sans l'ouvrir).
    func markResume(_ it: Item) {
        resume[it.id] = Date().timeIntervalSince1970
        save(); refresh(); endReviewIfDone()
    }

    /// Tri du matin : « C'est clos » la retire tant que la conversation ne bouge pas.
    func close(_ it: Item) {
        dismissed[it.id] = it.stamp
        resume[it.id] = nil
        save(); refresh(); endReviewIfDone()
    }

    func startReview() {
        lastReviewDay = Store.today()
        save()
        reviewing = true
        expanded = true
    }

    func endReviewIfDone() {
        if reviewing && count(.sommeil) == 0 { reviewing = false }
    }

    /// « Plus tard » : cachée jusqu'à demain 8 h.
    func snooze(_ it: Item) {
        let cal = Calendar.current
        let tomorrow = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: Date()))!
        let at = cal.date(byAdding: .hour, value: 8, to: tomorrow)!
        snoozed[it.id] = at.timeIntervalSince1970
        snoozed = snoozed.filter { $0.value > Date().timeIntervalSince1970 }
        save()
        refresh()
    }

    /// « Plus utile » / « Vu » : cachée tant que la conversation ne bouge pas.
    func dismiss(_ it: Item) {
        dismissed[it.id] = it.stamp
        save()
        refresh()
    }

    func decide(_ it: Item, allow: Bool) {
        guard let cli = it.cliId else { return }
        let sentAt = Date()
        try? (allow ? "allow" : "deny").write(
            to: decisionsDir.appendingPathComponent(cli), atomically: true, encoding: .utf8)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { self.refresh() }
        guard allow else { return }
        // Si l'action n'est toujours pas faite au bout de 6 s, Claude demande sans doute
        // une confirmation supplémentaire (ex. modifier une tâche planifiée).
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) {
            let done = truffeDir.appendingPathComponent("done/\(cli)")
            let m = (try? done.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            if m < sentAt { self.onStillWaiting?(it) }
        }
    }

    // MARK: Lecture

    private func record(_ url: URL) -> Record? {
        let m = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
        if let c = cache[url.path], c.0 == m { return c.1 }
        guard let j = readJSON(url) else { return nil }
        let ab = j["answerBox"] as? [String: Any]
        let r = Record(
            id: j["sessionId"] as? String ?? "",
            title: j["title"] as? String ?? "Session sans titre",
            archived: j["isArchived"] as? Bool ?? false,
            lastActivity: num(j["lastActivityAt"]),
            lastTurn: num(j["lastTurnEdgeAt"]),
            lastFocused: num(j["lastFocusedAt"]),
            cli: j["cliSessionId"] as? String,
            ask: ab?["ask"] as? String,
            blocked: (ab?["blocked"] as? Bool ?? false) || (j["interruptedAwaitingPerson"] as? Bool ?? false),
            scheduled: j["scheduledTaskId"] is String,
            task: j["scheduledTaskId"] as? String)
        cache[url.path] = (m, r)
        return r
    }

    private func describe(_ p: [String: Any]) -> String {
        let input = p["input"] as? [String: Any] ?? [:]
        let tool = input["tool_name"] as? String ?? "Outil"
        let ti = input["tool_input"] as? [String: Any] ?? [:]
        let names: [String: String] = [
            "Bash": "Commande", "Write": "Créer un fichier", "Edit": "Modifier un fichier",
            "WebFetch": "Ouvrir une page", "WebSearch": "Recherche web", "Read": "Lire un fichier",
        ]
        var nice = names[tool] ?? tool
        if tool.hasPrefix("mcp__") {
            nice = tool.split(separator: "_").last.map(String.init) ?? tool
            if tool.contains("claude-in-chrome") { nice = "Chrome · " + nice }
        }
        let keys = ["command", "file_path", "url", "query", "pattern", "description"]
        var what = keys.compactMap { ti[$0] as? String }.first ?? ""
        if what.hasPrefix(home.path) { what = "~" + what.dropFirst(home.path.count) }
        return what.isEmpty ? nice : "\(nice) · \(what)"
    }

    func refresh() {
        now = Date()
        let nowS = now.timeIntervalSince1970
        try? "\(Int(nowS))".write(to: truffeDir.appendingPathComponent("alive"), atomically: true, encoding: .utf8)

        // Processus Claude Code vivants : id de l'app -> (occupé, id CLI)
        var live: [String: (busy: Bool, cli: String)] = [:]
        var liveCli: Set<String> = []
        for u in (try? fm.contentsOfDirectory(at: liveDir, includingPropertiesForKeys: nil)) ?? []
        where u.pathExtension == "json" {
            guard let j = readJSON(u), let pid = (j["pid"] as? NSNumber)?.int32Value, kill(pid, 0) == 0 else { continue }
            let cli = j["sessionId"] as? String ?? ""
            liveCli.insert(cli)
            if let host = j["hostSessionId"] as? String {
                live[host] = (j["status"] as? String == "busy", cli)
            }
        }

        // Demandes de permission captées par le script
        var pending: [String: [String: Any]] = [:]
        for u in (try? fm.contentsOfDirectory(at: pendingDir, includingPropertiesForKeys: nil)) ?? []
        where u.pathExtension == "json" {
            let cli = u.deletingPathExtension().lastPathComponent
            guard let j = readJSON(u) else { continue }
            if !liveCli.contains(cli) && nowS - num(j["ts"]) > 600 {
                try? fm.removeItem(at: u)
                continue
            }
            pending[cli] = j
        }

        // Pour une tâche planifiée, seul le dernier passage compte.
        var latestRun: [String: Double] = [:]
        var records: [Record] = []
        let en = fm.enumerator(at: ccdDir, includingPropertiesForKeys: [.contentModificationDateKey])
        while let u = en?.nextObject() as? URL {
            guard u.lastPathComponent.hasPrefix("local_"), u.pathExtension == "json",
                  let r = record(u), !r.archived, !r.id.isEmpty else { continue }
            records.append(r)
            if let t = r.task { latestRun[t] = max(latestRun[t] ?? 0, r.lastActivity) }
        }

        var out: [Item] = []
        var used: Set<String> = []
        var resumeChanged = false
        let nowMs = nowS * 1000
        let day = 86_400_000.0
        for r in records {
            let lv = live[r.id]
            let clis = [lv?.cli, r.cli].compactMap { $0 }
            let since = Date(timeIntervalSince1970: max(r.lastActivity, r.lastTurn) / 1000)

            if let cli = clis.first(where: { pending[$0] != nil }), let p = pending[cli] {
                used.insert(cli)
                out.append(Item(id: r.id, title: r.title, statut: .bloque, detail: describe(p),
                                since: Date(timeIntervalSince1970: num(p["ts"])), cliId: cli,
                                decisionUntil: Date(timeIntervalSince1970: num(p["waitUntil"])), stamp: r.lastTurn))
                continue
            }

            let busy = lv?.busy == true
            if !busy, r.lastTurn > 0, dismissed[r.id] == r.lastTurn { continue }
            if !busy, (snoozed[r.id] ?? 0) > nowS { continue }

            let age = nowMs - max(r.lastActivity, r.lastTurn)
            let superseded = r.task.map { (latestRun[$0] ?? 0) > r.lastActivity } ?? false
            if superseded && !busy { continue }

            var st: Statut?
            var detail = ""
            if r.blocked && age < 7 * day {
                st = .repondre
                detail = r.ask ?? "Une question t'attend"
            } else if busy {
                st = .enCours
                detail = "L'agent travaille"
            } else if let mark = resume[r.id] {
                if max(r.lastActivity, r.lastFocused) > mark * 1000 + 60_000 {
                    resume[r.id] = nil       // tu l'as rouverte : c'est fait
                    resumeChanged = true
                } else {
                    st = .reprendre
                    detail = "Relancée au tri : ouvre-la quand tu as un moment"
                }
            } else if r.lastTurn > r.lastFocused && age < 2 * day {
                st = .relire
                detail = r.scheduled ? "Tâche planifiée terminée" : "Terminé, pas encore lu"
            } else if !r.scheduled && age > day && age < 7 * day {
                st = .sommeil
                detail = "Sans activité depuis \(ago(since, now: now))"
            }
            if let st {
                out.append(Item(id: r.id, title: r.title, statut: st, detail: detail, since: since,
                                cliId: lv?.cli ?? r.cli, decisionUntil: nil, stamp: r.lastTurn))
            }
        }

        // Demandes venant d'une session hors de l'app (terminal)
        for (cli, p) in pending where !used.contains(cli) {
            let cwd = (p["input"] as? [String: Any])?["cwd"] as? String ?? ""
            out.append(Item(id: cli, title: "Terminal · " + (cwd as NSString).lastPathComponent,
                            statut: .bloque, detail: describe(p),
                            since: Date(timeIntervalSince1970: num(p["ts"])), cliId: cli,
                            decisionUntil: Date(timeIntervalSince1970: num(p["waitUntil"])), stamp: 0))
        }

        if resumeChanged { save() }
        out.sort { $0.statut != $1.statut ? $0.statut < $1.statut : $0.since < $1.since }

        let blocked = out.filter { $0.statut == .bloque }
        let nouveaux = blocked.filter { !known.contains($0.id) }
        known = Set(blocked.map(\.id))
        if !nouveaux.isEmpty { onNewBlocked?(nouveaux) }

        if out != items { items = out }
    }
}
