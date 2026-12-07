#!/system/bin/sh
# SBP_NR_CA 状态 · 开机自检
# 只读一次，把结果写进 module.prop 的 description

case "$0" in
  */*) MODDIR=${0%/*} ;;
  *)   MODDIR=$(pwd) ;;
esac
[ -f "$MODDIR/common.sh" ] || MODDIR=/data/adb/modules/sbp-nrca-status
. "$MODDIR/common.sh"

log "service start"

# ---------- 等开机完成（最多 5 分钟） ----------
i=0
while [ "$(getprop sys.boot_completed)" != "1" ] && [ $i -lt 150 ]; do
  sleep 2
  i=$((i + 1))
done

if [ "$(getprop sys.boot_completed)" != "1" ]; then
  log "boot not completed after 300s, skip"
  set_desc "[!! 未开机] 开机 5 分钟仍未完成，稍后重启再试"
  exit 0
fi

# 开机完成后再等一会，让 modem 完成注册与能力上报
sleep 25

# ---------- 加锁 ----------
lock || { log "lock timeout, skip"; exit 0; }

ENV=$(probe_env)
if [ "$ENV" != "ok" ]; then
  set_desc "$(desc_for "$ENV")"
  echo "$(date '+%m-%d %H:%M') $ENV" >> "$ST"
  log "service env=$ENV"
  unlock
  exit 0
fi

SBP=$(read_sbp)

# 开机早期通道可能未就绪，busy 时每 30 秒重试，最多 5 次
k=0
while [ "$SBP" = "busy" ] && [ "$k" -lt 5 ]; do
  log "boot busy, retry in 30s ($k)"
  sleep 30
  SBP=$(read_sbp)
  k=$((k + 1))
done

set_desc "$(desc_for "$SBP")"
echo "$(date '+%m-%d %H:%M') boot=$SBP" >> "$ST"
log "service sbp=$SBP"

unlock
exit 0
