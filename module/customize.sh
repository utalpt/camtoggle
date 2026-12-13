ui_print "- camtoggle // mod manager"
H=/data/adb/camtoggle
mkdir -p $H/packs $H/overlays
cp -f $MODPATH/module.prop $H/manager.prop   # spare copy: service.sh restores it if module.prop is ever lost
new=$(sed -n 's/^CT_ENGINE_VER=//p' $MODPATH/common.sh | head -1)
old=$(sed -n 's/^CT_ENGINE_VER=//p' $H/common.sh 2>/dev/null | head -1)
if [ "${old:-0}" -le "$new" ]; then cp -f $MODPATH/common.sh $H/common.sh; ui_print "- engine v$new installed in $H"; fi
n=0; for m in /data/adb/modules/*; do [ -f $m/.camtoggle ] && n=$((n+1)); done
p=0; for m in $H/packs/*; do [ -f $m/.camtoggle ] && p=$((p+1)); done
ui_print "- found $n camtoggle module(s) and $p imported mod(s)"
set_perm_recursive $MODPATH 0 0 0755 0644
# KernelSU / Magisk app: install the tiles app now - only when it changed (reinstalling the same app can drop quick settings tiles)
CT_HOME=$H; . $MODPATH/common.sh 2>/dev/null   # tiles_need (CT_DELEGATED: this module's engine, not an older copy)
if [ "$(getprop sys.boot_completed)" = 1 ] && tiles_need $MODPATH; then
  cp -f $MODPATH/tiles.apk /data/local/tmp/ct-tiles.apk && chmod 644 /data/local/tmp/ct-tiles.apk
  pm install -r /data/local/tmp/ct-tiles.apk 2>/dev/null | grep -q Success && { ui_print "- quick settings tiles app installed"; md5sum $MODPATH/tiles.apk | cut -d' ' -f1 > $H/.tiles_sum; }
  rm -f /data/local/tmp/ct-tiles.apk
fi
# hot install: the manager is scripts + WebUI only (no partition files, sepolicy or props), so a first install or an
# update can go live at once when the root manager supports it (KernelSU's ksud, or mountify). Else: the usual reboot.
# hotinstall.sh starts what service.sh does at boot (tiles app, status loop). A disabled manager waits for the reboot.
L=/data/adb/modules/camtoggle-manager
if [ ! -e $L/disable ] && [ ! -e $L/remove ] && { [ "$KSU_HAS_HOT_INSTALL" = true ] || [ "$MOUNTIFY_HAS_HOT_INSTALL" = true ]; }; then
  export MODULE_HOT_INSTALL_REQUEST=true MODULE_HOT_RUN_SCRIPT=hotinstall.sh
  ui_print "- hot install: live now, no reboot needed"
else
  ui_print "- reboot to finish (this root manager has no hot install)"
fi
ui_print "- KernelSU / APatch: open the module's WebUI"
ui_print "- Magisk: WebUI via MMRL / WebUI X, or the action button"
ui_print "- Mods: import any mod zip from the WebUI (IMPORT tab)"
