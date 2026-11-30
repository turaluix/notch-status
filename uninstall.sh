#!/bin/zsh
# Removes Notch Status completely: its hooks in ~/.claude/settings.json (other hooks are kept),
# the app, its data in ~/.notch-status, and any login item from older versions.
pkill -x NotchStatus 2>/dev/null
PLIST=~/Library/LaunchAgents/local.notch-status.plist
launchctl bootout gui/$(id -u) $PLIST 2>/dev/null; rm -f $PLIST
rm -rf /Applications/NotchStatus.app ~/Applications/NotchStatus.app ~/.notch-status
/usr/bin/python3 - ~/.claude/settings.json <<'PY'
import json, os, sys
p = sys.argv[1]
if not os.path.exists(p): sys.exit()
d = json.load(open(p)); hooks = d.get("hooks", {})
for ev in list(hooks):
    groups = []
    for g in hooks[ev]:
        rest = [h for h in g.get("hooks", []) if "notch-hook" not in h.get("command", "")]
        if rest or not g.get("hooks"): groups.append({**g, "hooks": rest})
    if groups: hooks[ev] = groups
    else: del hooks[ev]
if not hooks: d.pop("hooks", None)
json.dump(d, open(p, "w"), indent=2)
PY
echo "removed Notch Status"
