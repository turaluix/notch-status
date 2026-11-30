import AppKit
import SwiftUI

// MARK: - Look

let wingW: CGFloat = 38 // each side of the closed notch: just room for one 14pt circle
let ringSize: CGFloat = 14 // every dot circle, everywhere
let expandedMinW: CGFloat = 520
let orange = Color(red: 0.85, green: 0.47, blue: 0.34)
let amber = Color(red: 1.0, green: 0.76, blue: 0.24)
let green = Color(red: 0.36, green: 0.86, blue: 0.48)

func color(for state: String) -> Color {
    switch state {
    case "working": return orange
    case "needs": return amber
    case "done": return green
    default: return .gray
    }
}


/// Every state is the same ring of 10 dots on a true circle, animated its own way:
/// working: a bright head with a fading tail chases around it;
/// needs: the whole ring pulses brighter and a little bigger;
/// done: a solid green circle pops in, then a dark check draws on it;
/// idle: a faint ring that slowly breathes; pending (task steps not started): a faint still ring.
struct DotRing: View {
    let kind: String
    var since: Double = 0
    var diameter: CGFloat
    let count = 10

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.05)) { ctx in
            let t = ctx.date.timeIntervalSince1970
            if kind == "done" {
                checkCircle(t - since)
            } else {
                ring(t)
            }
        }
    }

    func ring(_ t: Double) -> some View {
        let dot = diameter * 0.17
        let r = (diameter - dot) / 2
        return ZStack {
            ForEach(0..<count, id: \.self) { i in
                let a = Double(i) / Double(count) * 2 * .pi - .pi / 2
                Circle()
                    .fill(color(for: kind))
                    .opacity(opacity(i, t))
                    .frame(width: dot, height: dot)
                    .offset(x: r * cos(a), y: r * sin(a))
            }
        }
        .frame(width: diameter, height: diameter)
        .scaleEffect(scale(t))
    }

    /// Done: a solid green circle pops in, then a dark check draws itself on it.
    func checkCircle(_ age: Double) -> some View {
        let grow = min(max(age / 0.25, 0), 1)
        return ZStack {
            Circle().fill(green)
            CheckShape()
                .trim(from: 0, to: min(max((age - 0.2) / 0.25, 0), 1))
                .stroke(Color.black, style: StrokeStyle(lineWidth: diameter * 0.13, lineCap: .round, lineJoin: .round))
                .frame(width: diameter * 0.46, height: diameter * 0.34)
                .offset(y: diameter * 0.02)
        }
        .frame(width: diameter, height: diameter)
        .scaleEffect(0.4 + 0.6 * (1 - pow(1 - grow, 3)))
        .opacity(grow > 0 ? 1 : 0)
    }

    func opacity(_ i: Int, _ t: Double) -> Double {
        switch kind {
        case "working":
            let head = Int(t / 0.08) % count
            return [1.0, 0.75, 0.5][safe: (head - i + count) % count] ?? 0.28
        case "needs":
            return 0.45 + 0.55 * pulse(t)
        case "pending":
            return 0.3
        default:
            return 0.3 + 0.2 * (0.5 + 0.5 * sin(t * 1.5))
        }
    }

    func scale(_ t: Double) -> CGFloat { kind == "needs" ? 0.86 + 0.14 * pulse(t) : 1 }
    func pulse(_ t: Double) -> Double { 0.5 + 0.5 * sin(t * 2 * .pi * 1.4) }
}


/// A check mark drawn as one stroke, so it can draw itself in with trim.
struct CheckShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY + r.height * 0.55))
        p.addLine(to: CGPoint(x: r.minX + r.width * 0.38, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        return p
    }
}

extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}


func elapsed(_ secs: Double) -> String {
    let s = max(0, Int(secs))
    if s < 60 { return "\(s)s" }
    if s < 3600 { return "\(s / 60)m \(String(format: "%02d", s % 60))s" }
    return "\(s / 3600)h \(String(format: "%02d", (s % 3600) / 60))m"
}

struct Elapsed: View {
    let s: SessionState
    var body: some View {
        if s.state == "done" {
            Text(elapsed((s.finished ?? s.updated) - s.started)).foregroundColor(.white.opacity(0.4))
        } else {
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                Text(elapsed(ctx.date.timeIntervalSince1970 - s.started)).foregroundColor(.white.opacity(0.55))
            }
        }
    }
}

struct NotchShape: Shape {
    var top: CGFloat
    var bottom: CGFloat
    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(top, bottom) }
        set { top = newValue.first; bottom = newValue.second }
    }
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: r.minX + top, y: r.minY + top), control: CGPoint(x: r.minX + top, y: r.minY))
        p.addLine(to: CGPoint(x: r.minX + top, y: r.maxY - bottom))
        p.addQuadCurve(to: CGPoint(x: r.minX + top + bottom, y: r.maxY), control: CGPoint(x: r.minX + top, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX - top - bottom, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: r.maxX - top, y: r.maxY - bottom), control: CGPoint(x: r.maxX - top, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX - top, y: r.minY + top))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY), control: CGPoint(x: r.maxX - top, y: r.minY))
        p.closeSubpath()
        return p
    }
}

// MARK: - State

final class Store: ObservableObject {
    @Published var sessions: [SessionState] = []
    @Published var expanded = false
    @Published var notchW: CGFloat = 200
    @Published var notchH: CGFloat = 32
    @Published var hasNotch = true
    @Published var mouse: CGPoint? = nil // cursor in the panel's coordinates while open (for row hover)
    @Published var connected = true // whether Claude Code's hooks run our helper (see Connect.swift)
    var seen: [String: Double] = [:]
    var contentSize: CGSize = .zero
    var loaded = false

    /// Claude desktop's own record of each Code session (title, and the local_… id its links take),
    /// keyed by the Claude Code session id the hooks report. Read from Claude's data folder; only changed files are re-read.
    struct DesktopInfo { let local: String; let title: String }
    @Published var desktop: [String: DesktopInfo] = [:]
    private var desktopFiles: [String: (mtime: Date, ids: [String], info: DesktopInfo)] = [:]
    private var desktopScanned = Date.distantPast

    func scanDesktop(force: Bool = false) {
        guard force || Date().timeIntervalSince(desktopScanned) > 10 else { return }
        desktopScanned = Date()
        let base = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Claude/claude-code-sessions")
        let fm = FileManager.default
        var seen = Set<String>()
        for a in (try? fm.contentsOfDirectory(atPath: base.path)) ?? [] {
            let la = base.appendingPathComponent(a)
            for b in (try? fm.contentsOfDirectory(atPath: la.path)) ?? [] {
                let lb = la.appendingPathComponent(b)
                for f in (try? fm.contentsOfDirectory(atPath: lb.path)) ?? [] where f.hasPrefix("local_") && f.hasSuffix(".json") {
                    let path = lb.appendingPathComponent(f).path
                    seen.insert(path)
                    let mtime = (try? fm.attributesOfItem(atPath: path)[.modificationDate] as? Date) ?? .distantPast
                    if desktopFiles[path]?.mtime == mtime { continue }
                    guard let d = try? Data(contentsOf: URL(fileURLWithPath: path)),
                          let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any],
                          let local = o["sessionId"] as? String else { continue }
                    let ids = ["cliSessionId", "lastAssistantCliSessionId"].compactMap { o[$0] as? String }
                    desktopFiles[path] = (mtime, ids, DesktopInfo(local: local, title: o["title"] as? String ?? ""))
                }
            }
        }
        desktopFiles = desktopFiles.filter { seen.contains($0.key) }
        var map: [String: DesktopInfo] = [:]
        for (_, v) in desktopFiles { for id in v.ids { map[id] = v.info } }
        if map.map({ "\($0.key)\($0.value.local)\($0.value.title)" }).sorted() != desktop.map({ "\($0.key)\($0.value.local)\($0.value.title)" }).sorted() {
            desktop = map
        }
    }

    /// The name to show: Claude's own session title when there is one, else the prompt, else the folder.
    func title(_ s: SessionState) -> String {
        if let t = desktop[s.id]?.title, !t.isEmpty { return t }
        return s.prompt.isEmpty ? (s.cwd as NSString).lastPathComponent : s.prompt
    }

    static func rank(_ s: String) -> Int { ["needs": 0, "working": 1, "done": 2][s] ?? 3 }

    /// Working and waiting sessions, plus finished ones you haven't seen yet (hovering marks them seen).
    /// With nothing active, keep just the most recently finished one.
    var visible: [SessionState] {
        var list = sessions.filter { $0.state == "working" || $0.state == "needs" || unseenDone($0) }
        if list.isEmpty, let last = sessions.filter({ $0.state == "done" }).max(by: { ($0.finished ?? 0) < ($1.finished ?? 0) }) {
            list = [last]
        }
        return list.sorted { (Store.rank($0.state), -$0.updated) < (Store.rank($1.state), -$1.updated) }
    }

    func unseenDone(_ s: SessionState) -> Bool {
        s.state == "done" && (seen[s.id] ?? 0) < (s.finished ?? 0)
    }

    /// What the closed notch shows: needs you > working > finished and not looked at yet.
    var primary: SessionState? {
        let v = visible
        return v.first { $0.state == "needs" } ?? v.first { $0.state == "working" } ?? v.first { unseenDone($0) }
    }

    func markSeen() {
        for s in sessions where s.state == "done" { seen[s.id] = s.finished ?? 0 }
        objectWillChange.send()
    }

    func reload() {
        let fm = FileManager.default
        let files = (try? fm.contentsOfDirectory(at: Paths.sessions, includingPropertiesForKeys: nil)) ?? []
        let now = Date().timeIntervalSince1970
        var out: [SessionState] = []
        for f in files where f.pathExtension == "json" {
            guard let d = try? Data(contentsOf: f), var s = try? JSONDecoder().decode(SessionState.self, from: d) else { continue }
            if now - s.updated > 12 * 3600 { try? fm.removeItem(at: f); continue }
            if s.state == "done", let fin = s.finished, now - fin > 45 * 60 { continue }
            if s.state == "working" && (now - s.updated > 30 * 60 || interrupted(s)) { s.state = "idle" }
            out.append(s)
        }
        let unknown = out.contains { $0.app == "com.anthropic.claudefordesktop" && desktop[$0.id] == nil }
        scanDesktop(force: unknown && Date().timeIntervalSince(desktopScanned) > 2)
        if out != sessions {
            // A soft sound when a session starts waiting on you (right-click the notch to turn it off).
            let wasNeeding = Set(sessions.filter { $0.state == "needs" }.map(\.id))
            let nowNeeding = out.filter { $0.state == "needs" && !wasNeeding.contains($0.id) }
            if loaded, !nowNeeding.isEmpty, UserDefaults.standard.object(forKey: "soundOnNeeds") as? Bool ?? true {
                let sound = NSSound(named: "Pop")
                sound?.volume = 0.5
                sound?.play()
            }
            sessions = out
        }
        loaded = true
    }

    /// Esc doesn't fire a Stop hook: look at the transcript's tail for the interrupt marker.
    func interrupted(_ s: SessionState) -> Bool {
        guard let p = s.transcript, let h = FileHandle(forReadingAtPath: p) else { return false }
        defer { try? h.close() }
        let size = (try? h.seekToEnd()) ?? 0
        try? h.seek(toOffset: size > 4000 ? size - 4000 : 0)
        let tail = String(decoding: h.readDataToEndOfFile(), as: UTF8.self)
        guard let last = tail.split(separator: "\n").last(where: { $0.contains("\"type\":\"user\"") || $0.contains("\"type\":\"assistant\"") })
        else { return false }
        return last.contains("[Request interrupted by user")
    }
}

// MARK: - Pieces

/// A filled pie wedge from 12 o'clock, clockwise, for `fraction` of the circle. Animates as it grows.
struct PieWedge: Shape {
    var fraction: Double
    var animatableData: Double {
        get { fraction }
        set { fraction = newValue }
    }
    func path(in r: CGRect) -> Path {
        var p = Path()
        guard fraction > 0 else { return p }
        let c = CGPoint(x: r.midX, y: r.midY)
        p.move(to: c)
        p.addArc(center: c, radius: min(r.width, r.height) / 2, startAngle: .degrees(-90),
                 endAngle: .degrees(-90 + 360 * min(fraction, 1)), clockwise: false)
        p.closeSubpath()
        return p
    }
}

/// A small pie chart of finished steps: the full circle faint, the done share filled.
struct Pie: View {
    let fraction: Double
    let tint: Color
    var diameter: CGFloat = ringSize
    var body: some View {
        ZStack {
            Circle().fill(tint.opacity(0.22))
            PieWedge(fraction: fraction).fill(tint)
            Circle().stroke(tint.opacity(0.9), lineWidth: 1)
        }
        .frame(width: diameter, height: diameter)
        .animation(.spring(response: 0.5, dampingFraction: 0.8), value: fraction)
    }
}

/// The pill a session with steps shows next to what it's doing: a pie of finished steps and "2/5".
struct PiePill: View {
    let tasks: [TaskItem]
    let tint: Color
    var body: some View {
        let done = tasks.filter { $0.status == "completed" }.count
        HStack(spacing: 5) {
            Pie(fraction: progress(tasks), tint: tint, diameter: 12)
            Text("\(done)/\(tasks.count)").font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundColor(.white.opacity(0.85))
        }
        .padding(.leading, 4).padding(.trailing, 8).padding(.vertical, 3)
        .background(Capsule().fill(Color.white.opacity(0.1)))
    }
}

/// Eight rounded rays: the header mark. It turns slowly while anything is working.
struct Starburst: View {
    var size: CGFloat = 14
    var spinning = false
    var body: some View {
        TimelineView(.periodic(from: .now, by: spinning ? 0.05 : 3600)) { ctx in
            Canvas { g, sz in
                let c = CGPoint(x: sz.width / 2, y: sz.height / 2)
                for i in 0..<8 {
                    let a = Double(i) / 8 * 2 * .pi
                    let inner = sz.width * 0.12, outer = sz.width * (i % 2 == 0 ? 0.5 : 0.38)
                    var p = Path()
                    p.move(to: CGPoint(x: c.x + inner * cos(a), y: c.y + inner * sin(a)))
                    p.addLine(to: CGPoint(x: c.x + outer * cos(a), y: c.y + outer * sin(a)))
                    g.stroke(p, with: .color(orange), style: StrokeStyle(lineWidth: sz.width * 0.15, lineCap: .round))
                }
            }
            .frame(width: size, height: size)
            .rotationEffect(.degrees(spinning ? ctx.date.timeIntervalSince1970.truncatingRemainder(dividingBy: 12) * 30 : 0))
        }
    }
}

/// Icons of the apps sessions run in (Claude, Terminal, ...), looked up once per bundle id.
enum AppIcons {
    static var cache: [String: NSImage] = [:]
    static func icon(_ bundle: String?) -> NSImage? {
        guard let b = bundle, ProcessInfo.processInfo.environment["NOTCH_NO_ICONS"] == nil else { return nil }
        if let i = cache[b] { return i }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: b) else { return nil }
        let i = NSWorkspace.shared.icon(forFile: url.path)
        cache[b] = i
        return i
    }
}

func progress(_ tasks: [TaskItem]) -> Double {
    tasks.isEmpty ? 0 : Double(tasks.filter { $0.status == "completed" }.count) / Double(tasks.count)
}

// MARK: - Views

struct NotchView: View {
    @EnvironmentObject var store: Store
    @Namespace private var ns
    @AppStorage("soundOnNeeds") private var sound = true

    var body: some View {
        let p = store.primary
        let active = p != nil
        let width = store.expanded ? max(store.notchW + 2 * wingW, expandedMinW)
                                   : store.notchW + (active ? 2 * wingW : 0)
        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                if store.expanded {
                    ExpandedView(ns: ns).transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
                } else {
                    CollapsedView(primary: p, ns: ns).transition(.opacity)
                }
            }
            .padding(.horizontal, 6)
            .frame(width: width, alignment: .top)
            .frame(minHeight: store.notchH, alignment: .top)
            .background(Glow(expanded: store.expanded))
            .background(GeometryReader { g in
                Color.clear
                    .onAppear { store.contentSize = g.size }
                    .onChange(of: g.size) { _, v in store.contentSize = v }
            })
            .opacity(active || store.expanded ? 1 : 0)
            .contextMenu {
                Toggle("Sound when Claude needs you", isOn: $sound)
                if store.connected {
                    Button("Disconnect from Claude Code") { ClaudeHooks.disconnectShowingErrors(store: store) }
                } else {
                    Button("Connect to Claude Code") { ClaudeHooks.connectShowingErrors(store: store) }
                }
                Divider()
                Button("Quit Notch Status") { NSApp.terminate(nil) }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .coordinateSpace(name: "root")
        .animation(.spring(response: 0.38, dampingFraction: 0.8), value: store.expanded)
        .animation(.spring(response: 0.38, dampingFraction: 0.8), value: p?.state)
    }
}

/// The black notch shape with a soft glow in the state's color: faint orange while working,
/// a slow yellow pulse when Claude needs you, a green flash that fades over 2.5 s when a session finishes.
struct Glow: View {
    @EnvironmentObject var store: Store
    let expanded: Bool

    var body: some View {
        // Only tick while the glow moves (yellow pulse, green flash); otherwise it's drawn once.
        TimelineView(.animation(minimumInterval: 1.0 / 20, paused: !animating(Date().timeIntervalSince1970))) { ctx in
            let (tint, strength) = glow(ctx.date.timeIntervalSince1970)
            NotchShape(top: 6, bottom: expanded ? 20 : 11)
                .fill(Color.black)
                .shadow(color: tint.opacity(strength), radius: 10)
                .shadow(color: tint.opacity(strength * 0.6), radius: 3)
                .shadow(color: .black.opacity(expanded ? 0.45 : 0), radius: 14, y: 6)
        }
    }

    func animating(_ t: Double) -> Bool {
        if store.visible.contains(where: { $0.state == "needs" }) { return true }
        if let f = store.sessions.filter({ $0.state == "done" }).compactMap(\.finished).max() { return t - f < 2.5 }
        return false
    }

    func glow(_ t: Double) -> (Color, Double) {
        let v = store.visible
        if v.contains(where: { $0.state == "needs" }) {
            return (amber, 0.35 + 0.4 * (0.5 + 0.5 * sin(t * 2 * .pi * 0.7)))
        }
        if let f = store.sessions.filter({ $0.state == "done" }).compactMap(\.finished).max(), t - f < 2.5, t >= f {
            return (green, 0.85 * (1 - (t - f) / 2.5))
        }
        if v.contains(where: { $0.state == "working" }) { return (orange, 0.3) }
        return (.clear, 0)
    }
}

struct CollapsedView: View {
    @EnvironmentObject var store: Store
    let primary: SessionState?
    let ns: Namespace.ID

    var body: some View {
        HStack(spacing: 0) {
            Group {
                if let p = primary {
                    DotRing(kind: p.state, since: p.finished ?? 0, diameter: ringSize)
                        .matchedGeometryEffect(id: "ring-\(p.id)", in: ns)
                }
            }
            .frame(width: wingW - 6, alignment: .center)
            Color.clear.frame(width: store.notchW)
            Group {
                if let p = primary { right(p) }
            }
            .font(.system(size: 11, weight: .semibold, design: .monospaced))
            .frame(width: wingW - 6, alignment: .center)
        }
        .frame(height: store.notchH)
    }

    /// Right side: a pie of finished steps when the session has steps, otherwise a short elapsed time (12s, 3m, 1h).
    @ViewBuilder func right(_ p: SessionState) -> some View {
        if p.state == "working" && !p.tasks.isEmpty {
            Pie(fraction: progress(p.tasks), tint: orange)
        } else if p.state == "done" {
            Text(shortElapsed((p.finished ?? p.updated) - p.started)).foregroundColor(green)
        } else {
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                Text(shortElapsed(ctx.date.timeIntervalSince1970 - p.started))
                    .foregroundColor(p.state == "needs" ? amber : .white.opacity(0.7))
            }
        }
    }
}

func shortElapsed(_ secs: Double) -> String {
    let s = max(0, Int(secs))
    return s < 60 ? "\(s)s" : s < 3600 ? "\(s / 60)m" : "\(s / 3600)h"
}

struct ExpandedView: View {
    @EnvironmentObject var store: Store
    let ns: Namespace.ID

    var body: some View {
        let v = Array(store.visible.prefix(4))
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Starburst(spinning: v.contains { $0.state == "working" })
                Spacer()
                Text(summary(v)).font(.system(size: 11, design: .monospaced)).foregroundColor(.white.opacity(0.5))
            }
            .padding(.horizontal, 12)
            .frame(height: store.notchH)

            if !store.connected {
                HStack(spacing: 10) {
                    DotRing(kind: "idle", diameter: ringSize)
                    Text("Not connected to Claude Code").font(.system(size: 12)).foregroundColor(.white.opacity(0.6))
                    Spacer()
                    Button { ClaudeHooks.connectShowingErrors(store: store) } label: {
                        Text("Connect").font(.system(size: 12, weight: .semibold)).foregroundColor(.black)
                            .padding(.horizontal, 14).padding(.vertical, 5)
                            .background(Capsule().fill(orange)).contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 12).padding(.vertical, 10)
            } else if v.isEmpty {
                HStack(spacing: 8) {
                    DotRing(kind: "idle", diameter: ringSize)
                    Text("No Claude sessions running").font(.system(size: 12)).foregroundColor(.white.opacity(0.5))
                }
                .padding(.horizontal, 12).padding(.vertical, 10)
            }
            ForEach(Array(v.enumerated()), id: \.element.id) { i, s in
                VStack(spacing: 0) {
                    if i > 0 {
                        Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)
                            .padding(.horizontal, 12)
                    }
                    SessionRow(s: s, ns: ns)
                }
                .transition(.asymmetric(insertion: .opacity.combined(with: .move(edge: .top)), removal: .opacity))
            }
        }
        .padding(.horizontal, 2)
        .padding(.bottom, 8)
        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: v.map(\.id))
    }

    func summary(_ v: [SessionState]) -> String {
        let n = v.filter { $0.state == "needs" }.count
        let w = v.filter { $0.state == "working" }.count
        let d = v.filter { $0.state == "done" }.count
        var parts: [String] = []
        if n > 0 { parts.append("\(n) waiting") }
        if w > 0 { parts.append("\(w) working") }
        if d > 0 { parts.append("\(d) done") }
        return parts.joined(separator: " · ")
    }
}

/// One session, laid out like a tiny chat: a small header (name, app, time), your prompt as a bubble on the
/// right, and Claude's side on the left: what it's doing now, its steps in a light card, then its reply or question.
struct SessionRow: View {
    @EnvironmentObject var store: Store
    let s: SessionState
    let ns: Namespace.ID

    /// Claude's own title for the session, or its folder's name.
    var header: String {
        if let t = store.desktop[s.id]?.title, !t.isEmpty { return t }
        return (s.cwd as NSString).lastPathComponent
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Header
            HStack(spacing: 6) {
                Text(header).font(.system(size: 11, weight: .semibold)).foregroundColor(.white.opacity(0.45)).lineLimit(1)
                Spacer(minLength: 6)
                if let icon = AppIcons.icon(s.app) {
                    Image(nsImage: icon).resizable().interpolation(.high).frame(width: 13, height: 13).opacity(0.85)
                }
                Elapsed(s: s).font(.system(size: 10.5, design: .monospaced))
            }

            // You
            if !s.prompt.isEmpty {
                HStack {
                    Spacer(minLength: 60)
                    CappedScroll(maxHeight: 140) {
                        Text(s.prompt)
                            .font(.system(size: 12.5)).foregroundColor(.white.opacity(0.92))
                            .textSelection(.enabled)
                    }
                        .padding(.horizontal, 11).padding(.vertical, 7)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.11)))
                }
            }

            // Claude: what it's doing now
            if s.state == "working" {
                HStack(alignment: .center, spacing: 8) {
                    if s.tasks.count > 1 {
                        PiePill(tasks: s.tasks, tint: orange).matchedGeometryEffect(id: "ring-\(s.id)", in: ns)
                    } else {
                        DotRing(kind: "working", diameter: ringSize).matchedGeometryEffect(id: "ring-\(s.id)", in: ns)
                    }
                    ActivityText(text: s.activity.isEmpty ? "Working" : s.activity)
                        .font(.system(size: 12.5))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            // Claude: steps
            if !s.tasks.isEmpty {
                TaskList(tasks: s.tasks)
                    .padding(.horizontal, 11).padding(.vertical, 9)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.white.opacity(0.1), lineWidth: 1))
            }

            // Claude: question, or the reply it ended on
            if s.state == "needs" {
                HStack(alignment: .top, spacing: 8) {
                    DotRing(kind: "needs", diameter: ringSize).matchedGeometryEffect(id: "ring-\(s.id)", in: ns)
                    Text(s.message.isEmpty ? "Waiting for you" : s.message)
                        .font(.system(size: 12.5, weight: .medium)).foregroundColor(amber)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let id = s.pending, let until = s.pendingUntil {
                    PermissionButtons(id: id, until: until).padding(.leading, ringSize + 8)
                }
            } else if s.state == "done" {
                // Claude's reply, as plain chat text.
                CappedScroll(maxHeight: 300) {
                    Text(s.reply?.isEmpty == false ? s.reply! : "Done")
                        .font(.system(size: 12.5)).foregroundColor(.white.opacity(0.85))
                        .lineSpacing(2)
                        .textSelection(.enabled)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 11)
        .background(GeometryReader { g in
            let hovered = store.mouse.map { g.frame(in: .named("root")).contains($0) } ?? false
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.white.opacity(hovered ? 0.05 : 0))
                .animation(.easeOut(duration: 0.15), value: hovered)
        })
        .contentShape(Rectangle())
        .onTapGesture { openSession(s, local: store.desktop[s.id]?.local) }
    }
}

/// Shows its content in full, at its natural size; only once it is taller than maxHeight does it
/// become a scroll area of that height.
struct CappedScroll<Content: View>: View {
    let maxHeight: CGFloat
    @ViewBuilder let content: () -> Content
    @State private var tall = false

    var body: some View {
        if tall {
            ScrollView(.vertical, showsIndicators: true) {
                measured.frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: maxHeight)
        } else {
            measured
        }
    }

    var measured: some View {
        content()
            .fixedSize(horizontal: false, vertical: true)
            .background(GeometryReader { g in
                Color.clear
                    .onAppear { tall = g.size.height > maxHeight }
                    .onChange(of: g.size.height) { _, h in tall = h > maxHeight }
            })
    }
}

/// Clicking a session opens it: a Claude desktop session through Claude's own link
/// (claude://code/continue?session=local_…, the one its Dock menu uses, which takes the desktop's own id);
/// anything else (Terminal, an editor) just comes to the front.
func openSession(_ s: SessionState, local: String?) {
    if s.app == "com.anthropic.claudefordesktop", let local,
       let url = URL(string: "claude://code/continue?session=\(local)") {
        NSWorkspace.shared.open(url)
    } else if let id = s.app {
        NSRunningApplication.runningApplications(withBundleIdentifier: id).first?.activate()
    }
}

/// Allow / Deny for a permission prompt. The click is written to responses/<id>, where the waiting hook
/// What a working session is doing, followed by three dots that light up one after another.
/// All three are always drawn (unlit ones dimmed), so the text never shifts as they animate.
struct ActivityText: View {
    let text: String

    var body: some View {
        let base = text.trimmingCharacters(in: .whitespaces)
            .trimmingCharacters(in: CharacterSet(charactersIn: ".…"))
        TimelineView(.periodic(from: .now, by: 0.35)) { ctx in
            let lit = Int(ctx.date.timeIntervalSince1970 / 0.35) % 4 // 0, 1, 2, 3 dots lit
            Text(base).foregroundColor(.white.opacity(0.6))
                + dot(0, lit) + dot(1, lit) + dot(2, lit)
        }
    }

    func dot(_ i: Int, _ lit: Int) -> Text {
        Text(".").foregroundColor(.white.opacity(i < lit ? 0.6 : 0.15))
    }
}

/// picks it up and hands it to Claude as the answer. A countdown shows when Claude's own dialog takes over.
struct PermissionButtons: View {
    let id: String
    let until: Double
    @State private var sent: String? = nil

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            let left = Int(ceil(until - ctx.date.timeIntervalSince1970))
            if let sent {
                Text(sent == "allow" ? "Allowed" : "Denied").font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.white.opacity(0.6))
            } else if left > 0 {
                HStack(spacing: 8) {
                    button("Allow", fill: amber, text: .black) { answer("allow") }
                    button("Deny", fill: Color.white.opacity(0.14), text: .white) { answer("deny") }
                    Text("\(left)s").font(.system(size: 11, design: .monospaced)).foregroundColor(.white.opacity(0.4))
                }
            }
        }
    }

    func button(_ title: String, fill: Color, text: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: 12, weight: .semibold)).foregroundColor(text)
                .padding(.horizontal, 14).padding(.vertical, 5)
                .background(Capsule().fill(fill))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    func answer(_ a: String) {
        try? FileManager.default.createDirectory(at: Paths.responses, withIntermediateDirectories: true)
        try? Data(a.utf8).write(to: Paths.responses.appendingPathComponent(id), options: .atomic)
        sent = a
    }
}

struct TaskList: View {
    let tasks: [TaskItem]

    var body: some View {
        // With more than 4 steps, finished ones fold into one "3 of 5 done" line.
        let done = tasks.filter { $0.status == "completed" }
        let fold = tasks.count > 4 && done.count >= 2
        let shown = fold ? tasks.filter { $0.status != "completed" } : tasks
        VStack(alignment: .leading, spacing: 5) {
            if fold {
                row(icon: DotRing(kind: "done", since: done.compactMap(\.doneAt).max() ?? 0, diameter: ringSize),
                    text: Text("\(done.count) of \(tasks.count) done").foregroundColor(.white.opacity(0.45)))
                    .id("folded")
            }
            ForEach(shown, id: \.content) { t in
                Group {
                    switch t.status {
                    case "completed":
                        row(icon: DotRing(kind: "done", since: t.doneAt ?? 0, diameter: ringSize),
                            text: Text(t.content).foregroundColor(.white.opacity(0.45)))
                    case "in_progress":
                        row(icon: DotRing(kind: "working", diameter: ringSize),
                            text: Text(t.content).fontWeight(.medium).foregroundColor(.white))
                    default:
                        row(icon: DotRing(kind: "pending", diameter: ringSize),
                            text: Text(t.content).foregroundColor(.white.opacity(0.55)))
                    }
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: tasks)
    }

    func row(icon: some View, text: Text) -> some View {
        HStack(alignment: .top, spacing: 10) {
            icon.frame(width: ringSize).padding(.top, 1)
            text.font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - Window

final class Panel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

final class HostView<V: View>: NSHostingView<V> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    let store = Store()
    var panel: Panel!
    var screen: NSScreen?
    var hoverSince: Date?
    var leaveSince: Date?
    let W: CGFloat = 640
    var H: CGFloat = 640

    func applicationDidFinishLaunching(_ n: Notification) {
        panel = Panel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.ignoresMouseEvents = true
        panel.isMovable = false
        panel.contentView = HostView(rootView: NotchView().environmentObject(store))
        layout()
        panel.orderFrontRegardless()

        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in self?.layout() }
        store.reload()
        if CommandLine.arguments.contains("--debug-expand") {
            store.expanded = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                print("notch", self.store.notchW, self.store.notchH, "contentSize", self.store.contentSize, "panel", self.panel.frame)
                exit(0)
            }
            return
        }
        // Record our pid so the hook knows we're running (it launches us when we're not).
        try? FileManager.default.createDirectory(at: Paths.base, withIntermediateDirectories: true)
        try? "\(ProcessInfo.processInfo.processIdentifier)".write(to: Paths.appPid, atomically: true, encoding: .utf8)
        // Keep the helper the hooks run up to date, and ask to connect if we aren't. Claude Code can only start
        // us once connected, so any launch while disconnected was you opening the app: ask every time.
        ClaudeHooks.installHelper()
        store.connected = ClaudeHooks.isConnected()
        if !store.connected {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                guard let self else { return }
                ClaudeHooks.askToConnect(store: self.store)
            }
        }
        Timer.scheduledTimer(withTimeInterval: 0.4, repeats: true) { [weak self] _ in self?.store.reload() }
        Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in self?.quitIfIdle() }
        Timer.scheduledTimer(withTimeInterval: 1.0 / 30, repeats: true) { [weak self] _ in self?.track() }
    }

    /// Quit once nothing has needed the notch for 5 minutes: no session working or waiting on you, and no
    /// finished session you haven't seen in the last 30 minutes. The hook starts us again on the next event.
    var idleSince: Date?
    func quitIfIdle() {
        let now = Date().timeIntervalSince1970
        let busy = store.sessions.contains { s in
            s.state == "working" || s.state == "needs"
                || (store.unseenDone(s) && now - (s.finished ?? 0) < 30 * 60)
        }
        if busy || store.expanded { idleSince = nil; return }
        if idleSince == nil { idleSince = Date() }
        if Date().timeIntervalSince(idleSince!) >= 5 * 60 { NSApp.terminate(nil) }
    }

    func applicationWillTerminate(_ n: Notification) {
        // Only clear the pid file if it's still ours.
        if let t = try? String(contentsOf: Paths.appPid, encoding: .utf8),
           t.trimmingCharacters(in: .whitespacesAndNewlines) == "\(ProcessInfo.processInfo.processIdentifier)" {
            try? FileManager.default.removeItem(at: Paths.appPid)
        }
    }

    func layout() {
        let scr = NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main ?? NSScreen.screens[0]
        screen = scr
        let f = scr.frame
        var cx = f.midX
        if scr.safeAreaInsets.top > 0, let l = scr.auxiliaryTopLeftArea, let r = scr.auxiliaryTopRightArea {
            store.notchW = f.width - l.width - r.width
            store.notchH = scr.safeAreaInsets.top
            store.hasNotch = true
            cx = f.minX + l.width + store.notchW / 2
        } else {
            store.notchW = 180
            store.notchH = max(f.maxY - scr.visibleFrame.maxY, 26)
            store.hasNotch = false
        }
        H = min(f.height - 40, 900) // room for long replies; the panel never covers the whole screen
        panel.setFrame(NSRect(x: cx - W / 2, y: f.maxY - H, width: W, height: H), display: true)
    }

    /// Hover by polling the cursor: the panel ignores clicks while closed, so it never blocks the menu bar.
    func track() {
        guard let scr = screen else { return }
        let m = NSEvent.mouseLocation
        // Fallback if the open panel hasn't reported its size yet: treat its full width and 160pt as inside.
        let open = store.contentSize.height > store.notchH ? store.contentSize
            : CGSize(width: max(store.notchW + 2 * wingW, expandedMinW), height: 160)
        let size: CGSize = store.expanded
            ? open
            : CGSize(width: store.notchW + (store.primary != nil ? 2 * wingW : 0), height: store.notchH)
        let rect = NSRect(x: panel.frame.midX - size.width / 2, y: scr.frame.maxY - size.height,
                          width: size.width, height: size.height + 2).insetBy(dx: -2, dy: -2)
        let now = Date()
        let local: CGPoint? = store.expanded ? CGPoint(x: m.x - panel.frame.minX, y: panel.frame.maxY - m.y) : nil
        if local != store.mouse { store.mouse = local }
        if rect.contains(m) {
            leaveSince = nil
            if !store.expanded {
                if hoverSince == nil { hoverSince = now }
                if now.timeIntervalSince(hoverSince!) > 0.08 {
                    store.expanded = true
                    panel.ignoresMouseEvents = false
                    hoverSince = nil
                }
            }
        } else {
            hoverSince = nil
            if store.expanded {
                if leaveSince == nil { leaveSince = now }
                if now.timeIntervalSince(leaveSince!) > 0.3 {
                    store.expanded = false
                    store.markSeen()
                    panel.ignoresMouseEvents = true
                    leaveSince = nil
                }
            }
        }
    }
}

// MARK: - Snapshot (for testing without hovering): NotchStatus --snapshot out.png [--expanded]

@MainActor func snapshot(to path: String, expanded: Bool) {
    let store = Store()
    store.reload()
    if CommandLine.arguments.contains("--seen") { store.markSeen() }
    store.expanded = expanded
    store.notchW = 185
    store.notchH = 32
    let view = ZStack(alignment: .top) {
        Color(white: 0.16)
        NotchView().environmentObject(store)
    }
    .frame(width: 640, height: expanded ? 760 : 60)
    let r = ImageRenderer(content: view)
    r.scale = 2
    r.colorMode = .nonLinear // plain 8-bit sRGB, so previews don't come out washed out
    if let cg = r.cgImage, let png = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]) {
        try? png.write(to: URL(fileURLWithPath: path))
    }
}

let args = CommandLine.arguments
// Scriptable connect / disconnect (the app also offers both in its UI): NotchStatus --connect | --disconnect
if args.contains("--connect") || args.contains("--disconnect") {
    do {
        if args.contains("--connect") { try ClaudeHooks.connect() } else { try ClaudeHooks.disconnect() }
        print(ClaudeHooks.isConnected() ? "connected to Claude Code" : "not connected to Claude Code")
        exit(0)
    } catch {
        print(error.localizedDescription)
        exit(1)
    }
}
if let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count {
    MainActor.assumeIsolated { snapshot(to: args[i + 1], expanded: args.contains("--expanded")) }
    exit(0)
}

if !args.contains("--debug-expand"), let id = Bundle.main.bundleIdentifier,
   NSRunningApplication.runningApplications(withBundleIdentifier: id).count > 1 {
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
