#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd)"
source "$PROJECT_ROOT/Script/Process/linux/workspace_root.sh"
MON_ROOT="$(resolve_mon_workspace_root "$PROJECT_ROOT")"
MODULE_LAUNCHER="$MON_ROOT/Script/launch/linux/monpm-module.sh"

args=("$@")
provider="${MON_QQBOT_PROVIDER:-}"
if [[ -z "$provider" && -f "$MON_ROOT/Config/ENV/bot.env" ]]; then
  provider="$(sed -n 's/^MON_QQBOT_PROVIDER=//p' "$MON_ROOT/Config/ENV/bot.env" | tr -d '\r')"
fi
skip_napcat=1
[[ "$provider" == "napcat" ]] && skip_napcat=0
for arg in "$@"; do
  [[ "$arg" == "--skip-napcat" ]] && skip_napcat=1
done

echo "================================================"
echo "MonBot MonPM 启动工具 (Linux)"
echo "================================================"
if [[ "$skip_napcat" -eq 0 ]]; then
  "$MODULE_LAUNCHER" napcat start "${args[@]}"
fi
"$MODULE_LAUNCHER" bot start "${args[@]}"
"$MODULE_LAUNCHER" bot status
"$MODULE_LAUNCHER" napcat status
