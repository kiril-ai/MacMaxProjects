#!/bin/sh
launchctl bootout "gui/$(id -u)/local.vinylpop" 2>/dev/null || true
pkill -x VinylPop || true
rm -f "$HOME/Library/LaunchAgents/local.vinylpop.plist"
rm -rf "$HOME/Applications/VinylPop.app"
echo "VinylPop removed."
