#!/bin/bash
set -euo pipefail
project_dir="$(cd "$(dirname "$0")" && pwd)"
agent_dir="$HOME/Library/LaunchAgents"
log_dir="$HOME/Library/Logs/Moliu"
mkdir -p "$agent_dir" "$log_dir"
agent="$agent_dir/im.levitan.moliu.auto-renew.plist"
python3 - "$project_dir" "$agent" "$log_dir" <<'PY'
import os,plistlib,sys
project,agent,logs=sys.argv[1:]
data={'Label':'im.levitan.moliu.auto-renew','ProgramArguments':['/bin/bash',os.path.join(project,'Scripts/auto-renew.sh')],
      'RunAtLoad':True,'StartInterval':14400,'LimitLoadToSessionType':'Aqua',
      'StandardOutPath':os.path.join(logs,'auto-renew.log'),'StandardErrorPath':os.path.join(logs,'auto-renew-error.log'),
      'EnvironmentVariables':{'PATH':'/usr/bin:/bin:/usr/sbin:/sbin'}}
with open(agent,'wb') as stream: plistlib.dump(data,stream)
os.chmod(agent,0o600)
PY
launchctl bootout "gui/$(id -u)" "$agent" 2>/dev/null || true
launchctl bootstrap "gui/$(id -u)" "$agent"
echo "已启用自动续签：每四小时检查，距到期三天内且手机可连接时更新。"
echo "Mac 需要开机并登录，iPhone 需已配对、开启开发者模式且可连接。"
echo "不会保存 Apple 账号密码；钥匙串锁定或设备离线时，稍后自动重试。"
