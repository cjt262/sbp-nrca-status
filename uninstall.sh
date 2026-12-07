#!/system/bin/sh
# 卸载时清理运行记录（模块目录本身由管理器删除）
MODDIR=/data/adb/modules/sbp-nrca-status
rm -f "$MODDIR/run.log" "$MODDIR/status.txt" 2>/dev/null
rm -rf "$MODDIR/.lock" 2>/dev/null
