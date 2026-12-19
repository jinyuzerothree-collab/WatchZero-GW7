#!/system/bin/sh
# WatchZero（零界）— Galaxy Watch 7 (SM-L300) 无音量键 KernelSU / Magisk 防砖自救守护
# 作者：雪糕 OVo
# post-fs-data.d 阶段优先执行，先于所有第三方模块。
#
# 双重早期触发机制（无需音量键，完全适配手表仅有的上/下两个物理键）：
# 1. 手表实体按键救砖：开机出现 Samsung 标志时，在 2 秒窗口内连续短按「下键（返回键）」或任意物理键 >= 2 次，
#    立即禁用除本模块与元模块（如 magic_mount_rs）外的全部第三方模块，清空 modules_update 并重启开机；
# 2. 连续卡开机自动救砖：每次开机计数 +1，进桌面（sys.boot_completed=1）由 service.sh 自动清零；
#    若刷入坏模块导致卡开机，只需长按上下键强行重启 2 次，第 3 次开机自动禁用全部坏模块并重启复活！

SELF_ID="watchzero_gw7"
COUNT_FILE="/data/adb/.watchzero_boot_fail_count"
RESCUE_LOG="/data/adb/watchzero_antibrick.log"
MOD_ROOT="/data/adb/modules"
UPD_ROOT="/data/adb/modules_update"

disable_all_other_modules() {
  reason="$1"
  ts="$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null || echo 'boot')"
  {
    echo "=== WatchZero Anti-Brick Triggered ($ts) ==="
    echo "reason=$reason"
  } >> "$RESCUE_LOG" 2>/dev/null

  # 1. 禁用除自身与 metamodule（如 magic_mount_rs）以外的全部模块
  if [ -d "$MOD_ROOT" ]; then
    for m in "$MOD_ROOT"/*; do
      [ -d "$m" ] || continue
      id="$(basename "$m")"
      [ "$id" = "$SELF_ID" ] && continue
      if [ -f "$m/module.prop" ] && grep -q '^metamodule=1' "$m/module.prop" 2>/dev/null; then
        continue
      fi
      touch "$m/disable" 2>/dev/null
      echo "disabled_module=$id" >> "$RESCUE_LOG" 2>/dev/null
    done
  fi

  # 2. 清空待安装的坏模块更新队列（防止重启后继续挂载刚刷的坏包）
  if [ -d "$UPD_ROOT" ]; then
    for u in "$UPD_ROOT"/*; do
      [ -e "$u" ] || continue
      uid="$(basename "$u")"
      [ "$uid" = "$SELF_ID" ] && continue
      rm -rf "$u" 2>/dev/null
      echo "removed_pending_update=$uid" >> "$RESCUE_LOG" 2>/dev/null
    done
  fi

  echo "0" > "$COUNT_FILE" 2>/dev/null
  sync
  /system/bin/reboot 2>/dev/null || reboot
  exit 0
}

# ---- 机制 A：连续卡开机计数器检查（强重启 2 次，第 3 次自动自救） ----
COUNT=0
if [ -r "$COUNT_FILE" ]; then
  RAW="$(cat "$COUNT_FILE" 2>/dev/null)"
  case "$RAW" in
    ''|*[!0-9]*) COUNT=0 ;;
    *) COUNT="$RAW" ;;
  esac
fi
COUNT=$((COUNT + 1))
echo "$COUNT" > "$COUNT_FILE" 2>/dev/null
sync

if [ "$COUNT" -ge 3 ]; then
  disable_all_other_modules "bootloop_counter_reached_${COUNT}"
fi

# ---- 机制 B：手表物理键（下键/上键）开机 2 秒窗口救砖监听 ----
if command -v getevent >/dev/null 2>&1; then
  EVT_TMP="/dev/.watchzero_key_rescue.tmp"
  rm -f "$EVT_TMP" 2>/dev/null
  # 监听所有输入设备的按键按下事件（EV_KEY = 0001，value = 00000001），覆盖手表下键(KEY_BACK)/上键(KEY_POWER/KEY_HOME)
  (getevent -q 2>/dev/null > "$EVT_TMP") &
  GE_PID=$!
  sleep 2
  kill "$GE_PID" 2>/dev/null
  wait "$GE_PID" 2>/dev/null
  if [ -r "$EVT_TMP" ]; then
    KEY_PRESSES="$(grep -c ' 0001 .* 00000001$' "$EVT_TMP" 2>/dev/null || echo 0)"
    rm -f "$EVT_TMP" 2>/dev/null
    case "$KEY_PRESSES" in
      ''|*[!0-9]*) KEY_PRESSES=0 ;;
    esac
    if [ "$KEY_PRESSES" -ge 2 ]; then
      disable_all_other_modules "watch_physical_key_pressed_${KEY_PRESSES}"
    fi
  fi
fi
