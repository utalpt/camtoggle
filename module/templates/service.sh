#!/system/bin/sh
MODDIR=${0%/*}; MODDIR=$(cd "$MODDIR" && pwd)
. $MODDIR/common.sh
ct_bootcheck &
until [ "$(getprop sys.boot_completed)" = 1 ]; do sleep 2; done
# disabled / removed in the root manager while ON -> back to stock without a reboot
( while true; do
    if [ "$(state $MODDIR)" = on ] && ! usable $MODDIR; then
      P=$(find_pids); umount_mod $MODDIR; restart "$P"; label $MODDIR "⚪ OFF"; log "disabled in the root manager -> OFF"
    fi
    sleep 5
  done ) &
