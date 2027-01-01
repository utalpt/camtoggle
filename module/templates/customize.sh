ui_print "- $(sed -n 's/^name=//p' $MODPATH/module.prop) - camtoggle module (action button)"
OLD=/data/adb/modules/$MODID
S=off; [ -f $OLD/state ] && S=$(cat $OLD/state)
for m in /data/adb/modules/* /data/adb/camtoggle/packs/*; do
  [ -f $m/.camtoggle ] && [ "${m##*/}" != "$MODID" ] && [ "$(cat $m/state 2>/dev/null)" = on ] && S=off
done
echo $S > $MODPATH/state
O=$(cat $MODPATH/orig_id 2>/dev/null)
if [ -n "$O" ] && [ "$O" != "$MODID" ] && [ -d /data/adb/modules/$O ] && [ ! -f /data/adb/modules/$O/disable ]; then
  touch /data/adb/modules/$O/disable; ui_print "- Disabled the original module '$O' (it mounts the same files at boot)"
fi
[ -d /data/adb/camtoggle/packs/$MODID ] && ui_print "! A manager pack with the same id exists - remove one of them in the camtoggle manager"
NEW=$(. $MODPATH/common.sh 2>/dev/null; new_list $MODPATH)   # files this ROM does not have but the mod needs (NoMount)
for f in $(cd $MODPATH/files && find . -type f | sed 's|^\.||'); do
  [ -f "$f" ] && continue
  case "$NEW" in *"$f|"*) ui_print "+ $f is new to this ROM: added while this is ON (needs the NoMount module, KernelSU / APatch)";;
    *) ui_print "! $f does not exist on this ROM - it will be skipped";; esac
done
set_perm_recursive $MODPATH 0 0 0755 0644
# hot install (KernelSU's ksud): the action button works at once, no reboot. Boot mount starts after the next reboot.
if [ "$KSU_HAS_HOT_INSTALL" = true ] || [ "$MOUNTIFY_HAS_HOT_INSTALL" = true ]; then
  export MODULE_HOT_INSTALL_REQUEST=true; ui_print "- hot install: ready now, no reboot needed"
fi
ui_print "- Tap the action button (KernelSU / Magisk 28+) to switch ON / OFF"
[ -d /data/adb/modules/camtoggle-manager ] && ui_print "- camtoggle manager found: also controlled from its WebUI"
