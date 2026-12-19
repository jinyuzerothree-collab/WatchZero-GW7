#!/system/bin/sh
# WatchZero（零界）卸载脚本：
# 卸载时无痕还原动画缩放；若本模块曾写入过 up_param 则一并恢复原厂备份；并清理新旧守护脚本与日志。

settings put global window_animation_scale 1.0 2>/dev/null
settings put global transition_animation_scale 1.0 2>/dev/null
settings put global animator_duration_scale 1.0 2>/dev/null

MARKER="/data/adb/gw7_fastboot_flashed_up_param"
BACKUP_FILE="/data/adb/gw7_up_param_stock_backup.bin"
if [ -f "$MARKER" ] && [ -f "$BACKUP_FILE" ]; then
  for p in /dev/block/by-name/up_param /dev/block/by-name/UP_PARAM /dev/block/platform/*/by-name/up_param /dev/block/platform/*/by-name/UP_PARAM; do
    if [ -e "$p" ]; then
      dd if="$BACKUP_FILE" of="$p" bs=4096 conv=fsync 2>/dev/null
      sync
      break
    fi
  done
  rm -f "$MARKER"
fi

rm -f /data/adb/watchzero_boot.log \
      /data/adb/watchzero_antibrick.log \
      /data/adb/.watchzero_boot_fail_count \
      /data/adb/post-fs-data.d/00_watchzero_antibrick.sh \
      /data/adb/gw7_fastboot.log \
      /data/adb/gw7_antibrick.log \
      /data/adb/.gw7_boot_fail_count \
      /data/adb/post-fs-data.d/00_gw7_antibrick.sh
