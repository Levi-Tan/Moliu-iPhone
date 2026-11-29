#!/bin/bash
# Double-click on the Mac to install or renew the personal development signature.
set -euo pipefail
project_dir="$(cd "$(dirname "$0")" && pwd)"
cd "$project_dir"
status_file="$(mktemp -t moliu-devices)"
build_log="$(mktemp -t moliu-build)"
trap 'rm -f "$status_file" "$build_log"' EXIT
echo "请连接并解锁 iPhone，保持开发者模式开启。"
xcrun devicectl list devices --json-output "$status_file" >/dev/null
device_id="$(python3 - "$status_file" <<'PY'
import json, sys
devices = json.load(open(sys.argv[1]))['result']['devices']
connected = [d for d in devices if d.get('hardwareProperties', {}).get('reality') == 'physical' and d.get('connectionProperties', {}).get('tunnelState') == 'connected']
if len(connected) != 1:
    sys.exit('请只连接一台 iPhone，解锁并确认信任后重试。')
print(connected[0]['identifier'])
PY
)"
echo "正在重新签名墨流和小组件……"
build_app() {
  xcodebuild -quiet -project Moliu.xcodeproj -scheme Moliu \
    -destination 'generic/platform=iOS' -derivedDataPath DerivedData \
    -allowProvisioningUpdates -allowProvisioningDeviceRegistration build
}
if ! build_app >"$build_log" 2>&1; then
  cat "$build_log"
  if grep -q 'errSecInternalComponent' "$build_log"; then
    echo "签名钥匙串被锁定；请按系统提示输入 Mac 登录密码解锁。"
    security unlock-keychain "$HOME/Library/Keychains/login.keychain-db"
    build_app
  else
    exit 1
  fi
fi
echo "正在安装到 iPhone……"
xcrun devicectl device install app --device "$device_id" \
  "$project_dir/DerivedData/Build/Products/Debug-iphoneos/Moliu.app"
xcrun devicectl device process launch --device "$device_id" im.levitan.moliu
echo "已安装并启动。使用同一 Bundle ID 更新安装会保留 App 数据。"
