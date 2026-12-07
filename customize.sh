#!/system/bin/sh
# 安装时修正权限，兼容 Magisk / KernelSU / APatch
# 不用管理器的 set_perm（各家签名不同，Magisk 是 5 参数带 context），直接 chmod

SKIPUNZIP=0

ui() {
  command -v ui_print >/dev/null 2>&1 && ui_print "$1"
  return 0
}

ui "- SBP_NR_CA 状态 安装中"

chmod 0755 "$MODPATH/common.sh"   2>/dev/null
chmod 0755 "$MODPATH/service.sh"  2>/dev/null
chmod 0755 "$MODPATH/action.sh"   2>/dev/null
chmod 0755 "$MODPATH/uninstall.sh" 2>/dev/null
chmod 0755 "$MODPATH/customize.sh" 2>/dev/null
chmod 0644 "$MODPATH/module.prop"  2>/dev/null

ui "- 重启后生效，模块描述会显示当前状态"
ui "- 仅对 MTK 机型有效，骁龙机型显示「无AT通道」"
