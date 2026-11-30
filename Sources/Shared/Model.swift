import Foundation

/// Where hook events are turned into one small JSON file per Claude Code session.
enum Paths {
    static let base = ProcessInfo.processInfo.environment["NOTCH_STATUS_DIR"].map { URL(fileURLWithPath: $0) }
        ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".notch-status")
    static let sessions = base.appendingPathComponent("sessions")
    /// The notch writes "allow" or "deny" to responses/<pending id>; the waiting hook picks it up.
    static let responses = base.appendingPathComponent("responses")
    /// The running notch app writes its process id here, so the hook can tell whether it needs launching.
    static let appPid = base.appendingPathComponent("app.pid")
    /// The app copies its hook helper here; Claude Code's hooks point at this copy, so moving the app doesn't break them.
    static let hook = base.appendingPathComponent("bin/notch-hook")
}

/// The app's bundle identifier: the hook uses it to start the app wherever it's installed.
let appBundleID = "io.github.notchstatus"

struct TaskItem: Codable, Equatable, Hashable {
    var content: String
    var status: String // pending | in_progress | completed
    var doneAt: Double? = nil // when it was checked off, so the notch can pop its check in at that moment
}

struct SessionState: Codable, Equatable, Identifiable {
    var id: String
    var state: String = "idle" // idle | working | needs | done
    var prompt: String = ""
    var cwd: String = ""
    var activity: String = ""
    var message: String = ""
    var tasks: [TaskItem] = []
    var started: Double = 0
    var updated: Double = 0
    var finished: Double? = nil
    var app: String? = nil
    var transcript: String? = nil
    var pending: String? = nil      // id of a permission prompt the notch can answer
    var pendingUntil: Double? = nil // when the hook stops waiting and hands back to Claude's own dialog
    var reply: String? = nil // the start of Claude's last message, shown chat-style once a turn ends
    var ask: String? = nil // a question Claude queued for the end of its turn (wrap_up)
}
