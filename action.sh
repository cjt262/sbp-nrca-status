#!/system/bin/sh
# SBP_NR_CA 状态 · 操作按钮
# 每一步都打印进度，卡在哪一步一眼能看出来

case "$0" in
  */*) MODDIR=${0%/*} ;;
  *)   MODDIR=$(pwd) ;;
esac
[ -f "$MODDIR/common.sh" ] || MODDIR=/data/adb/modules/sbp-nrca-status
. "$MODDIR/common.sh"

log "action start"
echo "SBP_NR_CA 操作"
echo "---"

ENV=$(probe_env)
if [ "$ENV" != "ok" ]; then
  echo "环境检查失败：$ENV"
  diag
  set_desc "$(desc_for "$ENV")"
  log "action env=$ENV"
  exit 0
fi
echo "环境正常（AT 通道存在）"

echo "检查通话状态"
if in_call; then
  echo "正在通话，先挂断再点"
  set_desc "[!! 通话中] 通话期间不写入，挂断后再点"
  log "action: in call"
  exit 0
fi

echo "读取当前值"
SBP=$(read_sbp)
echo "SBP_NR_CA = $SBP"

if [ "$SBP" = "1" ]; then
  echo "已经是 1，不需要修改"
  set_desc "$(desc_for 1)"
  exit 0
fi

if [ "$SBP" != "0" ]; then
  echo "读到的不是 0（$SBP），不写入"
  echo "--- 诊断信息 ---"
  diag
  echo "--- 原始回包 ---"
  atq 'AT+ESBP=7,"SBP_NR_CA"'
  echo
  echo "----------------"
  set_desc "$(desc_for "$SBP")"
  log "action: value=$SBP, abort"
  exit 0
fi

if ! wait_confirm 15; then
  set_desc "[!! 未确认] 未按音量键，未做任何修改"
  log "action: user cancelled"
  exit 0
fi

if ! lock; then
  echo "另一个实例正在运行，稍后再试"
  set_desc "[?? 忙] 有一个实例正在运行，稍后再点"
  exit 0
fi

log "action: writing"
echo "写入 1 并重建射频"
if write_one; then
  A=$(read_sbp)
  echo "回读 SBP_NR_CA = $A"
  if [ "$A" = "1" ]; then
    echo "写入成功"
    set_desc "[OK 已写回] 已从 0 写回 1，过几秒看状态栏"
    echo "$(date '+%m-%d %H:%M') 0 -> 1" >> "$ST"
  else
    echo "写入后回读是 $A，建议重启再试"
    set_desc "[!! 回读 ${A}] 写入后回读不是 1，重启再试"
  fi
else
  echo "写入无应答，建议重启再试"
  set_desc "[!! 无应答] 写入没收到回包，重启再试"
fi

unlock

log "action done"
