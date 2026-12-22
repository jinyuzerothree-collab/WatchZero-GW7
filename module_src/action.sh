#!/system/bin/sh
# WatchZero（零界）管理器卡片「操作」一键循环切换调度模式（免重刷）
# 作者：雪糕 OVo

MODDIR="${0%/*}"
CONF_FILE="/data/adb/watchzero.conf"

PROFILE="hybrid"
if [ -r "$CONF_FILE" ]; then
  . "$CONF_FILE" 2>/dev/null
fi

case "$PROFILE" in
  hybrid) NEXT="powersave"; LABEL="纯省电模式（大核限峰+严控后台）" ;;
  powersave) NEXT="performance"; LABEL="性能流畅模式（前台跟手+USAP）" ;;
  *) NEXT="hybrid"; LABEL="混合模式（先性能开机 -> 日常省电）" ;;
esac

echo "========================================"
echo " WatchZero（零界）v2.0 — 调度切换"
echo "========================================"
echo "- 原模式: $PROFILE"
echo "- 新模式: $NEXT"
echo "- 说明: $LABEL"

sh "$MODDIR/apply_profile.sh" "$NEXT" live
echo "- 日常调度与 VM 参数已立即生效（零后台常驻）！"
echo "- 注：开机策略与 USAP 开关将于下次重启后生效。"
echo "========================================"
