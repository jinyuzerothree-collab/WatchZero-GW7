#!/system/bin/sh
# WatchZero（零界）统一调度执行引擎 v2.2
# 作者：雪糕 OVo
#
# 用法：sh apply_profile.sh <hybrid|powersave|performance|stock> [boot|live]
# 全部操作为一次性内核参数写入，无任何后台常驻进程。

MODDIR="${0%/*}"
CONF_FILE="/data/adb/watchzero.conf"
ORIG_DIR="/dev/.watchzero_orig"
MIF_DIR="/sys/devices/platform/17000010.devfreq_mif/devfreq/17000010.devfreq_mif"
SYS_PROP="$MODDIR/system.prop"

MODE="$1"
REASON="${2:-live}"

case "$MODE" in
  hybrid|powersave|performance|stock) ;;
  *) MODE="hybrid" ;;
esac

# 1. 持久化用户选择
echo "PROFILE=$MODE" > "$CONF_FILE" 2>/dev/null

# 2. 同步 system.prop 中的 USAP 开关（重启生效；hybrid/performance 开启防冷启动卡顿，powersave 关闭，stock 注释保留原厂）
if [ -f "$SYS_PROP" ]; then
  if [ "$MODE" = "stock" ]; then
    if grep -qE '^#?[[:space:]]*persist\.sys\.usap_pool_enabled=' "$SYS_PROP" 2>/dev/null; then
      sed -i 's/^#\{0,1\}[[:space:]]*persist\.sys\.usap_pool_enabled=.*/# persist.sys.usap_pool_enabled=false/' "$SYS_PROP" 2>/dev/null
    fi
  else
    if [ "$MODE" = "powersave" ]; then
      USAP_VAL="false"
    else
      USAP_VAL="true"
    fi
    if grep -qE '^#?[[:space:]]*persist\.sys\.usap_pool_enabled=' "$SYS_PROP" 2>/dev/null; then
      sed -i "s/^#\{0,1\}[[:space:]]*persist\.sys\.usap_pool_enabled=.*/persist.sys.usap_pool_enabled=${USAP_VAL}/" "$SYS_PROP" 2>/dev/null
    else
      printf '\npersist.sys.usap_pool_enabled=%s\n' "$USAP_VAL" >> "$SYS_PROP" 2>/dev/null
    fi
  fi
fi

# boot 阶段为原厂调度时直接退出，零干预任何参数
if [ "$MODE" = "stock" ] && [ "$REASON" = "boot" ]; then
  rm -rf "$ORIG_DIR"
  exit 0
fi

# 跨平台 uclamp 设置助手（兼容 Exynos EMS taskgroup 与通用 cpuctl）
set_uclamp() {
  _grp="$1"
  _kind="$2" # min | max
  _val="$3"
  _ems="/sys/kernel/ems/taskgroup/${_grp}/uclamp_${_kind}"
  _ctl="/dev/cpuctl/${_grp}/cpu.uclamp.${_kind}"
  [ -w "$_ems" ] && echo "$_val" > "$_ems" 2>/dev/null
  [ -w "$_ctl" ] && echo "$_val" > "$_ctl" 2>/dev/null
}

# 从可用频率表中选择 <= max * pct / 100 的最高能效档位（纯整数运算）
pick_capped_freq() {
  _policy="$1"
  _max_khz="$2"
  _pct="$3"
  _cap=$(( _max_khz * _pct / 100 ))
  _best=""
  if [ -r "$_policy/scaling_available_frequencies" ]; then
    for _f in $(cat "$_policy/scaling_available_frequencies" 2>/dev/null); do
      case "$_f" in
        ''|*[!0-9]*) continue ;;
      esac
      if [ "$_f" -le "$_cap" ]; then
        if [ -z "$_best" ] || [ "$_f" -gt "$_best" ]; then
          _best="$_f"
        fi
      fi
    done
  fi
  echo "$_best"
}

# 3. 恢复所有 CPU 集群原厂调速器与最低频（零待机跑满）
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
  [ -w "$p/scaling_governor" ] && echo "$orig_gov" > "$p/scaling_governor" 2>/dev/null

  if [ -r "$ORIG_DIR/${name}.min" ] && [ -w "$p/scaling_min_freq" ]; then
    cat "$ORIG_DIR/${name}.min" > "$p/scaling_min_freq" 2>/dev/null
  fi

  # 若非 EMS 内核使用 schedutil，则按模式调整升降频速率
  if [ -d "$p/schedutil" ]; then
    if [ "$MODE" = "performance" ]; then
      [ -w "$p/schedutil/up_rate_limit_us" ] && echo 500 > "$p/schedutil/up_rate_limit_us" 2>/dev/null
      [ -w "$p/schedutil/down_rate_limit_us" ] && echo 2000 > "$p/schedutil/down_rate_limit_us" 2>/dev/null
    else
      [ -w "$p/schedutil/up_rate_limit_us" ] && echo 2000 > "$p/schedutil/up_rate_limit_us" 2>/dev/null
      [ -w "$p/schedutil/down_rate_limit_us" ] && echo 1000 > "$p/schedutil/down_rate_limit_us" 2>/dev/null
    fi
  fi

  # 最高频策略：纯省电对大核 (>= 1.55GHz) 温和限峰至 <= 82% 能效甜点档；其余恢复全速上限
  if [ -r "$p/cpuinfo_max_freq" ] && [ -w "$p/scaling_max_freq" ]; then
    hw_max="$(cat "$p/cpuinfo_max_freq" 2>/dev/null)"
    case "$hw_max" in
      ''|*[!0-9]*) hw_max=0 ;;
    esac
    if [ "$MODE" = "powersave" ] && [ "$hw_max" -ge 1550000 ]; then
      cap_f="$(pick_capped_freq "$p" "$hw_max" 82)"
      if [ -n "$cap_f" ]; then
        echo "$cap_f" > "$p/scaling_max_freq" 2>/dev/null
      fi
    elif [ "$hw_max" -gt 0 ]; then
      echo "$hw_max" > "$p/scaling_max_freq" 2>/dev/null
    fi
  fi
done

# 4. 恢复 Exynos EMS sched_boost 与内存总线 MIF 最低频
[ -w /sys/kernel/ems/emstune/sched_boost ] && echo 0 > /sys/kernel/ems/emstune/sched_boost 2>/dev/null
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

# 5. 按档位应用 uclamp / I/O 预读 / VM 调优（四档均保持 system-background=max 与原厂安全 dirty_wb/exp，防止 2GB 内存 kswapd 卡死）
case "$MODE" in
  hybrid)
    set_uclamp top-app min 8
    set_uclamp foreground min 0
    set_uclamp background max max
    set_uclamp system-background max max
    RA_KB=256
    VFS_PRESS=80
    DIRTY_BG=16777216
    DIRTY_MAX=67108864
    DIRTY_WB=500
    DIRTY_EXP=200
    STAT_INT=10
    ;;
  powersave)
    set_uclamp top-app min 1
    set_uclamp foreground min 0
    set_uclamp background max 60
    set_uclamp system-background max max
    RA_KB=128
    VFS_PRESS=100
    DIRTY_BG=26214400
    DIRTY_MAX=104857600
    DIRTY_WB=500
    DIRTY_EXP=200
    STAT_INT=15
    ;;
  performance)
    set_uclamp top-app min 15
    set_uclamp foreground min 5
    set_uclamp background max max
    set_uclamp system-background max max
    RA_KB=256
    VFS_PRESS=60
    DIRTY_BG=16777216
    DIRTY_MAX=67108864
    DIRTY_WB=500
    DIRTY_EXP=200
    STAT_INT=10
    ;;
  stock)
    set_uclamp top-app min 1
    set_uclamp foreground min 0
    set_uclamp background max max
    set_uclamp system-background max max
    RA_KB=128
    VFS_PRESS=100
    DIRTY_BG=26214400
    DIRTY_MAX=104857600
    DIRTY_WB=500
    DIRTY_EXP=200
    STAT_INT=1
    ;;
esac

for q in /sys/block/mmcblk0/queue /sys/block/sda/queue /sys/block/dm-*/queue; do
  [ -d "$q" ] || continue
  [ -w "$q/read_ahead_kb" ] && echo "$RA_KB" > "$q/read_ahead_kb" 2>/dev/null
done

[ -w /proc/sys/vm/page-cluster ] && echo 0 > /proc/sys/vm/page-cluster 2>/dev/null
[ -w /proc/sys/vm/vfs_cache_pressure ] && echo "$VFS_PRESS" > /proc/sys/vm/vfs_cache_pressure 2>/dev/null
[ -w /proc/sys/vm/dirty_background_bytes ] && echo "$DIRTY_BG" > /proc/sys/vm/dirty_background_bytes 2>/dev/null
[ -w /proc/sys/vm/dirty_bytes ] && echo "$DIRTY_MAX" > /proc/sys/vm/dirty_bytes 2>/dev/null
[ -w /proc/sys/vm/dirty_writeback_centisecs ] && echo "$DIRTY_WB" > /proc/sys/vm/dirty_writeback_centisecs 2>/dev/null
[ -w /proc/sys/vm/dirty_expire_centisecs ] && echo "$DIRTY_EXP" > /proc/sys/vm/dirty_expire_centisecs 2>/dev/null
[ -w /proc/sys/vm/stat_interval ] && echo "$STAT_INT" > /proc/sys/vm/stat_interval 2>/dev/null
[ -w /proc/sys/kernel/sched_schedstats ] && echo 0 > /proc/sys/kernel/sched_schedstats 2>/dev/null

[ "$REASON" = "boot" ] && rm -rf "$ORIG_DIR"
exit 0
