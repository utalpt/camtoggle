#!/system/bin/sh
MODDIR=${0%/*}; MODDIR=$(cd "$MODDIR" && pwd)
. $MODDIR/common.sh
ct_boot $MODDIR
