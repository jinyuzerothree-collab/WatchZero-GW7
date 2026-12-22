#!/system/bin/sh
# WatchZero（零界）开机早期提速 v2.1（同步执行，严禁 sleep，全程 <20ms）
# 根据 /data/adb/watchzero.conf 选择开机策略：
#   - hybrid（默认）/ performance：开机期 CPU + EMS + MIF + I/O 全速拉满，进桌面后由 service.sh 自动回落
#   - powersave：不拉满 CPU/MIF，仅应用零开销基础项
#   - stock：原厂调度，立即退出，不修改任何参数

CONF_FILE="/data/adb/watchzero.conf"
ORIG_DIR="/dev/.watchzero_orig"
PROFILE="hybrid"
if [ -r "$CONF_FILE" ]; then
  . "$CONF_FILE" 2>/dev/null
fi
case "$PROFILE" in
  hybrid|powersave|performance|stock) ;;
  *) PROFILE="hybrid" ;;
esac

# 原厂调度：完全不介入任何调度/I/O/VM 参数
if [ "$PROFILE" = "stock" ]; then
  exit 0
fi

# 公共零开销项（三种模式均适用，无额外耗电）
for q in /sys/block/mmcblk0/queue /sys/block/sda/queue /sys/block/dm-*/queue; do
  [ -d "$q" ] || continue
  [ -w "$q/iostats" ] && echo 0 > "$q/iostats" 2>/dev/null
  [ -w "$q/add_random" ] && echo 0 > "$q/add_random" 2>/dev/null
done
[ -w /proc/sys/vm/page-cluster ] && echo 0 > /proc/sys/vm/page-cluster 2>/dev/null

# 纯省电模式不执行开机满频冲刺
if [ "$PROFILE" = "powersave" ]; then
  exit 0
fi

mkdir -p "$ORIG_DIR"

# 1. 保存并临时拉满所有 CPU policy 频率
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

# 2. Exynos 专属：开启 EMS sched_boost 并将内存总线 MIF 临时锁至最高频
if [ -w /sys/kernel/ems/emstune/sched_boost ]; then
  echo 1 > /sys/kernel/ems/emstune/sched_boost 2>/dev/null
fi
MIF_DIR="/sys/devices/platform/17000010.devfreq_mif/devfreq/17000010.devfreq_mif"
if [ -w "$MIF_DIR/exynos_data/debug_scaling_devfreq_min" ] && [ -r "$MIF_DIR/max_freq" ]; then
  cat "$MIF_DIR/exynos_data/debug_scaling_devfreq_min" > "$ORIG_DIR/mif.min" 2>/dev/null
  cat "$MIF_DIR/max_freq" > "$MIF_DIR/exynos_data/debug_scaling_devfreq_min" 2>/dev/null
fi

# 3. 临时拉高闪存与 dm 设备顺序预读（加速 apex/system/odex 读取）
for q in /sys/block/mmcblk0/queue /sys/block/sda/queue /sys/block/dm-*/queue; do
  [ -d "$q" ] || continue
  [ -w "$q/read_ahead_kb" ] && echo 1024 > "$q/read_ahead_kb" 2>/dev/null
done
