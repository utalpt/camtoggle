#!/system/bin/sh
# Run script for KernelSU's native hot install (an update goes live without a reboot). ksud gives it 30 s:
# start the live part detached and return at once.
MODDIR=${0%/*}
if command -v setsid >/dev/null 2>&1; then setsid sh "$MODDIR/service.sh" hot >/dev/null 2>&1 &
else sh "$MODDIR/service.sh" hot >/dev/null 2>&1 & fi
# the root manager's install screen has no close button after a hot install: close it like the Action window
# (Settings -> Action button -> close the window). Only when the root manager is still in front.
( CT_HOME=/data/adb/camtoggle; . "$MODDIR/common.sh"; ct_autoclose 3 ) </dev/null >/dev/null 2>&1
exit 0
