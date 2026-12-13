#!/system/bin/sh
MDIR=${0%/*}; MDIR=$(cd "$MDIR" && pwd)
H=/data/adb/camtoggle; mkdir -p $H/packs; rm -f $H/.pending
new=$(sed -n 's/^CT_ENGINE_VER=//p' $MDIR/common.sh | head -1)
old=$(sed -n 's/^CT_ENGINE_VER=//p' $H/common.sh 2>/dev/null | head -1)
[ "${old:-0}" -lt "$new" ] && cp -f $MDIR/common.sh $H/common.sh
MODDIR=$MDIR; . $MDIR/common.sh
for p in $PACKS/*; do [ -f $p/.camtoggle ] && ct_boot $p; done
