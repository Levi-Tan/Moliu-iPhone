#!/bin/bash
set -euo pipefail
agent="$HOME/Library/LaunchAgents/im.levitan.moliu.auto-renew.plist"
launchctl bootout "gui/$(id -u)" "$agent" 2>/dev/null || true
if [ -f "$agent" ]; then rm "$agent"; fi
echo "已停用自动续签，App 和本机记录均保留。"
