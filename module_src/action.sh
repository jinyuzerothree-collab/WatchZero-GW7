#!/system/bin/sh
# WatchZero（零界）Wear OS 免 WebView 原生面板（管理器卡片「操作」按钮一键切档 + 状态查看）
# 作者：雪糕 OVo

MODDIR="${0%/*}"
CONF_FILE="/data/adb/watchzero.conf"
BOOT_LOG="/data/adb/watchzero_boot.log"
MIF_MIN="/sys/devices/platform/17000010.devfreq_mif/devfreq/17000010.devfreq_mif/exynos_data/debug_scaling_devfreq_min"

PROFILE="hybrid"
if [ -r "$CONF_FILE" ]; then
  . "$CONF_FILE" 2>/dev/null
fi

case "$PROFILE" in
  hybrid) NEXT="powersave"; LABEL="纯省电（大核限峰+轻度限后台）" ;;
  powersave) NEXT="performance"; LABEL="性能流畅（前后台积极响应）" ;;
  performance) NEXT="stock"; LABEL="原厂调度（零参数修改）" ;;
  *) NEXT="hybrid"; LABEL="混合均衡（先性能开机+日常跟手省电）" ;;
esac

echo "========================================"
echo " WatchZero（零界）v2.2 — 状态与切换"
echo "========================================"
echo "- 已切换: $PROFILE -> $NEXT"
echo "- 说明: $LABEL"

sh "$MODDIR/apply_profile.sh" "$NEXT" live

echo "----------------------------------------"
for p in /sys/devices/system/cpu/cpufreq/policy*; do
  [ -d "$p" ] || continue
  pn="$(basename "$p")"
  echo "- ${pn}: $(cat "$p/scaling_governor" 2>/dev/null) / max=$(cat "$p/scaling_max_freq" 2>/dev/null)"
done
[ -r "$MIF_MIN" ] && echo "- MIF_min: $(cat "$MIF_MIN" 2>/dev/null)"
if [ -r /sys/kernel/ems/taskgroup/top-app/uclamp_min ]; then
  echo "- uclamp: top=$(cat /sys/kernel/ems/taskgroup/top-app/uclamp_min 2>/dev/null) fg=$(cat /sys/kernel/ems/taskgroup/foreground/uclamp_min 2>/dev/null) bg_max=$(cat /sys/kernel/ems/taskgroup/background/uclamp_max 2>/dev/null)"
fi
echo "- VM: dirty_wb=$(cat /proc/sys/vm/dirty_writeback_centisecs 2>/dev/null) dirty_exp=$(cat /proc/sys/vm/dirty_expire_centisecs 2>/dev/null) stat=$(cat /proc/sys/vm/stat_interval 2>/dev/null)"
if [ -r "$BOOT_LOG" ]; then
  echo "----------------------------------------"
  grep -E '^(profile|boot_completed_uptime_sec|nobootanim|usap_prop)=' "$BOOT_LOG" 2>/dev/null
fi
echo "----------------------------------------"
if [ "$NEXT" = "stock" ]; then
  echo "- 已还原原厂运行时参数；下次重启全程零调度干预。"
else
  echo "- 日常调度已立即生效（零后台常驻）！"
  echo "- 开机冲刺与 USAP 开关将于下次重启生效。"
fi
echo "========================================"
