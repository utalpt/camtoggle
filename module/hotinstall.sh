#!/system/bin/sh
# Run script for KernelSU's native hot install (an update goes live without a reboot). ksud gives it 30 s:
# start the live part detached and return at once.
MODDIR=${0%/*}
if command -v setsid >/dev/null 2>&1; then setsid sh "$MODDIR/service.sh" hot >/dev/null 2>&1 &
else sh "$MODDIR/service.sh" hot >/dev/null 2>&1 & fi
exit 0
