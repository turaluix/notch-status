import Foundation

// notch-hook: Claude Code runs this for each hook event, with the event JSON on stdin.
// It updates ~/.notch-status/sessions/<session_id>.json. It prints nothing, except for a
// permission prompt you answered with Allow or Deny in the notch: then it prints that decision.

let now = Date().timeIntervalSince1970
let input = FileHandle.standardInput.readDataToEndOfFile()
guard let obj = (try? JSONSerialization.jsonObject(with: input)) as? [String: Any] else { exit(0) }

let event = obj["hook_event_name"] as? String ?? ""
let sid = String((obj["session_id"] as? String ?? "unknown").filter { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" })
let fm = FileManager.default
try? fm.createDirectory(at: Paths.sessions, withIntermediateDirectories: true)
let file = Paths.sessions.appendingPathComponent("\(sid).json")

// Parallel tool calls fire hooks in parallel: serialize read-modify-write.
let lockFd = open(Paths.base.appendingPathComponent(".lock").path, O_CREAT | O_RDWR, 0o644)
if lockFd >= 0 { flock(lockFd, LOCK_EX) }

// A short event log for debugging (~/.notch-status/events.log, trimmed to the last ~100 KB).
let logURL = Paths.base.appendingPathComponent("events.log")
if let h = FileHandle(forWritingAtPath: logURL.path) ?? { fm.createFile(atPath: logURL.path, contents: nil); return FileHandle(forWritingAtPath: logURL.path) }() {
    let line = "\(Date()) \(sid.prefix(8)) \(event) \(obj["tool_name"] as? String ?? "")\n"
    h.seekToEndOfFile(); h.write(Data(line.utf8))
    if h.offsetInFile > 100_000, let all = try? Data(contentsOf: logURL) { try? all.suffix(50_000).write(to: logURL) }
    try? h.close()
}

// Start the notch app if it isn't running: it runs only while Claude Code is in use, and quits itself when idle.
// The app records its pid; kill(pid, 0) is a cheap "is it alive" check, so most events spawn nothing.
func appRunning() -> Bool {
    guard let t = try? String(contentsOf: Paths.appPid, encoding: .utf8),
          let pid = pid_t(t.trimmingCharacters(in: .whitespacesAndNewlines)) else { return false }
    return kill(pid, 0) == 0
}
if event != "SessionEnd" && !appRunning() {
    // Start it by bundle id, so it works wherever the app is installed. -g keeps it in the background.
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/open")
    p.arguments = ["-g", "-b", appBundleID]
    p.standardOutput = FileHandle.nullDevice
    p.standardError = FileHandle.nullDevice
    try? p.run()
}

if event == "SessionEnd" {
    try? fm.removeItem(at: file)
    exit(0)
}

var s: SessionState
if let d = try? Data(contentsOf: file), let old = try? JSONDecoder().decode(SessionState.self, from: d) {
    s = old
} else {
    s = SessionState(id: sid)
    s.started = now
}
if let c = obj["cwd"] as? String { s.cwd = c }
if let t = obj["transcript_path"] as? String { s.transcript = t }
if let b = ProcessInfo.processInfo.environment["__CFBundleIdentifier"], !b.isEmpty { s.app = b }
s.updated = now

/// One line of text, with a generous safety cap (the notch shows text in full; this only bounds the state file).
func short(_ str: String, _ n: Int = 2000) -> String {
    let one = str.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
    return one.count > n ? String(one.prefix(n - 1)) + "…" : one
}

func cleanPrompt(_ p: String) -> String {
    var t = p
    if let re = try? NSRegularExpression(pattern: "<([a-zA-Z_-]+)[^>]*>[\\s\\S]*?</\\1>") {
        t = re.stringByReplacingMatches(in: t, range: NSRange(t.startIndex..., in: t), withTemplate: "")
    }
    // Your whole prompt, line breaks kept; only images and leftover tags are dropped.
    let lines = t.split(separator: "\n", omittingEmptySubsequences: false)
        .map { $0.trimmingCharacters(in: .whitespaces) }
        .filter { !$0.hasPrefix("[Image") && !$0.hasPrefix("<") }
    let text = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    return text.count > 4000 ? String(text.prefix(3999)) + "…" : text
}

/// Claude's last message as plain text for the notch: markdown marks dropped, line breaks kept, bullets as "•".
func plainReply(_ text: String) -> String {
    var t = text
    for mark in ["**", "`", "### ", "## ", "# "] { t = t.replacingOccurrences(of: mark, with: "") }
    if let re = try? NSRegularExpression(pattern: "\\[([^\\]]+)\\]\\([^)]*\\)") { // [text](link) -> text
        t = re.stringByReplacingMatches(in: t, range: NSRange(t.startIndex..., in: t), withTemplate: "$1")
    }
    var out: [String] = []
    for raw in t.split(separator: "\n", omittingEmptySubsequences: false) {
        var line = raw.trimmingCharacters(in: .whitespaces)
        if line.hasPrefix("- ") || line.hasPrefix("* ") { line = "• " + line.dropFirst(2) }
        if line.isEmpty && (out.last?.isEmpty ?? true) { continue } // at most one blank line in a row
        out.append(line)
    }
    let text = out.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    return text.count > 8000 ? String(text.prefix(7999)) + "…" : text
}

/// The question a finished turn ends on, if its last line asks one.
func trailingQuestion(_ text: String) -> String? {
    let clean = text.replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "`", with: "")
    guard let last = clean.split(separator: "\n").map({ $0.trimmingCharacters(in: .whitespaces) }).last(where: { !$0.isEmpty }),
          last.hasSuffix("?") else { return nil }
    return short(last)
}

/// Tools that stop and wait for the user to answer something.
func waitingMessage(_ tool: String, _ i: [String: Any]) -> String? {
    let name = tool.components(separatedBy: "__").last ?? tool
    switch name {
    case "AskUserQuestion":
        let q = (i["questions"] as? [[String: Any]])?.first?["question"] as? String
        return short(q ?? "Claude has a question for you")
    case "ExitPlanMode": return "Plan ready for your review"
    case "request_directory": return "Pick a folder"
    case "propose_branch": return "Approve a branch name"
    case "start_session" where (i["initiation"] as? String) == "offer":
        return short("Start a new session? \(i["title"] as? String ?? "")")
    default: return nil
    }
}

func humanize(_ name: String) -> String {
    let words = name.replacingOccurrences(of: "_", with: " ").replacingOccurrences(of: "-", with: " ")
    return words.prefix(1).uppercased() + words.dropFirst()
}

/// One activity line, like the spinner text in Claude: the tool's own description when it has one.
func describe(_ tool: String, _ i: [String: Any]) -> String? {
    for key in ["description", "action_summary"] {
        if let d = i[key] as? String, !d.isEmpty { return short(d) }
    }
    let path = (i["file_path"] as? String) ?? (i["notebook_path"] as? String) ?? (i["path"] as? String) ?? ""
    let file = (path as NSString).lastPathComponent
    switch tool {
    case "Read": return "Reading \(file)"
    case "Edit", "MultiEdit", "NotebookEdit": return "Editing \(file)"
    case "Write": return "Writing \(file)"
    case "Grep": return short("Searching for “\(i["pattern"] as? String ?? "")”")
    case "Glob": return short("Finding \(i["pattern"] as? String ?? "files")")
    case "WebFetch": return "Fetching \(URL(string: i["url"] as? String ?? "")?.host ?? "a page")"
    case "WebSearch": return short("Searching the web for “\(i["query"] as? String ?? "")”")
    case "Skill": return "Using skill \(i["skill"] as? String ?? "")"
    case "TodoWrite", "TaskCreate", "TaskUpdate", "TaskList", "TaskGet", "ToolSearch": return nil
    default:
        if tool.hasPrefix("mcp__ccd_turn__") { return nil }
        return humanize(tool.components(separatedBy: "__").last ?? tool)
    }
}

/// Mirrors the task list: TodoWrite / Task* in the CLI, update_plan / wrap_up in the desktop app.
func applyTasks(_ tool: String, _ i: [String: Any]) {
    func items(_ any: Any?) -> [TaskItem]? {
        guard let arr = any as? [[String: Any]] else { return nil }
        return arr.map { TaskItem(content: short($0["content"] as? String ?? $0["subject"] as? String ?? ""),
                                  status: $0["status"] as? String ?? "pending") }
    }
    let name = tool.components(separatedBy: "__").last ?? tool
    if tool == "TodoWrite", let t = items(i["todos"]) {
        s.tasks = t
    } else if name == "update_plan" {
        if let t = items(i["items"]) { s.tasks = t }
        if (i["advance"] as? Bool) == true {
            if let a = s.tasks.firstIndex(where: { $0.status == "in_progress" }) { s.tasks[a].status = "completed" }
            if let b = s.tasks.firstIndex(where: { $0.status == "pending" }) { s.tasks[b].status = "in_progress" }
        }
        for n in (i["done"] as? [Int]) ?? [] where n >= 1 && n <= s.tasks.count { s.tasks[n - 1].status = "completed" }
        if let n = i["start"] as? Int, n >= 1, n <= s.tasks.count {
            for k in s.tasks.indices where s.tasks[k].status == "in_progress" { s.tasks[k].status = "pending" }
            s.tasks[n - 1].status = "in_progress"
        }
    } else if name == "wrap_up" {
        for k in s.tasks.indices { s.tasks[k].status = "completed" }
    } else if tool == "TaskCreate", let subject = i["subject"] as? String {
        s.tasks.append(TaskItem(content: short(subject), status: "pending"))
    } else if tool == "TaskUpdate", let id = i["taskId"] as? String, let n = Int(id), n >= 1, n <= s.tasks.count,
              let st = i["status"] as? String {
        if st == "deleted" { s.tasks.remove(at: n - 1) } else { s.tasks[n - 1].status = st }
    }
}

/// How long a permission prompt waits for an Allow/Deny click in the notch before Claude's own dialog takes over.
/// Keep it under the hook timeout in settings (30 s).
let waitSeconds = 25.0
var waitFor: String? = nil

let tool = obj["tool_name"] as? String ?? ""
let toolInput = obj["tool_input"] as? [String: Any] ?? [:]

switch event {
case "UserPromptSubmit":
    s.state = "working"
    s.prompt = cleanPrompt(obj["prompt"] as? String ?? "")
    s.started = now
    s.finished = nil
    s.tasks = []
    s.activity = "Thinking"
    s.message = ""
    s.ask = nil
    s.reply = nil

case "PreToolUse":
    if s.state == "done" || s.state == "idle" { s.started = now; s.finished = nil }
    let before = s.tasks
    applyTasks(tool, toolInput)
    for k in s.tasks.indices {
        if s.tasks[k].status != "completed" { s.tasks[k].doneAt = nil; continue }
        if s.tasks[k].doneAt != nil { continue }
        let old = before.first { $0.content == s.tasks[k].content && $0.status == "completed" }
        s.tasks[k].doneAt = old?.doneAt ?? now
    }
    s.state = "working"
    s.message = ""
    if let a = describe(tool, toolInput) { s.activity = a }
    if let wait = waitingMessage(tool, toolInput) {
        s.state = "needs"
        s.message = wait
    }
    if (tool.components(separatedBy: "__").last ?? tool) == "wrap_up",
       let ask = toolInput["ask"] as? String, !ask.isEmpty {
        s.ask = short(ask)
    }

case "PostToolUse", "PostToolUseFailure":
    if s.state == "needs" { s.state = "working"; s.message = "" }
    s.pending = nil; s.pendingUntil = nil

case "PermissionRequest":
    s.state = "needs"
    let what = describe(tool, toolInput).map { ": \($0)" } ?? ""
    s.message = short("Allow \(humanize(tool.components(separatedBy: "__").last ?? tool))\(what)?")
    waitFor = UUID().uuidString
    s.pending = waitFor
    s.pendingUntil = now + waitSeconds

case "Notification":
    let msg = obj["message"] as? String ?? ""
    let type = obj["notification_type"] as? String ?? ""
    let idle = type == "idle_prompt" || msg.lowercased().contains("waiting for your input")
    if !idle && type != "auth_success" && !msg.isEmpty {
        s.state = "needs"
        if s.pending == nil { s.message = short(msg) }
    }

case "Stop", "StopFailure":
    s.finished = now
    s.activity = ""
    if let text = obj["last_assistant_message"] as? String, !text.isEmpty {
        s.reply = plainReply(text)
    }
    let question = s.ask ?? trailingQuestion(obj["last_assistant_message"] as? String ?? "")
    if event == "Stop", let q = question {
        s.state = "needs" // the turn ended on a question for you
        s.message = q
    } else {
        s.state = "done"
        s.message = event == "StopFailure" ? "Stopped with an error" : ""
    }
    s.ask = nil

default:
    break
}

if let data = try? JSONEncoder().encode(s) {
    try? data.write(to: file, options: .atomic)
}

// Permission prompt: wait (without holding the lock) for an Allow/Deny click in the notch.
if let id = waitFor {
    if lockFd >= 0 { flock(lockFd, LOCK_UN) }
    let answerURL = Paths.responses.appendingPathComponent(id)
    var answer: String? = nil
    let deadline = Date().addingTimeInterval(waitSeconds)
    while Date() < deadline {
        if let a = try? String(contentsOf: answerURL, encoding: .utf8) {
            answer = a.trimmingCharacters(in: .whitespacesAndNewlines)
            break
        }
        usleep(150_000)
    }
    try? fm.removeItem(at: answerURL)

    // Clear the buttons, whether you answered or it timed out.
    if lockFd >= 0 { flock(lockFd, LOCK_EX) }
    if let d = try? Data(contentsOf: file), var cur = try? JSONDecoder().decode(SessionState.self, from: d), cur.pending == id {
        cur.pending = nil
        cur.pendingUntil = nil
        if answer == "allow" || answer == "deny" { cur.state = "working"; cur.message = "" }
        cur.updated = Date().timeIntervalSince1970
        if let data = try? JSONEncoder().encode(cur) { try? data.write(to: file, options: .atomic) }
    }
    if lockFd >= 0 { flock(lockFd, LOCK_UN) }

    let decision: [String: Any]? = answer == "allow" ? ["behavior": "allow"]
        : answer == "deny" ? ["behavior": "deny", "message": "Denied from the notch"] : nil
    if let decision,
       let out = try? JSONSerialization.data(withJSONObject: ["hookSpecificOutput": ["hookEventName": "PermissionRequest", "decision": decision]]) {
        FileHandle.standardOutput.write(out)
    }
}
exit(0)
