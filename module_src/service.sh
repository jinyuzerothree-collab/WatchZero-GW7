#!/system/bin/sh
# WatchZero（零界）晚启动阶段异步执行：
# 等待系统就绪 -> 立即恢复原厂 CPU/MIF/EMS 节能策略（零待机耗电）-> 应用 W1000 日常流畅参数 -> 记录耗时后退出。

MODDIR="${0%/*}"
SELF_ID="watchzero_gw7"
ORIG_DIR="/dev/.watchzero_orig"
LOG_FILE="/data/adb/watchzero_boot.log"
RESCUE_LOG="/data/adb/watchzero_antibrick.log"
COUNT_FILE="/data/adb/.watchzero_boot_fail_count"
MIF_DIR="/sys/devices/platform/17000010.devfreq_mif/devfreq/17000010.devfreq_mif"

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
    # 110 秒仍未进桌面，判定为坏模块卡开机 -> 自动禁用全部第三方模块并重启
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

# 给表盘与 SystemUI 首帧渲染留 5 秒满频缓冲
sleep 5

# 1. 恢复所有 CPU 集群原厂调速器与最低频（Exynos W1000 优先回落至原厂 energy_aware）
for p in /sys/devices/system/cpu/cpufreq/policy*; do
  [ -d "$p" ] || continue
  name="$(basename "$p")"
  if grep -qw "energy_aware" "$p/scaling_available_governors" 2>/dev/null; then
    orig_gov="energy_aware"
  else
    orig_gov="schedutil"
  fi
  if [ -r "$ORIG_DIR/${name}.gov" ]; then
    g="$(cat "$ORIG_DIR/${name}.gov" 2>/dev/null)"
    [ -n "$g" ] && [ "$g" != "performance" ] && orig_gov="$g"
  fi
  if [ -w "$p/scaling_governor" ]; then
    echo "$orig_gov" > "$p/scaling_governor" 2>/dev/null
  fi
  if [ -r "$ORIG_DIR/${name}.min" ] && [ -w "$p/scaling_min_freq" ]; then
    cat "$ORIG_DIR/${name}.min" > "$p/scaling_min_freq" 2>/dev/null
  fi
  # 若非 EMS 内核使用 schedutil，则同步微调升频响应
  if [ -d "$p/schedutil" ]; then
    [ -w "$p/schedutil/up_rate_limit_us" ] && echo 500 > "$p/schedutil/up_rate_limit_us" 2>/dev/null
    [ -w "$p/schedutil/down_rate_limit_us" ] && echo 2000 > "$p/schedutil/down_rate_limit_us" 2>/dev/null
  fi
done

# 2. 恢复 Exynos W1000 EMS sched_boost 与内存总线 MIF 最低频（零待机耗电）
if [ -w /sys/kernel/ems/emstune/sched_boost ]; then
  echo 0 > /sys/kernel/ems/emstune/sched_boost 2>/dev/null
fi
if [ -w "$MIF_DIR/exynos_data/debug_scaling_devfreq_min" ]; then
  orig_mif="421000"
  if [ -r "$MIF_DIR/min_freq" ]; then
    mf="$(cat "$MIF_DIR/min_freq" 2>/dev/null)"
    [ -n "$mf" ] && orig_mif="$mf"
  fi
  if [ -r "$ORIG_DIR/mif.min" ]; then
    m="$(cat "$ORIG_DIR/mif.min" 2>/dev/null)"
    max_m="$(cat "$MIF_DIR/max_freq" 2>/dev/null)"
    [ -n "$m" ] && [ "$m" != "$max_m" ] && orig_mif="$m"
  fi
  echo "$orig_mif" > "$MIF_DIR/exynos_data/debug_scaling_devfreq_min" 2>/dev/null
fi
rm -rf "$ORIG_DIR"

# 3. Exynos W1000 日常前台流畅度：适度抬高 top-app 最小算力下限（原厂 1 -> 12，仅前台交互生效，熄屏待机 0 耗电）
if [ -w /sys/kernel/ems/taskgroup/top-app/uclamp_min ]; then
  echo 12 > /sys/kernel/ems/taskgroup/top-app/uclamp_min 2>/dev/null
fi

# 4. 块设备预读回调到日常均衡值（256KB，兼顾随机小文件响应与内存占用）
for q in /sys/block/mmcblk0/queue /sys/block/sda/queue /sys/block/dm-*/queue; do
  [ -d "$q" ] || continue
  [ -w "$q/read_ahead_kb" ] && echo 256 > "$q/read_ahead_kb" 2>/dev/null
done

# 5. 日常流畅度 VM 参数（适配 W1000 原厂 dirty_*_bytes 机制，避免误覆盖为大比例脏页）
[ -w /proc/sys/vm/page-cluster ] && echo 0 > /proc/sys/vm/page-cluster 2>/dev/null
[ -w /proc/sys/vm/vfs_cache_pressure ] && echo 60 > /proc/sys/vm/vfs_cache_pressure 2>/dev/null
[ -w /proc/sys/vm/dirty_background_bytes ] && echo 16777216 > /proc/sys/vm/dirty_background_bytes 2>/dev/null
[ -w /proc/sys/vm/dirty_bytes ] && echo 67108864 > /proc/sys/vm/dirty_bytes 2>/dev/null
[ -w /proc/sys/vm/stat_interval ] && echo 10 > /proc/sys/vm/stat_interval 2>/dev/null
[ -w /proc/sys/kernel/sched_schedstats ] && echo 0 > /proc/sys/kernel/sched_schedstats 2>/dev/null

# 6. 首次安装后将全局过渡动画提速至 0.5x（不设为 0，确保 Wear M3 / Lottie 动效正常）
if [ ! -f "$MODDIR/.anim_applied" ]; then
  settings put global window_animation_scale 0.5 2>/dev/null
  settings put global transition_animation_scale 0.5 2>/dev/null
  settings put global animator_duration_scale 0.5 2>/dev/null
  touch "$MODDIR/.anim_applied"
fi

# 7. 记录本次开机耗时与恢复状态供对比核查（随后脚本立即退出，零常驻进程）
{
  echo "=== WatchZero Boot $(date '+%Y-%m-%d %H:%M:%S') ==="
  echo "boot_completed_uptime_sec=${BOOT_UPTIME}"
  echo "zygote_ns=$(getprop ro.boottime.zygote)"
  echo "surfaceflinger_ns=$(getprop ro.boottime.surfaceflinger)"
  echo "nobootanim=$(getprop debug.sf.nobootanimation)"
  for p in /sys/devices/system/cpu/cpufreq/policy*; do
    [ -r "$p/scaling_governor" ] && echo "$(basename "$p")_gov=$(cat "$p/scaling_governor")"
  done
  [ -r /sys/kernel/ems/emstune/sched_boost ] && echo "sched_boost=$(cat /sys/kernel/ems/emstune/sched_boost)"
  [ -r "$MIF_DIR/exynos_data/debug_scaling_devfreq_min" ] && echo "mif_min=$(cat "$MIF_DIR/exynos_data/debug_scaling_devfreq_min")"
  [ -r /sys/kernel/ems/taskgroup/top-app/uclamp_min ] && echo "top_app_uclamp_min=$(cat /sys/kernel/ems/taskgroup/top-app/uclamp_min)"
  [ -r /proc/sys/vm/dirty_bytes ] && echo "dirty_bytes=$(cat /proc/sys/vm/dirty_bytes)"
} > "$LOG_FILE"
