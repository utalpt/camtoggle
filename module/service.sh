#!/system/bin/sh
MDIR=${0%/*}; MDIR=$(cd "$MDIR" && pwd)
. $MDIR/common.sh
grep -q '^name=' $MDIR/module.prop 2>/dev/null || { [ -s $CT_HOME/manager.prop ] && cp -f $CT_HOME/manager.prop $MDIR/module.prop; }
# "service.sh hot" = run by hotinstall.sh after an update applied without a reboot (KernelSU hot install)
if [ "$1" = hot ]; then
  for p in $(pgrep -f "$MDIR/service.sh" 2>/dev/null); do [ "$p" != $$ ] && kill $p 2>/dev/null; done   # the previous version's loop
  log "manager updated without a reboot (hot install)"
else
  ct_bootcheck &
  until [ "$(getprop sys.boot_completed)" = 1 ]; do sleep 2; done
  # sensor modes do not survive a reboot (debug prop): forget the last one and give maxRAWSizes back
  if [ -f $CT_HOME/sensor ] || [ -f $CT_HOME/sensor.raw ]; then
    rm -f $CT_HOME/sensor
    if [ -f $CT_HOME/sensor.raw ]; then o=$(cut -c2- $CT_HOME/sensor.raw)
      if [ -n "$o" ]; then $RP persist.vendor.camera.maxRAWSizes "$o"; else $RP --delete persist.vendor.camera.maxRAWSizes >/dev/null 2>&1; fi
      rm -f $CT_HOME/sensor.raw; fi
  fi
fi
# quick settings tiles app shipped in the module: updated when its version changes. A removed app stays removed
# (Settings → Tiles → Install brings it back); a first install is done by customize.sh.
if pm path com.camtoggle.tiles >/dev/null 2>&1 && tiles_need $MDIR; then
  sh $MDIR/ctm.sh tileapp >/dev/null 2>&1
fi
# keep the manager's description in sync (shown in the root manager's module list)
( while true; do
    mgr_status
    guard_sync   # apps without mods: a switch made by a module's own action, or a guard that died
    sleep 10
  done ) &
