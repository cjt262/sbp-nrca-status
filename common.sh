#!/system/bin/sh
# SBP_NR_CA 状态 · 公共函数
# 被 service.sh 与 action.sh source 使用，避免两处逻辑漂移

case "$0" in
  */*) MODDIR=${0%/*} ;;
  *)   MODDIR=$(pwd) ;;
esac
[ -f "$MODDIR/common.sh" ] || MODDIR=/data/adb/modules/sbp-nrca-status
LOG="$MODDIR/run.log"
ST="$MODDIR/status.txt"
LOCK="$MODDIR/.lock"
TMO=1

# ---------- 日志（自动截断） ----------
log() {
  echo "$(date '+%m-%d %H:%M:%S') $*" >> "$LOG" 2>/dev/null
  n=$(wc -l < "$LOG" 2>/dev/null)
  [ "${n:-0}" -gt 200 ] && tail -100 "$LOG" > "$LOG.tmp" 2>/dev/null && mv "$LOG.tmp" "$LOG" 2>/dev/null
  n2=$(wc -l < "$ST" 2>/dev/null)
  [ "${n2:-0}" -gt 100 ] && tail -50 "$ST" > "$ST.tmp" 2>/dev/null && mv "$ST.tmp" "$ST" 2>/dev/null
  return 0
}

# ---------- 并发锁 ----------
lock() {
  i=0
  while ! mkdir "$LOCK" 2>/dev/null; do
    if [ -f "$LOCK/pid" ]; then
      p=$(cat "$LOCK/pid" 2>/dev/null)
      if [ -n "$p" ] && ! kill -0 "$p" 2>/dev/null; then
        rm -rf "$LOCK" 2>/dev/null
        continue
      fi
    fi
    sleep 1
    i=$((i + 1))
    [ "$i" -ge 5 ] && rm -rf "$LOCK" 2>/dev/null
    [ "$i" -ge 10 ] && return 1
  done
  echo $$ > "$LOCK/pid" 2>/dev/null
  return 0
}
unlock() { rm -rf "$LOCK" 2>/dev/null; return 0; }

# ---------- 环境探测：ok | no_tty ----------
probe_env() {
  [ -c /dev/ttyC0 ] || { echo "no_tty"; return; }
  echo "ok"
}

# ---------- 发一条 AT 并取回包 ----------
# 走 su -c，与手动执行读SBP.sh 完全同一条路径；
# 拿不到 su 时退回直接写节点
atq() {
  W=${2:-$TMO}
  CMD="printf '$1\r\n' > /dev/ttyC0; sleep $W; timeout $W cat /dev/ttyC0"
  OUT=$(su -c "$CMD" 2>/dev/null)
  if [ -z "$OUT" ]; then
    OUT=$( ( exec 2>/dev/null
             printf '%s\r\n' "$1" > /dev/ttyC0
             sleep "$W"
             timeout "$W" cat /dev/ttyC0
           ) 2>/dev/null )
  fi
  printf '%s' "$OUT" | tr -d '\r'
}

# ---------- 清残留 ----------
drain() {
  su -c 'timeout 1 cat /dev/ttyC0 > /dev/null 2>&1' 2>/dev/null
  sleep 1
}

# ---------- 诊断 ----------
diag() {
  echo "PATH=$PATH"
  echo "timeout=$(command -v timeout 2>/dev/null)"
  echo "cat=$(command -v cat 2>/dev/null)"
  echo "su=$(command -v su 2>/dev/null)"
  echo "uid=$(id -u) ctx=$(ls -Z /dev/ttyC0 2>/dev/null | awk '{print $1}')"
}

# ---------- 读 SBP_NR_CA ----------
read_sbp() {
  [ -c /dev/ttyC0 ] || { echo "no_tty"; return; }
  n=0
  while [ "$n" -lt 3 ]; do
    drain
    RAW=$(atq 'AT+ESBP=7,"SBP_NR_CA"')
    V=$(printf '%s\n' "$RAW" | grep -o '+ESBP: *[0-9]*' | head -1 | tr -dc '0-9')
    if [ -n "$V" ]; then
      echo "$V"
      return
    fi
    if printf '%s' "$RAW" | grep -q 'ERROR'; then
      echo "unsupported"
      return
    fi
    log "retry$n raw=[$(printf '%s' "$RAW" | tr '\n' '|')]"
    n=$((n + 1))
    sleep 1
  done
  echo "busy"
}

# ---------- 写 1 + 重建射频 ----------
write_one() {
  [ -c /dev/ttyC0 ] || return 1
  drain
  R=$(atq 'AT+ESBP=5,"SBP_NR_CA",1,1')
  printf '%s' "$R" | grep -q 'OK' || return 1
  sleep 1
  atq 'AT+EGMC=1,"NR_CAP_UPDATE"' 2 >/dev/null
  return 0
}

# ---------- 通话中？ ----------
in_call() {
  s=$( ( exec 2>/dev/null; timeout 2 dumpsys telephony.registry ) 2>/dev/null | grep -m1 -o 'mCallState=[12]' )
  [ -n "$s" ]
}

# ---------- 改写 module.prop ----------
set_desc() {
  TMP="$MODDIR/.module.prop.new"
  cp -f "$MODDIR/module.prop" "$MODDIR/.module.prop.bak" 2>/dev/null
  cat > "$TMP" <<EOF
id=sbp-nrca-status
name=SBP_NR_CA 状态
version=v1.13
versionCode=14
author=飞翔的企鹅
description=$1
EOF
  if [ -s "$TMP" ] && grep -q '^id=sbp-nrca-status' "$TMP"; then
    cat "$TMP" > "$MODDIR/module.prop"
    chmod 644 "$MODDIR/module.prop" 2>/dev/null
    chcon u:object_r:system_file:s0 "$MODDIR/module.prop" 2>/dev/null
  else
    log "set_desc FAILED"
    cp -f "$MODDIR/.module.prop.bak" "$MODDIR/module.prop" 2>/dev/null
  fi
  rm -f "$TMP" "$MODDIR/.module.prop.bak" 2>/dev/null
  return 0
}

# ---------- 确认写入 ----------
# 返回 0 = 已确认（有按键设备按音量下键；没有则倒计时后执行），1 = 取消/超时
wait_confirm() {
  SEC=${1:-15}
  if command -v getevent >/dev/null 2>&1; then
    echo ""
    echo "按【音量下键】确认写入，${SEC} 秒内不按则取消"
    if ( exec 2>/dev/null; timeout "$SEC" getevent -l ) 2>/dev/null | grep -m1 -q 'KEY_VOLUMEDOWN'; then
      echo "已确认"
      log "confirm by volume key"
      return 0
    fi
    echo "已取消，未做任何修改"
    log "cancel by volume key"
    return 1
  fi

  # 没有 getevent：倒计时执行，期间可在管理器里点停止中断
  echo ""
  echo "这台机器没有 getevent，改用倒计时确认"
  i=$SEC
  while [ "$i" -gt 0 ]; do
    echo "  ${i} 秒后写入 1，要取消就点管理器的停止按钮"
    sleep 1
    i=$((i - 1))
  done
  echo "倒计时结束，开始写入"
  log "confirm by countdown"
  return 0
}
# ---------- 文案（每种状态一条完整描述） ----------
desc_for() {
  case "$1" in
    1)
      echo "[OK SBP=1] 载波聚合开关正常，5G-A 可用"
      ;;
    0)
      echo "[!! SBP=0] 载波聚合已被禁用，5G-A 不可用，点击操作恢复"
      ;;
    busy)
      echo "[?? 通道忙] 基带 AT 通道无响应，多为开机未就绪，重启后再点"
      ;;
    unsupported)
      echo "[-- 不支持] 本机基带没有 SBP_NR_CA 参数，不需要这个模块"
      ;;
    no_tty)
      echo "[-- 无AT通道] 非 MTK 平台或节点不存在，本模块对本机无用"
      ;;
    *)
      echo "[?? 未知] 读取结果异常：$1"
      ;;
  esac
}
