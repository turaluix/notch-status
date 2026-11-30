#!/bin/zsh
# For development: builds the app, puts it in /Applications and opens it.
# On first launch the app asks to connect to Claude Code (it adds its hooks to ~/.claude/settings.json).
set -e
cd "$(dirname "$0")"
./build.sh

# Clean up earlier development installs: the old app in ~/Applications and its login item.
pkill -x NotchStatus 2>/dev/null || true
rm -rf ~/Applications/NotchStatus.app
PLIST=~/Library/LaunchAgents/local.notch-status.plist
launchctl bootout gui/$(id -u) $PLIST 2>/dev/null || true
rm -f $PLIST

rm -rf /Applications/NotchStatus.app
cp -R build/NotchStatus.app /Applications/
open /Applications/NotchStatus.app
echo "installed /Applications/NotchStatus.app"
