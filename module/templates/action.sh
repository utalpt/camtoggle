#!/system/bin/sh
case $0 in */*) D=${0%/*};; *) D=.;; esac; MODDIR=$(cd "$D" && pwd)
# run in init's mount namespace, so the camera provider and codec HAL see the bind mounts
if [ -z "$CT_NS" ] && [ "$(readlink /proc/self/ns/mnt)" != "$(readlink /proc/1/ns/mnt)" ] && nsenter -t 1 -m -- true 2>/dev/null; then
  CT_NS=1 exec nsenter -t 1 -m -- /system/bin/sh "$MODDIR/action.sh" "$@"
fi
. $MODDIR/common.sh
ct_toggle $MODDIR; ct_buzz done
tiles_push; ct_autoclose
