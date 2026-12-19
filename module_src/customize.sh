#!/system/bin/sh
SKIPUNZIP=0

EXPECTED_UP_SHA="cafa6da9087834fcb9830ca5976be8f7a4a0455a1b5c6144158df63dca59dd81"
BACKUP_FILE="/data/adb/gw7_up_param_stock_backup.bin"
MARKER="/data/adb/gw7_fastboot_flashed_up_param"

MODEL="$(getprop ro.product.model)"
BOOT_MODEL="$(getprop ro.boot.em.model)"
ui_print "****************************************"
ui_print " WatchZero（零界）v1.1 — by 雪糕 OVo"
ui_print "****************************************"
ui_print "- 设备型号: $MODEL ($BOOT_MODEL)"

# 0. 老版本 gw7_fastboot_smooth 无痛迁移（保留已有 up_param 原厂备份与标记）
if [ -d "/data/adb/modules/gw7_fastboot_smooth" ]; then
  touch "/data/adb/modules/gw7_fastboot_smooth/remove" 2>/dev/null
  ui_print "- [Migration] 已标记移除旧版模块 gw7_fastboot_smooth，重启后生效"
fi
rm -f /data/adb/post-fs-data.d/00_gw7_antibrick.sh /data/adb/.gw7_boot_fail_count 2>/dev/null

# 1. SM-L300 专属：自动检查并应用无警告 up_param（若此前已刷入或无 payload 则跳过，非 SM-L300 自动跳过防砖）
IMG="$MODPATH/payload/up_param_nowarn_logo.bin"
case "$MODEL $BOOT_MODEL" in
  *SM-L300*)
    UP_DEV=""
    for p in /dev/block/by-name/up_param /dev/block/by-name/UP_PARAM /dev/block/platform/*/by-name/up_param /dev/block/platform/*/by-name/UP_PARAM; do
      if [ -e "$p" ]; then
        UP_DEV="$p"
        break
      fi
    done
    if [ -n "$UP_DEV" ] && [ -f "$IMG" ]; then
      CUR_SHA="$(dd if="$UP_DEV" bs=4096 count=245 2>/dev/null | sha256sum | awk '{print $1}')"
      if [ "$CUR_SHA" = "$EXPECTED_UP_SHA" ]; then
        ui_print "- [up_param] 已是纯净无警告 SAMSUNG Logo 版，跳过写入"
      else
        if [ ! -f "$BACKUP_FILE" ]; then
          ui_print "- [up_param] 备份原厂分区至 $BACKUP_FILE ..."
          dd if="$UP_DEV" of="$BACKUP_FILE" bs=4096 2>/dev/null || abort "! 备份 up_param 失败"
          sync
        fi
        ui_print "- [up_param] 写入纯净无警告镜像..."
        dd if=/dev/zero of="$UP_DEV" bs=4096 count=246 conv=fsync 2>/dev/null
        dd if="$IMG" of="$UP_DEV" bs=4096 conv=fsync 2>/dev/null || abort "! 写入 up_param 失败"
        sync
        NEW_SHA="$(dd if="$UP_DEV" bs=4096 count=245 2>/dev/null | sha256sum | awk '{print $1}')"
        if [ "$NEW_SHA" != "$EXPECTED_UP_SHA" ]; then
          dd if="$BACKUP_FILE" of="$UP_DEV" bs=4096 conv=fsync 2>/dev/null
          sync
          abort "! up_param 校验失败，已自动回滚原厂"
        fi
        touch "$MARKER"
        ui_print "- [up_param] 写入并校验通过!"
      fi
    elif [ ! -f "$IMG" ]; then
      ui_print "- [up_param] 当前包未附带 payload 镜像，跳过写入"
    fi
    ;;
  *)
    ui_print "- 非 SM-L300 机型：跳过 up_param 写入，仅启用通用开机与流畅优化"
    ;;
esac
rm -rf "$MODPATH/payload"

# 2. 对核心系统与手表 UI 包执行一次 speed-profile ART 预编译（显著缩短开机与滑动卡顿）
ui_print "- 预编译核心系统 UI 包 (speed-profile)..."
for pkg in com.android.systemui com.samsung.android.wearable.sysui com.google.android.wearable.sysui com.samsung.android.watch.home com.samsung.android.wear.shealth com.google.android.wearable.app; do
  if pm path "$pkg" >/dev/null 2>&1; then
    ui_print "  * 编译 $pkg"
    cmd package compile -m speed-profile -f "$pkg" >/dev/null 2>&1
  fi
done

# 异步触发其余应用后台优化（不阻塞安装完成）
(cmd package bg-dexopt-job >/dev/null 2>&1 &)

# 3. 安装无音量键防砖自救脚本到 /data/adb/post-fs-data.d/（先于全部模块执行，彻底防卡开机）
mkdir -p /data/adb/post-fs-data.d 2>/dev/null
if [ -f "$MODPATH/00_watchzero_antibrick.sh" ]; then
  cp -f "$MODPATH/00_watchzero_antibrick.sh" /data/adb/post-fs-data.d/00_watchzero_antibrick.sh
  chmod 0755 /data/adb/post-fs-data.d/00_watchzero_antibrick.sh
  echo "0" > /data/adb/.watchzero_boot_fail_count
  ui_print "- [Anti-Brick] 已部署三层无音量键防砖自救守护："
  ui_print "  * 开机见标连按 2 次下键（返回键）立即禁坏模块自救"
  ui_print "  * 卡开机强重启 2 次，第 3 次自动禁用全部第三方模块"
  ui_print "  * 卡开机超 110 秒未进桌面自动禁用全部第三方模块并重启"
fi

# 4. 赋予脚本可执行权限
set_perm_recursive "$MODPATH" 0 0 0755 0644
chmod 0755 "$MODPATH/post-fs-data.sh" "$MODPATH/service.sh" "$MODPATH/uninstall.sh" "$MODPATH/00_watchzero_antibrick.sh" 2>/dev/null

ui_print "- 安装完成！重启手表生效（日志：/data/adb/watchzero_boot.log 与 watchzero_antibrick.log）"
