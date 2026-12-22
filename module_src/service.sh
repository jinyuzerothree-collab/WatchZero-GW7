#!/system/bin/sh
# WatchZero（零界）晚启动阶段脚本 v2.1（零后台常驻）
# 等待系统就绪 -> 调用 apply_profile.sh 恢复原厂节能并应用所选档位（stock 档全程不修改）-> 记录诊断日志后立即退出。

MODDIR="${0%/*}"
SELF_ID="watchzero_gw7"
CONF_FILE="/data/adb/watchzero.conf"
LOG_FILE="/data/adb/watchzero_boot.log"
RESCUE_LOG="/data/adb/watchzero_antibrick.log"
COUNT_FILE="/data/adb/.watchzero_boot_fail_count"
MIF_DIR="/sys/devices/platform/17000010.devfreq_mif/devfreq/17000010.devfreq_mif"

PROFILE="hybrid"
if [ -r "$CONF_FILE" ]; then
  . "$CONF_FILE" 2>/dev/null
fi
case "$PROFILE" in
  hybrid|powersave|performance|stock) ;;
  *) PROFILE="hybrid" ;;
esac

# 等待 sys.boot_completed=1（最多 65 秒恢复原厂 CPU/MIF 节能；若满 110 秒仍未进桌面则触发防砖自救）
BOOT_OK=0
i=0
while [ "$i" -lt 65 ]; do
  if [ "$(getprop sys.boot_completed)" = "1" ]; then
    BOOT_OK=1
    echo "0" > "$COUNT_FILE" 2>/dev/null
    break
  fi
  sleep 1
  i=$((i + 1))
done

read BOOT_UPTIME _ < /proc/uptime 2>/dev/null

# 若 65 秒仍未开机完成，在后台继续观察至 110 秒，超时则自动禁用全部第三方模块并重启自救
if [ "$BOOT_OK" = "0" ]; then
  (
    j=0
    while [ "$j" -lt 45 ]; do
      if [ "$(getprop sys.boot_completed)" = "1" ]; then
        echo "0" > "$COUNT_FILE" 2>/dev/null
        exit 0
      fi
      sleep 1
      j=$((j + 1))
    done
    echo "=== WatchZero Anti-Brick Timeout 110s ($(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null)) ===" >> "$RESCUE_LOG" 2>/dev/null
    for m in /data/adb/modules/*; do
      [ -d "$m" ] || continue
      id="$(basename "$m")"
      [ "$id" = "$SELF_ID" ] && continue
      if [ -f "$m/module.prop" ] && grep -q '^metamodule=1' "$m/module.prop" 2>/dev/null; then
        continue
      fi
      touch "$m/disable" 2>/dev/null
      echo "timeout_disabled=$id" >> "$RESCUE_LOG" 2>/dev/null
    done
    for u in /data/adb/modules_update/*; do
      [ -e "$u" ] || continue
      uid="$(basename "$u")"
      [ "$uid" = "$SELF_ID" ] && continue
      rm -rf "$u" 2>/dev/null
    done
    echo "0" > "$COUNT_FILE" 2>/dev/null
    sync
    /system/bin/reboot 2>/dev/null || reboot
  ) &
fi

# 原厂调度：不修改调度参数、不改过渡动画，仅只读采集诊断日志后退出
if [ "$PROFILE" != "stock" ]; then
  # 混合/性能模式给表盘与 SystemUI 首帧留 5 秒冲刺缓冲；纯省电模式仅等 1 秒
  if [ "$PROFILE" = "powersave" ]; then
    sleep 1
  else
    sleep 5
  fi

  # 统一调用调度引擎恢复原厂节能策略并应用所选档位日常参数
  sh "$MODDIR/apply_profile.sh" "$PROFILE" boot

  # 首次安装后将全局过渡动画提速至 0.5x（不设为 0，确保 Wear M3 / Lottie 动效正常）
  if [ ! -f "$MODDIR/.anim_applied" ]; then
    settings put global window_animation_scale 0.5 2>/dev/null
    settings put global transition_animation_scale 0.5 2>/dev/null
    settings put global animator_duration_scale 0.5 2>/dev/null
    touch "$MODDIR/.anim_applied"
  fi
fi

# 读取当前 uclamp 辅助函数
read_uclamp() {
  _g="$1"
  _k="$2"
  if [ -r "/sys/kernel/ems/taskgroup/${_g}/uclamp_${_k}" ]; then
    cat "/sys/kernel/ems/taskgroup/${_g}/uclamp_${_k}" 2>/dev/null
  elif [ -r "/dev/cpuctl/${_g}/cpu.uclamp.${_k}" ]; then
    cat "/dev/cpuctl/${_g}/cpu.uclamp.${_k}" 2>/dev/null
  else
    echo "n/a"
  fi
}

# 记录本次开机耗时与恢复状态供核查与反馈（随后脚本立即退出，零常驻进程）
{
  echo "=== WatchZero v2.2 Boot $(date '+%Y-%m-%d %H:%M:%S') ==="
  echo "model=$(getprop ro.product.model)"
  echo "profile=${PROFILE}"
  echo "boot_completed_uptime_sec=${BOOT_UPTIME}"
  echo "zygote_ns=$(getprop ro.boottime.zygote)"
  echo "surfaceflinger_ns=$(getprop ro.boottime.surfaceflinger)"
  echo "nobootanim=$(getprop debug.sf.nobootanimation)"
  echo "usap_prop=$(getprop persist.sys.usap_pool_enabled)"
  for p in /sys/devices/system/cpu/cpufreq/policy*; do
    [ -d "$p" ] || continue
    pn="$(basename "$p")"
    [ -r "$p/scaling_governor" ] && echo "${pn}_gov=$(cat "$p/scaling_governor" 2>/dev/null)"
    [ -r "$p/scaling_max_freq" ] && echo "${pn}_max=$(cat "$p/scaling_max_freq" 2>/dev/null)"
  done
  [ -r /sys/kernel/ems/emstune/sched_boost ] && echo "sched_boost=$(cat /sys/kernel/ems/emstune/sched_boost 2>/dev/null)"
  [ -r "$MIF_DIR/exynos_data/debug_scaling_devfreq_min" ] && echo "mif_min=$(cat "$MIF_DIR/exynos_data/debug_scaling_devfreq_min" 2>/dev/null)"
  echo "top_app_uclamp_min=$(read_uclamp top-app min)"
  echo "fg_uclamp_min=$(read_uclamp foreground min)"
  echo "bg_uclamp_max=$(read_uclamp background max)"
  echo "sysbg_uclamp_max=$(read_uclamp system-background max)"
  [ -r /proc/sys/vm/dirty_bytes ] && echo "dirty_bytes=$(cat /proc/sys/vm/dirty_bytes 2>/dev/null)"
  [ -r /proc/sys/vm/dirty_writeback_centisecs ] && echo "dirty_writeback_centisecs=$(cat /proc/sys/vm/dirty_writeback_centisecs 2>/dev/null)"
  [ -r /proc/sys/vm/stat_interval ] && echo "stat_interval=$(cat /proc/sys/vm/stat_interval 2>/dev/null)"
} > "$LOG_FILE"
