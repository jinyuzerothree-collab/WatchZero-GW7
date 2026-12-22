#!/system/bin/sh
# WatchZero（零界）卸载脚本 v2.0：
# 无痕还原动画缩放；若曾写入过 up_param 则优先恢复原厂备份；清理配置、新旧守护脚本与日志。

settings put global window_animation_scale 1.0 2>/dev/null
settings put global transition_animation_scale 1.0 2>/dev/null
settings put global animator_duration_scale 1.0 2>/dev/null

MARKER_NEW="/data/adb/watchzero_flashed_up_param"
MARKER_OLD="/data/adb/gw7_fastboot_flashed_up_param"
BACKUP_NEW="/data/adb/watchzero_up_param_stock_backup.bin"
BACKUP_OLD="/data/adb/gw7_up_param_stock_backup.bin"

BACKUP_USE=""
if [ -f "$BACKUP_NEW" ]; then
  BACKUP_USE="$BACKUP_NEW"
elif [ -f "$BACKUP_OLD" ]; then
  BACKUP_USE="$BACKUP_OLD"
fi

if { [ -f "$MARKER_NEW" ] || [ -f "$MARKER_OLD" ]; } && [ -n "$BACKUP_USE" ]; then
  for p in /dev/block/by-name/up_param /dev/block/by-name/UP_PARAM /dev/block/platform/*/by-name/up_param /dev/block/platform/*/by-name/UP_PARAM; do
    if [ -e "$p" ]; then
      dd if="$BACKUP_USE" of="$p" bs=4096 conv=fsync 2>/dev/null
      sync
      break
    fi
  done
  rm -f "$MARKER_NEW" "$MARKER_OLD"
fi

rm -f /data/adb/watchzero.conf \
      /data/adb/watchzero_boot.log \
      /data/adb/watchzero_antibrick.log \
      /data/adb/.watchzero_boot_fail_count \
      /data/adb/post-fs-data.d/00_watchzero_antibrick.sh \
      /data/adb/gw7_fastboot.log \
      /data/adb/gw7_antibrick.log \
      /data/adb/.gw7_boot_fail_count \
      /data/adb/post-fs-data.d/00_gw7_antibrick.sh
