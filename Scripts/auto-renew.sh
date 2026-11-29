#!/bin/bash
# Noninteractive launchd job: renew only near expiry and when a paired phone is reachable.
set -euo pipefail
project_dir="$(cd "$(dirname "$0")/.." && pwd)"
cd "$project_dir"
profile="$project_dir/DerivedData/Build/Products/Debug-iphoneos/Moliu.app/embedded.mobileprovision"
if [ ! -f "$profile" ]; then echo "No existing personal build; run 安装或续签.command once."; exit 0; fi
profile_expiry() {
  security cms -D -i "$profile" 2>/dev/null | python3 -c 'import sys,plistlib,datetime; p=plistlib.loads(sys.stdin.buffer.read()); print(int(p["ExpirationDate"].replace(tzinfo=datetime.timezone.utc).timestamp()))'
}
expires="$(profile_expiry)"
remaining=$((expires - $(date -u +%s)))
if [ "${1:-}" = "--status" ] || { [ "${1:-}" != "--now" ] && [ "$remaining" -gt 259200 ]; }; then
  echo "Signature valid for $((remaining / 3600)) more hours; renewal begins within 72 hours of expiry."
  exit 0
fi
status_file="$(mktemp -t moliu-auto-devices)"
trap 'rm -f "$status_file"' EXIT
xcrun devicectl list devices --json-output "$status_file" >/dev/null
device_id="$(python3 - "$status_file" <<'PY'
import json,sys
devices=json.load(open(sys.argv[1]))['result']['devices']
connected=[d for d in devices if d.get('hardwareProperties',{}).get('reality')=='physical' and d.get('connectionProperties',{}).get('tunnelState')=='connected']
print(connected[0]['identifier'] if len(connected)==1 else '')
PY
)"
if [ -z "$device_id" ]; then echo "No single paired phone reachable; retry on the next run."; exit 0; fi
echo "$(date -u '+%Y-%m-%dT%H:%M:%SZ') Renewing personal signature."
# No passwords are stored or requested. The login keychain must be available.
xcodebuild -quiet -project Moliu.xcodeproj -scheme Moliu -destination 'generic/platform=iOS' \
  -derivedDataPath DerivedData -allowProvisioningUpdates -allowProvisioningDeviceRegistration build
new_expiry="$(profile_expiry)"
if [ "${1:-}" != "--now" ] && [ "$new_expiry" -le "$expires" ] && [ "$remaining" -gt 0 ]; then
  echo "Xcode retained the existing valid profile; no reinstall needed, will check again later."
  exit 0
fi
if [ "$new_expiry" -le "$(date -u +%s)" ]; then echo "No valid renewed profile available; will retry."; exit 1; fi
xcrun devicectl device install app --device "$device_id" \
  "$project_dir/DerivedData/Build/Products/Debug-iphoneos/Moliu.app"
echo "Renewed and updated; app data retained."
