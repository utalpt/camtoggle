#!/system/bin/sh
# packs stay in /data/adb/camtoggle/packs (reinstalling the manager brings them back). Nothing is mounted after this reboot.
H=/data/adb/camtoggle
p=0; for m in $H/packs/*; do [ -f $m/.camtoggle ] && p=$((p+1)); done
n=0; for m in /data/adb/modules/*; do [ -f $m/.camtoggle ] && [ ! -f $m/remove ] && n=$((n+1)); done
[ $p = 0 ] && [ $n = 0 ] && rm -rf $H
rm -rf /data/local/tmp/ct-lib   # library copies for camera apps
