#!/system/bin/sh
SKIPUNZIP=0

MODEL="$(getprop ro.product.model)"
BOOT_MODEL="$(getprop ro.boot.em.model)"
CONF_FILE="/data/adb/watchzero.conf"

ui_print "****************************************"
ui_print " WatchZero（零界）v2.2 — by 雪糕 OVo"
ui_print "****************************************"
ui_print "- 设备型号: $MODEL ($BOOT_MODEL)"

# 0. 老版本 gw7_fastboot_smooth 无痛迁移（保留已有 up_param 原厂备份与标记）
if [ -d "/data/adb/modules/gw7_fastboot_smooth" ]; then
  touch "/data/adb/modules/gw7_fastboot_smooth/remove" 2>/dev/null
  ui_print "- [Migration] 已标记移除旧版模块 gw7_fastboot_smooth，重启后生效"
fi
rm -f /data/adb/post-fs-data.d/00_gw7_antibrick.sh /data/adb/.gw7_boot_fail_count 2>/dev/null

# 1. 刷入时自选调度模式（手表点屏 / 音量键循环切换，6秒无操作自动确认当前项，兼容 ADB 静默刷入）
PROFILE="hybrid"
if [ -r "$CONF_FILE" ]; then
  . "$CONF_FILE" 2>/dev/null
fi
case "$PROFILE" in
  hybrid|powersave|performance|stock) ;;
  *) PROFILE="hybrid" ;;
esac

profile_label() {
  case "$1" in
    hybrid) echo "混合均衡（先性能开机，日常亮屏跟手熄屏省电，推荐）" ;;
    powersave) echo "纯省电模式（开机不拉满，大核温和限峰+轻度限后台）" ;;
    performance) echo "性能流畅模式（开机满血，前后台响应最积极）" ;;
    stock) echo "原厂调度（不修改任何调度，仅去黄字/无动画/防砖）" ;;
  esac
}

next_profile() {
  case "$1" in
    hybrid) echo "powersave" ;;
    powersave) echo "performance" ;;
    performance) echo "stock" ;;
    *) echo "hybrid" ;;
  esac
}

ui_print "----------------------------------------"
ui_print "- 请选择调度模式（默认保留当前项）："
ui_print "  [1] 混合均衡：先性能开机，亮屏跟手熄屏省电（推荐）"
ui_print "  [2] 纯省电模式：开机不拉满，大核限峰+轻度限后台"
ui_print "  [3] 性能流畅模式：开机满血，前后台响应最积极"
ui_print "  [4] 原厂调度：不修改任何调度，仅去黄字/无动画/防砖"
ui_print "- 当前选中: $(profile_label "$PROFILE")"
if command -v getevent >/dev/null 2>&1; then
  ui_print "- 6 秒内轻触屏幕（或按音量键）循环切换；停止操作 4 秒自动确认"
  RAW_EVT="/dev/.wz_sel_evt_$$"
  rm -f "$RAW_EVT" 2>/dev/null
  WAIT_LIMIT=6
  while true; do
    : > "$RAW_EVT"
    (getevent -q 2>/dev/null > "$RAW_EVT") &
    GE_PID=$!
    TRIGGERED=0
    TICK=0
    while [ "$TICK" -lt "$WAIT_LIMIT" ]; do
      sleep 1
      TICK=$((TICK + 1))
      if [ -s "$RAW_EVT" ] && grep -qE ' 0001 (014a|0072|0073) 00000001$' "$RAW_EVT" 2>/dev/null; then
        TRIGGERED=1
        break
      fi
    done
    kill "$GE_PID" 2>/dev/null
    wait "$GE_PID" 2>/dev/null
    if [ "$TRIGGERED" = "1" ]; then
      PROFILE="$(next_profile "$PROFILE")"
      ui_print "  => 已切换为: $(profile_label "$PROFILE")"
      WAIT_LIMIT=4
    else
      break
    fi
  done
  rm -f "$RAW_EVT" 2>/dev/null
fi

echo "PROFILE=$PROFILE" > "$CONF_FILE" 2>/dev/null
ui_print "- 已确认调度模式: $(profile_label "$PROFILE")"
ui_print "  （刷入后随时在管理器卡片点「操作」按钮免重刷切换，不依赖 WebView）"

# 同步 system.prop 中的 USAP 开关（hybrid/performance 开启；powersave 关闭；stock 注释交由系统原厂决定）
if [ -f "$MODPATH/system.prop" ]; then
  if [ "$PROFILE" = "stock" ]; then
    if grep -qE '^#?[[:space:]]*persist\.sys\.usap_pool_enabled=' "$MODPATH/system.prop" 2>/dev/null; then
      sed -i 's/^#\{0,1\}[[:space:]]*persist\.sys\.usap_pool_enabled=.*/# persist.sys.usap_pool_enabled=false/' "$MODPATH/system.prop" 2>/dev/null
    fi
  else
    if [ "$PROFILE" = "powersave" ]; then
      USAP_VAL="false"
    else
      USAP_VAL="true"
    fi
    if grep -qE '^#?[[:space:]]*persist\.sys\.usap_pool_enabled=' "$MODPATH/system.prop" 2>/dev/null; then
      sed -i "s/^#\{0,1\}[[:space:]]*persist\.sys\.usap_pool_enabled=.*/persist.sys.usap_pool_enabled=${USAP_VAL}/" "$MODPATH/system.prop" 2>/dev/null
    else
      printf '\npersist.sys.usap_pool_enabled=%s\n' "$USAP_VAL" >> "$MODPATH/system.prop" 2>/dev/null
    fi
  fi
fi

# 2. 赋予脚本可执行权限（先赋权以便调用动态 patch 脚本）
set_perm_recursive "$MODPATH" 0 0 0755 0644
chmod 0755 "$MODPATH/post-fs-data.sh" "$MODPATH/service.sh" "$MODPATH/uninstall.sh" \
           "$MODPATH/action.sh" "$MODPATH/apply_profile.sh" "$MODPATH/patch_up_param.sh" \
           "$MODPATH/00_watchzero_antibrick.sh" 2>/dev/null

# 3. 通用机内动态 up_param 去黄字（自动通吃 SM-L300/L310/L315/L3150/L705 等三星手表）
# 任何跳过或异常均不阻断调度与防砖核心功能安装
ui_print "----------------------------------------"
if [ -f "$MODPATH/patch_up_param.sh" ]; then
  UP_LOG="/dev/.wz_up_out_$$"
  sh "$MODPATH/patch_up_param.sh" > "$UP_LOG" 2>&1
  UP_RC=$?
  while IFS= read -r _line; do
    ui_print "$_line"
  done < "$UP_LOG"
  rm -f "$UP_LOG"
  if [ "$UP_RC" -ne 0 ]; then
    ui_print "- [up_param] 已安全跳过 (rc=$UP_RC)，不影响其余优化与防砖功能"
  fi
fi
rm -rf "$MODPATH/payload"

# 4. 对核心系统与手表 UI 包执行一次 speed-profile ART 预编译（缩短开机与滑动卡顿）
ui_print "----------------------------------------"
ui_print "- 预编译核心系统 UI 包 (speed-profile)..."
for pkg in com.android.systemui com.samsung.android.wearable.sysui com.google.android.wearable.sysui com.samsung.android.watch.home com.samsung.android.wear.shealth com.google.android.wearable.app; do
  if pm path "$pkg" >/dev/null 2>&1; then
    ui_print "  * 编译 $pkg"
    cmd package compile -m speed-profile -f "$pkg" >/dev/null 2>&1
  fi
done
(cmd package bg-dexopt-job >/dev/null 2>&1 &)

# 5. 部署无音量键三层防砖自救守护到 /data/adb/post-fs-data.d/（先于全部第三方模块执行）
mkdir -p /data/adb/post-fs-data.d 2>/dev/null
if [ -f "$MODPATH/00_watchzero_antibrick.sh" ]; then
  cp -f "$MODPATH/00_watchzero_antibrick.sh" /data/adb/post-fs-data.d/00_watchzero_antibrick.sh
  chmod 0755 /data/adb/post-fs-data.d/00_watchzero_antibrick.sh
  echo "0" > /data/adb/.watchzero_boot_fail_count
  ui_print "- [Anti-Brick] 已部署三层无音量键防砖守护："
  ui_print "  * 开机见标连按 2 次下键（返回键）立即禁坏模块自救"
  ui_print "  * 卡开机强重启 2 次，第 3 次自动禁用全部坏模块"
  ui_print "  * 卡开机超 110 秒未进桌面自动禁用全部坏模块并重启"
fi

ui_print "****************************************"
ui_print "- 安装完成！重启手表生效（零后台常驻）"
ui_print "- 诊断日志：/data/adb/watchzero_boot.log"
ui_print "****************************************"
