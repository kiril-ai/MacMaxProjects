#!/bin/sh
# Builds VinylPop, installs it to ~/Applications and opens it at every login.
set -e
cd "$(dirname "$0")"
if ! xcrun --find swiftc >/dev/null 2>&1; then
    echo "Apple's developer tools are needed. Run:  xcode-select --install"
    echo "When that finishes, run this script again."
    exit 1
fi
echo "Building VinylPop..."
./build.sh
mkdir -p "$HOME/Applications" "$HOME/Library/LaunchAgents"
pkill -x VinylPop || true
rm -rf "$HOME/Applications/VinylPop.app"
cp -R VinylPop.app "$HOME/Applications/"
AGENT="$HOME/Library/LaunchAgents/local.vinylpop.plist"
cat > "$AGENT" <<P
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>Label</key><string>local.vinylpop</string>
<key>ProgramArguments</key><array><string>/usr/bin/open</string><string>$HOME/Applications/VinylPop.app</string></array>
<key>RunAtLoad</key><true/>
</dict></plist>
P
launchctl bootout "gui/$(id -u)/local.vinylpop" 2>/dev/null || true
launchctl bootstrap "gui/$(id -u)" "$AGENT"   # also opens the app now
echo "Done. VinylPop is open and will start each time you log in."
