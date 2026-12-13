#!/system/bin/sh
n=0; for m in /data/adb/modules/* /data/adb/camtoggle/packs/*; do [ -f $m/.camtoggle ] && [ ! -f $m/remove ] && n=$((n+1)); done
[ $n = 0 ] && [ ! -d /data/adb/modules/camtoggle-manager ] && rm -f /data/local/tmp/camtoggle.log /data/local/tmp/camtoggle.log.old
