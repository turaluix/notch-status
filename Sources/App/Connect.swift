import AppKit

/// Connecting Notch Status to Claude Code: hook entries in ~/.claude/settings.json that run the helper
/// on each session event. Everything else in the settings file is left as it is, and a backup is made first.
enum ClaudeHooks {
    static let fm = FileManager.default
    static let settings = fm.homeDirectoryForCurrentUser.appendingPathComponent(".claude/settings.json")
    static let backup = fm.homeDirectoryForCurrentUser.appendingPathComponent(".claude/settings.json.bak-notchstatus")
    static let command = "\"$HOME/.notch-status/bin/notch-hook\" 2>/dev/null || true"
    static let events = ["SessionStart", "UserPromptSubmit", "PreToolUse", "PostToolUse", "PostToolUseFailure",
                         "PermissionRequest", "Notification", "Stop", "StopFailure", "SessionEnd"]
    static let toolEvents: Set<String> = ["PreToolUse", "PostToolUse", "PostToolUseFailure", "PermissionRequest"]

    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    /// Copy the helper out of the app bundle to ~/.notch-status/bin, where the hooks point. Done on every
    /// launch, so an updated app updates its helper; the swap is an atomic rename, safe even mid-hook.
    static func installHelper() {
        guard let src = Bundle.main.url(forAuxiliaryExecutable: "notch-hook"),
              let bytes = try? Data(contentsOf: src) else { return }
        let dst = Paths.hook
        if (try? Data(contentsOf: dst)) == bytes { return }
        try? fm.createDirectory(at: dst.deletingLastPathComponent(), withIntermediateDirectories: true)
        let tmp = dst.appendingPathExtension("new")
        guard (try? bytes.write(to: tmp)) != nil else { return }
        chmod(tmp.path, 0o755)
        rename(tmp.path, dst.path)
    }

    static func readSettings() throws -> [String: Any] {
        guard fm.fileExists(atPath: settings.path) else { return [:] }
        let data = try Data(contentsOf: settings)
        if data.allSatisfy({ $0 == 0x20 || $0 == 0x0A || $0 == 0x0D || $0 == 0x09 }) { return [:] }
        guard let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw Failure(message: "~/.claude/settings.json isn't valid JSON, so Notch Status left it alone. Fix the file, then try again.")
        }
        return obj
    }

    static func isMine(_ hook: Any) -> Bool {
        ((hook as? [String: Any])?["command"] as? String)?.contains("notch-hook") ?? false
    }

    /// Connected means our current helper is wired to every event (older builds used a different path).
    static func isConnected() -> Bool {
        guard let s = try? readSettings(), let hooks = s["hooks"] as? [String: Any] else { return false }
        return events.allSatisfy { ev in
            ((hooks[ev] as? [[String: Any]]) ?? []).contains { g in
                ((g["hooks"] as? [Any]) ?? []).contains { ((($0 as? [String: Any])?["command"] as? String) ?? "") == command }
            }
        }
    }

    /// Our hook groups removed, everything else kept.
    static func withoutOurs(_ hooks: [String: Any]) -> [String: Any] {
        var out = hooks
        for (ev, value) in hooks {
            guard let groups = value as? [[String: Any]] else { continue }
            let kept = groups.compactMap { g -> [String: Any]? in
                var g = g
                let rest = ((g["hooks"] as? [Any]) ?? []).filter { !isMine($0) }
                if rest.isEmpty && !((g["hooks"] as? [Any]) ?? []).isEmpty { return nil }
                g["hooks"] = rest
                return g
            }
            out[ev] = kept.isEmpty ? nil : kept
        }
        return out
    }

    static func write(_ s: [String: Any]) throws {
        try fm.createDirectory(at: settings.deletingLastPathComponent(), withIntermediateDirectories: true)
        if fm.fileExists(atPath: settings.path) {
            try? fm.removeItem(at: backup)
            try fm.copyItem(at: settings, to: backup)
        }
        let data = try JSONSerialization.data(withJSONObject: s, options: [.prettyPrinted, .withoutEscapingSlashes])
        try data.write(to: settings, options: .atomic)
    }

    static func connect() throws {
        installHelper()
        var s = try readSettings()
        var hooks = withoutOurs((s["hooks"] as? [String: Any]) ?? [:])
        for ev in events {
            // The permission hook waits up to 25 s for an Allow/Deny click in the notch, so it needs a longer timeout.
            var group: [String: Any] = ["hooks": [["type": "command", "command": command,
                                                   "timeout": ev == "PermissionRequest" ? 30 : 5]]]
            if toolEvents.contains(ev) { group["matcher"] = "*" }
            hooks[ev] = ((hooks[ev] as? [[String: Any]]) ?? []) + [group]
        }
        s["hooks"] = hooks
        try write(s)
    }

    static func disconnect() throws {
        var s = try readSettings()
        let hooks = withoutOurs((s["hooks"] as? [String: Any]) ?? [:])
        s["hooks"] = hooks.isEmpty ? nil : hooks
        try write(s)
    }

    /// Asks to connect: now, or later from the notch.
    static func askToConnect(store: Store) {
        let alert = NSAlert()
        alert.messageText = "Connect Notch Status to Claude Code?"
        alert.informativeText = """
        Notch Status shows your Claude Code sessions in the notch. To see them, it adds hooks to \
        ~/.claude/settings.json that run its helper on each session event. Your settings are backed up \
        to settings.json.bak-notchstatus first.

        You can disconnect any time: right-click the notch while it's open.
        """
        alert.addButton(withTitle: "Connect")
        alert.addButton(withTitle: "Not Now")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn {
            connectShowingErrors(store: store)
        }
    }

    static func connectShowingErrors(store: Store) {
        do { try connect() } catch { show(error) }
        store.connected = isConnected()
    }

    static func disconnectShowingErrors(store: Store) {
        do { try disconnect() } catch { show(error) }
        store.connected = isConnected()
    }

    static func show(_ error: Error) {
        let alert = NSAlert()
        alert.messageText = "Notch Status couldn't update Claude Code's settings"
        alert.informativeText = error.localizedDescription
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }
}
