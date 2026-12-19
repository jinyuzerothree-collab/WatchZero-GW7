#!/system/bin/sh
# WatchZero（零界）开机早期提速（同步执行，严禁 sleep，全程 <20ms）：
# 临时将 Exynos W1000 CPU、内存总线 MIF、EMS 调度与块设备预读拉满，由 service.sh 在 boot_completed 后全部自动恢复。

ORIG_DIR="/dev/.watchzero_orig"
mkdir -p "$ORIG_DIR"

# 1. 保存并临时拉满所有 CPU policy 频率（1xA78 1.6GHz + 4xA55 1.5GHz）
for p in /sys/devices/system/cpu/cpufreq/policy*; do
  [ -d "$p" ] || continue
  name="$(basename "$p")"
  if [ -r "$p/scaling_governor" ]; then
    cat "$p/scaling_governor" > "$ORIG_DIR/${name}.gov" 2>/dev/null
  fi
  if [ -r "$p/scaling_min_freq" ]; then
    cat "$p/scaling_min_freq" > "$ORIG_DIR/${name}.min" 2>/dev/null
  fi
  if [ -w "$p/scaling_governor" ] && grep -qw "performance" "$p/scaling_available_governors" 2>/dev/null; then
    echo "performance" > "$p/scaling_governor" 2>/dev/null
  elif [ -r "$p/scaling_max_freq" ] && [ -w "$p/scaling_min_freq" ]; then
    cat "$p/scaling_max_freq" > "$p/scaling_min_freq" 2>/dev/null
  fi
done

# 2. Exynos W1000 专属：开启 EMS sched_boost 并将内存总线 MIF 临时锁定至最高频（2.73GHz）
if [ -w /sys/kernel/ems/emstune/sched_boost ]; then
  echo 1 > /sys/kernel/ems/emstune/sched_boost 2>/dev/null
fi
MIF_DIR="/sys/devices/platform/17000010.devfreq_mif/devfreq/17000010.devfreq_mif"
if [ -w "$MIF_DIR/exynos_data/debug_scaling_devfreq_min" ] && [ -r "$MIF_DIR/max_freq" ]; then
  cat "$MIF_DIR/exynos_data/debug_scaling_devfreq_min" > "$ORIG_DIR/mif.min" 2>/dev/null
  cat "$MIF_DIR/max_freq" > "$MIF_DIR/exynos_data/debug_scaling_devfreq_min" 2>/dev/null
fi

# 3. 临时拉高闪存与 dm 设备顺序预读（加速 apex/system/odex 读取），关闭无用统计开销
for q in /sys/block/mmcblk0/queue /sys/block/sda/queue /sys/block/dm-*/queue; do
  [ -d "$q" ] || continue
  [ -w "$q/read_ahead_kb" ] && echo 1024 > "$q/read_ahead_kb" 2>/dev/null
  [ -w "$q/iostats" ] && echo 0 > "$q/iostats" 2>/dev/null
  [ -w "$q/add_random" ] && echo 0 > "$q/add_random" 2>/dev/null
done

# 4. 确保 ZRAM page-cluster 为 0，避免开机高内存阶段换页卡顿
[ -w /proc/sys/vm/page-cluster ] && echo 0 > /proc/sys/vm/page-cluster 2>/dev/null
