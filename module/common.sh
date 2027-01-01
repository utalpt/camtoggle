# camtoggle engine - shared by every camtoggle module, pack and the manager.
# A "unit" is a folder with module.prop, files/ (mirror of /odm, /vendor, ...), state, props, camtoggle.conf, .camtoggle
# Units: /data/adb/modules/*/.camtoggle (modules) and /data/adb/camtoggle/packs/*/.camtoggle (manager packs)
# Overlays: /data/adb/camtoggle/overlays/<base id>/<overlay>/.ctoverlay - a few files mounted on top of an ON unit
CT_ENGINE_VER=24
CT_HOME=/data/adb/camtoggle
# use the newest engine on the phone (the manager or a newer module may bring one)
if [ -z "$CT_DELEGATED" ] && [ -f $CT_HOME/common.sh ]; then
  _v=$(sed -n 's/^CT_ENGINE_VER=//p' $CT_HOME/common.sh | head -1)
  if [ "${_v:-0}" -gt "$CT_ENGINE_VER" ] 2>/dev/null; then CT_DELEGATED=1; . $CT_HOME/common.sh; return 0; fi
fi

MODS=/data/adb/modules
PACKS=$CT_HOME/packs
OVL=$CT_HOME/overlays
LOG=/data/local/tmp/camtoggle.log
OWNER=/dev/.camtoggle_owner
CAMPKGS_DEF="com.android.camera com.motioncam.pro com.motioncam.pro.labs"
RP=$(command -v resetprop 2>/dev/null)
[ -z "$RP" ] && for r in /data/adb/ksu/bin/resetprop /data/adb/magisk/resetprop /data/adb/ap/bin/resetprop; do [ -x $r ] && RP=$r && break; done

prop_of() { sed -n "s/^$2=//p" $1/module.prop 2>/dev/null | head -1; }
uname_of() { prop_of $1 name | sed -e 's/ *(toggle)$//' -e 's|^camtoggle // ||'; }
conf_of() { ( BOOTMOUNT=1; CAMPKGS=$CAMPKGS_DEF; [ -f $1/camtoggle.conf ] && . $1/camtoggle.conf; eval "echo \"\$$2\"" ); }
log() {
  [ "$(stat -c %s $LOG 2>/dev/null || echo 0)" -gt 65536 ] && mv -f $LOG $LOG.old
  echo "$(date '+%m-%d %H:%M:%S') [${ID:-camtoggle}] $*" >> $LOG
}
say() { echo "$*"; log "$*"; }
# progress for the tiles app (CT_PROG=1): "@<stage> <detail>" lines on stdout
prog() { [ -n "$CT_PROG" ] && echo "@$*"; return 0; }
state() { cat $1/state 2>/dev/null; }
# manager settings (key=value in /data/adb/camtoggle/settings.conf): CT_RESTART full|camera|none, CT_ADAPT 1|0, CT_THEME, CT_NOTIFY_SECS
cset() { _v=$(sed -n "s/^$1=//p" $CT_HOME/settings.conf 2>/dev/null | tail -1 | tr -d '"'); echo "${_v:-$2}"; }
usable() { [ -d $1 ] && [ ! -f $1/disable ] && [ ! -f $1/remove ]; }
units() { for m in $MODS/* $PACKS/*; do [ -f $m/.camtoggle ] && echo $m; done; }
overlays_of() { _i=$(prop_of $1 id); for _x in $OVL/$_i/*; do [ -f $_x/.ctoverlay ] && echo $_x; done; }
all_overlays() { for _x in $OVL/*/*; do [ -f $_x/.ctoverlay ] && echo $_x; done; }
base_of() { _i=$(cat $1/base 2>/dev/null); for _u in $(units); do [ "$(prop_of $_u id)" = "$_i" ] && echo $_u && return 0; done; return 1; }
kind_of() { case $1 in $PACKS/*) echo pack;; *) echo module;; esac; }
targets() { find $1/files -type f 2>/dev/null | sed "s|^$1/files||"; }
# the files that get mounted: targets minus the ones switched off one by one (files.off, one path per line)
active() { if [ -s $1/files.off ]; then targets $1 | grep -vxFf $1/files.off; else targets $1; fi; }
mounted() { grep -q " $1 " /proc/self/mounts; }
# our file is what is visible at the target: a bind mount shows the same device:inode (no need to read big files)
ours() { [ "$(stat -Lc %d:%i "$1/files$2" 2>/dev/null)" = "$(stat -Lc %d:%i "$2" 2>/dev/null)" ]; }

# ---- new files: a bind mount can only cover a file the ROM has. A library the ROM does not have, that another file of the
# mod loads (e.g. a changed camera library that needs one of its own), is added while the mod is ON with the NoMount
# metamodule (kernel-level, live, gone after a reboot). So is a settings file whose full path is written in a camera library
# (e.g. /vendor/etc/camera/camxoverridesettings.txt). Files nothing asks for are still skipped.
NMB=$MODS/nomount/bin/nm
nm_ok() { [ -n "$_nmk" ] || { [ -x $NMB ] && $NMB version >/dev/null 2>&1; _nmk=$?; }; return $_nmk; }
# NoMount refuses to install on Magisk: say so there, instead of "install it"
nm_can() { [ -d /data/adb/ksu ] || [ -d /data/adb/ap ]; }
INJ=/dev/.camtoggle_new   # the files added now: "|path|source" (in /dev: cleared by a reboot, like the rules themselves)
injected() { [ -s $INJ ] && grep -qF "|$1|" $INJ; }
inj_from() { [ -s $INJ ] && grep -qxF "|$2|$1/files$2" $INJ; }   # $1 unit or overlay, $2 path: added from this one
on_rom() { [ -f "$1" ] && ! injected "$1"; }
# the new files of a unit or overlay, one path per line. Worked out once per ROM and remembered in <unit>/newfiles
# ("path|the file that asks for it|need or read"); file_set and file_del remove that file, so it is worked out again.
# need = a library of the mod: without NoMount the mod is not turned on. read = a settings file: without NoMount it is skipped
new_list() {
  _h="#2 $(getprop ro.build.version.incremental)"
  [ "$(head -n1 $1/newfiles 2>/dev/null)" = "$_h" ] || new_calc $1 "$_h"
  if nm_ok; then sed 1d $1/newfiles 2>/dev/null; else sed -e 1d -e '/|read$/d' $1/newfiles 2>/dev/null; fi
}
new_of() { new_list $1 | cut -d'|' -f1; }
new_calc() {
  _ms=; _rd=; _lv=/data/local/tmp/.ct_nl.$$; : > $_lv
  for _t in $(active $1); do
    if on_rom "$_t"; then echo $1/files$_t >> $_lv; continue; fi
    # a library, in a folder the ROM has, and not in another library folder of the ROM (then that one is used)
    [ -d "${_t%/*}" ] || continue
    case $_t in */lib64/*.so|*/lib/*.so) ;; */etc/*) _rd="$_rd $_t"; continue;; *) continue;; esac
    _b=${_t##*/}; _l=lib64; case $_t in */lib/*) _l=lib;; esac; _e=
    for _d in /vendor /odm /system /system_ext /product; do for _s in "" /hw /camera; do on_rom $_d/$_l$_s/$_b && _e=1; done; done
    [ -n "$_e" ] || _ms="$_ms $_t"
  done
  # an overlay's new file can be asked for by a file of its mod
  [ -f $1/.ctoverlay ] && [ -n "$_ms" ] && { _bu=$(base_of $1) && for _t in $(active $_bu); do on_rom "$_t" && echo $_bu/files$_t; done >> $_lv; }
  echo "$2" > $1/.nf.t; _go=$_ms
  while [ -n "$_go" ]; do   # again after each one found: a new library can need another new one
    _go=
    for _t in $_ms; do
      grep -q "^$_t|" $1/.nf.t && continue
      _l=/lib64/; case $_t in */lib/*) _l=/lib/;; esac
      _w=$(grep -F $_l $_lv | tr '\n' '\0' | xargs -0 grep -lF "${_t##*/}" 2>/dev/null | head -n1)
      [ -n "$_w" ] && { echo "$_t|${_w##*/}|need" >> $1/.nf.t; echo $1/files$_t >> $_lv; _go=1; }
    done
  done
  [ -n "$_rd" ] && for _w in /vendor/lib64/hw/*.so /odm/lib64/hw/*.so /vendor/lib64/libcam*.so /odm/lib64/libcam*.so; do [ -f $_w ] && echo $_w; done >> $_lv
  for _t in $_rd; do   # some libraries have the path without the first /
    _w=$(grep '\.so$' $_lv | tr '\n' '\0' | xargs -0 grep -lF "${_t#/}" 2>/dev/null | head -n1)
    [ -n "$_w" ] && echo "$_t|${_w##*/}|read" >> $1/.nf.t
  done
  rm -f $_lv; mv -f $1/.nf.t $1/newfiles
}
new_reset() { rm -f $1/newfiles; [ -f $1/.camtoggle ] && for _o in $(overlays_of $1); do rm -f $_o/newfiles; done; return 0; }
inj_drop() { grep -vF "|$1|" $INJ > $INJ.t; cat $INJ.t > $INJ; rm -f $INJ.t; }
new_add() {   # $1 = unit or overlay, $2 = path
  _s=$1/files$2; inj_from $1 "$2" && [ -f "$2" ] && return 0
  injected "$2" && { $NMB rule del "$2" >/dev/null 2>&1; inj_drop "$2"; }   # the same file of another mod, or the one under this overlay
  _x=$(ls -dZ "${2%/*}" 2>/dev/null | awk '{print $1}'); [ -n "$_x" ] && chcon "$_x" "$_s"
  $NMB rule add "$2" "$_s" >/dev/null 2>&1
  cmp -s "$_s" "$2" || { $NMB rule del "$2" >/dev/null 2>&1; say "! could not add the new file $2"; return 1; }
  echo "|$2|$_s" >> $INJ; log "new file added: $2"
}
# remove the new files whose mod or overlay is OFF now. Called after the services that had them open were stopped
new_flush() {
  [ -s $INJ ] || return 0
  while IFS='|' read -r _z _p _s; do
    _u=${_s%%/files/*}; [ "$(state $_u)" = on ] && new_of $_u | grep -qxF "$_p" && continue
    echo "$_p"
  done < $INJ > $INJ.d
  [ -s $INJ.d ] && sleep 0.3
  for _p in $(cat $INJ.d); do $NMB rule del "$_p" >/dev/null 2>&1; inj_drop "$_p"; log "new file removed: $_p"; done
  rm -f $INJ.d; [ -s $INJ ] || rm -f $INJ; return 0
}
new_ready() {   # can this unit or overlay be turned on here?
  _n=$(new_list $1); [ -z "$_n" ] || nm_ok && return 0
  echo "$_n" | while IFS='|' read -r _p _w _k; do say "! ${_w} needs ${_p##*/}, a file this ROM does not have"; done
  if nm_can; then say "! install the NoMount module to use $(uname_of $1): it adds such files without a reboot - not turned on"
  else say "! $(uname_of $1) needs the NoMount module, which is only for KernelSU and APatch - not turned on"; fi; return 1
}

# module.prop edits: new copy, flushed, then renamed - a reboot in the middle never leaves an empty module.prop
putprop() {   # $1 = dir, $2 = awk program (the new value is in ENVIRON["V"])
  [ -s $1/module.prop ] || return 0
  awk "$2" $1/module.prop > $1/.mp.t && [ -s $1/.mp.t ] && sync && mv -f $1/.mp.t $1/module.prop && sync; rm -f $1/.mp.t
}
label() { [ "$(sed -n 's/^description=\(\[[^]]*\]\).*/\1/p' $1/module.prop 2>/dev/null | head -1)" = "[$2]" ] && return 0
  V="[$2]" putprop $1 '/^description=\[/ && !d { $0 = "description=" ENVIRON["V"] substr($0, index($0, "]") + 1); d = 1 } { print }'; }
# notification for the action button. Not shown for switches made in the WebUI (CT_QUIET), it already shows the result.
# Auto-clear: the shell has no "cancel", so after CT_NOTIFY_SECS the notification is snoozed for 7 days (0 = keep it).
NKEY=$CT_HOME/.notify_key
notify() {   # $1 title, $2 text, $3 = keep (no auto-clear: e.g. "loading…", replaced by the result)
  [ -n "$CT_QUIET" ] && return 0
  secs=$(cset CT_NOTIFY_SECS 6)   # read, never sourced: the scan folders hold a "|", which the shell would run
  [ "$3" = keep ] && secs=0
  sq=$$.$(date +%s%N); mkdir -p $CT_HOME; echo $sq > $CT_HOME/.nseq   # only the newest post is auto-cleared
  [ -f $NKEY ] && su 2000 -c "cmd notification unsnooze '$(cat $NKEY)'" >/dev/null 2>&1   # else a new post stays hidden
  su 2000 -c "cmd notification post -S bigtext -t '$1' camtoggle '$2'" >/dev/null 2>&1
  [ "$secs" -gt 0 ] 2>/dev/null || return 0
  ( sleep $secs
    [ "$(cat $CT_HOME/.nseq 2>/dev/null)" = "$sq" ] || exit 0
    k=$(su 2000 -c "cmd notification list" 2>/dev/null | grep -m1 '|camtoggle|' | tr -d '\r')
    [ -n "$k" ] && { mkdir -p $CT_HOME; echo "$k" > $NKEY; su 2000 -c "cmd notification snooze --for 604800000 '$k'" >/dev/null 2>&1; }
  ) </dev/null >/dev/null 2>&1 &
}

props_on() {
  [ -s $1/props ] || return 0
  [ -f $1/props.orig ] || while IFS='=' read k v; do [ -n "$k" ] && echo "$k=$(getprop $k)"; done < $1/props > $1/props.orig
  while IFS='=' read k v; do [ -n "$k" ] && $RP "$k" "$v"; done < $1/props
}
props_off() {
  [ -f $1/props.orig ] || return 0
  while IFS='=' read k v; do
    [ -z "$k" ] && continue
    if [ -z "$v" ]; then $RP --delete "$k" >/dev/null 2>&1; else $RP "$k" "$v"; fi
  done < $1/props.orig
  rm -f $1/props.orig
}
mount_mod() {   # $1 = unit
  ID=$(prop_of $1 id); n=0; _nf=$(new_of $1)
  for t in $_nf; do new_add $1 "$t" && n=$((n+1)); done
  for t in $(active $1); do
    s=$1/files$t
    case "
$_nf
" in *"
$t
"*) continue;; esac
    on_rom "$t" || { say "! skip $t (not on this ROM)"; continue; }
    ours $1 "$t" && { n=$((n+1)); continue; }
    ctx=$(ls -Z "$t" 2>/dev/null | awk '{print $1}')
    [ -n "$ctx" ] && chcon "$ctx" "$s"
    if mount -o bind "$s" "$t"; then n=$((n+1)); else say "! mount failed: $t"; fi
  done
  props_on $1; echo on > $1/state
  log "ON: $n files mounted"; prog mount $n
}
umount_mod() {
  # a unit: its ON overlays sit on top of its files, unmount them first
  if [ -f $1/.camtoggle ]; then echo off > $1/state; for _ov in $(overlays_of $1); do [ "$(state $_ov)" = on ] && umount_mod $_ov; done; fi
  ID=$(prop_of $1 id)
  for t in $(targets $1); do while mounted "$t" && ours $1 "$t"; do umount -l "$t" || break; done; done
  props_off $1; echo off > $1/state
  # an overlay's new file that its mod (still ON) also brings: back to the mod's. The others go in new_flush, after the restart
  [ -s $INJ ] && [ -f $1/.ctoverlay ] && _bu=$(base_of $1) && [ "$(state $_bu)" = on ] &&
    for _t in $(new_of $_bu); do inj_from $1 "$_t" && new_add $_bu "$_t"; done
  log "OFF: files unmounted"; prog umount $(prop_of $1 name | sed -e 's/ *(toggle)$//' -e 's|^camtoggle // ||')
}
files_ok() {
  for t in $(new_of $1); do inj_from $1 "$t" && [ -f "$t" ] || return 1; done
  for t in $(active $1); do on_rom "$t" || continue; ours $1 "$t" || return 1; done; return 0
}

# processes to restart: camera provider, codec2 HAL, and any non-app process with a .so of any unit mapped.
# Call BEFORE changing mounts (after an unmount the mapped mod copy no longer shows its /vendor path).
# processes can exit while /proc is scanned: read through cat so a vanished pid prints nothing
cmdl() { cat /proc/$1/cmdline 2>/dev/null | tr '\0' ' '; }
find_pids() {
  rm -f $CT_HOME/.kept
  libs=$(for m in $(units) $(all_overlays); do targets $m; done | grep '\.so$' | sed 's|.*/||' | sort -u)
  # candidates: system (uid < 10000) processes only, listed in one pass (no fork per process)
  sys=$(ls -ldn /proc/[0-9]* 2>/dev/null | awk '$3 < 10000 { n = split($NF, a, "/"); printf "%s ", a[n] }')
  {
    # camera provider + video codec services; audio / Dolby codec services are skipped (like ModTileManager): they never
    # load camera or video libraries, and restarting them cuts any sound that is playing. A mod library they did load is
    # still found by the maps scan below.
    for p in $(pgrep -f 'camera\.provider|media\.c2|codec2' 2>/dev/null); do
      case "$(cmdl $p)" in *audio*|*dolby*|*-hal*) ;; *) echo $p;; esac
    done
    if [ -n "$libs" ]; then
      set --; for l in $libs; do set -- "$@" -e "/$l"; done
      for p in $sys; do echo /proc/$p/maps; done | xargs grep -lF "$@" 2>/dev/null | cut -d/ -f3
    fi
  } | sort -un | while read p; do
    [ "$p" -le 1 ] 2>/dev/null && continue
    c=$(cmdl $p); [ -z "$c" ] && continue
    case "$c" in *system_server*|zygote*|*ksud*|*magisk*|*nsenter*|sh\ *|*/sh\ *) continue;; esac
    case " $sys " in *" $p "*) ;; *) continue;; esac
    # only camera / media services are ever restarted. Anything else that loaded a mod library (apps, VMs, telephony:
    # a library like libmediaplayerservice.so is loaded by half the system) is left alone - killing it reboots the phone
    case "$c" in *camera.provider*|/*camera*|/*media*|/*codec*|media.*) echo $p;; *) echo "$c" >> $CT_HOME/.kept;; esac
  done
}
# System libraries that also run inside apps (e.g. libsfplugin_ccodec_utils.so): apps get them from zygote, which keeps the
# copy it loaded at boot, and a root manager may hide the mounts from apps. So while the file in place is not the one zygote
# has, camera apps are started as a new process (the "wrap.<app>" property) with a copy of that file preloaded. No reboot;
# such an app opens about 1 s slower. The properties are gone after a reboot. $1 = stop: also close the apps this changes
APPLIB=/data/local/tmp/ct-lib
# installed camera apps: the known ones, the mods' own lists, and every app that says it can be opened as a camera
cam_apps() {
  { echo $CAMPKGS_DEF; for _u in $(units); do conf_of $_u CAMPKGS; done
    cmd package query-activities --brief -a android.media.action.STILL_IMAGE_CAMERA 2>/dev/null | sed -n 's|^ *\([A-Za-z0-9_.]*\)/.*|\1|p'; } | tr ' ' '\n' | sort -u |
  while read _a; do [ -n "$_a" ] && [ -d /data/data/$_a ] && echo $_a; done
}
service_lib() { case "$1" in *service.so) return 0;; esac; return 1; }   # runs in a service, which is restarted anyway
app_libs() {
  _z=$(pidof zygote64 2>/dev/null | awk '{ print $1 }'); _pl=; _nl=
  [ -n "$_z" ] || return 0
  for _n in $({ for _u in $(units) $(all_overlays); do targets $_u; done | sed -n 's|^/system/lib64/\([^/]*\.so\)$|\1|p'; ls $APPLIB 2>/dev/null | grep '\.so$'; } | sort -u); do
    service_lib $_n && continue; [ -f /system/lib64/$_n ] || continue
    _m=$(grep "/$_n" /proc/$_z/maps 2>/dev/null | awk '{ print $5 }' | sort -u | tr '\n' ' ')
    [ -n "$_m" ] || continue; [ "$_m" = "$(stat -Lc %i /system/lib64/$_n) " ] && continue
    mkdir -p $APPLIB; chmod 755 $APPLIB
    # copied next to it, then renamed: an app that still has the old copy open is not disturbed
    cp /system/lib64/$_n $APPLIB/.n && chmod 644 $APPLIB/.n && chcon u:object_r:system_lib_file:s0 $APPLIB/.n && mv -f $APPLIB/.n $APPLIB/$_n || { log "! could not copy $_n for the camera apps"; continue; }
    _pl="$_pl:$APPLIB/$_n"; _nl="$_nl $_n"
  done
  _old=$(cat $CT_HOME/.wrapped 2>/dev/null); _new=; _v="LD_PRELOAD=${_pl#:}"
  if [ -n "$_pl" ] && [ ${#_v} -gt 91 ]; then log "! too many system libraries for the camera apps, they keep the phone's own:$_nl"; _pl=; fi
  if [ -n "$_pl" ]; then
    _on=; any_on && _on=1
    for _a in $(cam_apps); do
      [ -n "$_on" ] && grep -qxF $_a $NOMODS 2>/dev/null && continue   # never runs with a mod (see the guard)
      case "$(getprop wrap.$_a)" in ""|*$APPLIB/*) ;; *) log "wrap.$_a is already in use, left alone"; continue;; esac
      setprop wrap.$_a "$_v" && [ "$(getprop wrap.$_a)" = "$_v" ] && _new="$_new $_a"
    done
    log "camera apps start with the library in place now:$_nl -$_new"
  fi
  for _a in $_old; do case " $_new " in *" $_a "*) ;; *) case "$(getprop wrap.$_a)" in *$APPLIB/*) setprop wrap.$_a "";; esac;; esac; done
  [ "$1" = stop ] && for _a in $(echo $_old $_new | tr ' ' '\n' | sort -u); do pidof $_a >/dev/null 2>&1 && am force-stop $_a >/dev/null 2>&1; done
  if [ -n "$_new" ]; then echo $_new > $CT_HOME/.wrapped; else rm -f $CT_HOME/.wrapped; rm -rf $APPLIB; fi
  return 0
}
# ---- apps without mods ($NOMODS, one package per line - Settings → Apps without mods): when one of them opens the camera
# while a mod is ON, everything goes back to stock and the app is opened again. A mod can't be hidden from one app only: the
# camera service, tuning and codecs are shared. The guard (ctm.sh guard) reads the camera service's log for this; it runs
# only while a mod is ON and the list is not empty, and is stopped during a switch.
NOMODS=$CT_HOME/nomods
any_on() { for _u in $(units); do [ "$(state $_u)" = on ] && return 0; done; return 1; }
guard_pid() { _g=$(cat $CT_HOME/.guard 2>/dev/null); [ -n "$_g" ] && case "$(cmdl $_g)" in *ctm.sh\ guard*) echo $_g;; esac; }
guard_stop() { rm -f $CT_HOME/.guard; for _g in $(pgrep -f 'ctm.sh guard$' 2>/dev/null); do kill -9 -$_g 2>/dev/null; done; return 0; }   # the whole group (logcat too)
sw_mark() { echo $$ > $CT_HOME/.switching; }   # a switch is running: no guard until this process is done
guard_sync() {
  _w=$(cat $CT_HOME/.switching 2>/dev/null); [ -n "$_w" ] && [ "$_w" != $$ ] && [ -d /proc/$_w ] && return 0
  if [ -s $NOMODS ] && any_on; then
    [ -n "$(guard_pid)" ] && return 0
    _c=$MODS/camtoggle-manager/ctm.sh; [ -f $_c ] && command -v setsid >/dev/null 2>&1 || return 0
    setsid sh $_c guard </dev/null >/dev/null 2>&1 &
  else guard_stop; fi
  return 0
}
# restart modes: full = camera provider + codec2 + any process using a mod lib (default)
#                camera = no codec2/media services (a running screen recording survives); none = files only
RS_SKIPPED=0
restart() {   # $1 = pid list from find_pids, $2 = force a mode
  mode=${2:-$(cset CT_RESTART full)}; [ -n "$CT_CLOSE" ] && mode=full   # CT_CLOSE = the app that must run without mods
  sw_mark; guard_stop; RS_SKIPPED=0; prog restart $mode
  if [ -s $CT_HOME/.kept ]; then   # set by find_pids: other processes keep the old library until a reboot.
    # Not "pending": Restart now never restarts them either, so it would only ask again and again
    log "not restarted (not camera / media, they keep the old library until a reboot): $(sort -u $CT_HOME/.kept | cut -c1-40 | tr '\n' ',' | sed 's/,$//')"
  fi; rm -f $CT_HOME/.kept
  if [ "$mode" = none ]; then
    [ -n "$1" ] && { RS_SKIPPED=1; touch $CT_HOME/.pending 2>/dev/null; }; app_libs; log "restart skipped (mode none)"; return 0
  fi
  # camera apps must close: after a provider restart they keep the old camera details (streams, sizes) until they
  # start again. The one that was in front is opened again once the camera is back (CT_REOPEN, Settings)
  # in front = the resumed activity, or the focused app (still the camera while quick settings are pulled down)
  if [ -n "$CT_CLOSE" ]; then _f=$CT_FRONT; else   # already closed by nomodsgo, which passes what was in front
  _f="$(dumpsys activity activities 2>/dev/null | grep -m1 -E "topResumedActivity|mResumedActivity") $(dumpsys window displays 2>/dev/null | grep -m1 -E "mFocusedApp=")"; fi; _ro=
  _fp=$(echo "$_f" | grep -o '[a-z][a-zA-Z0-9_.]*/' | head -1); _fp=${_fp%/}; _fpid=; [ -n "$_fp" ] && _fpid=$(pidof "$_fp" 2>/dev/null | cut -d' ' -f1)
  [ -n "$CT_CLOSE" ] && { _fp=$CT_CLOSE; _ro=$CT_CLOSE; }
  app_libs stop
  for a in $CT_CLOSE $CAMPKGS_DEF $(for m in $(units); do conf_of $m CAMPKGS; done | tr ' ' '\n' | sort -u); do
    case "$_f" in *" $a/"*) _ro=$a;; esac
    am force-stop $a >/dev/null 2>&1
  done
  _fa=$(echo "$_f" | grep -o "$_fp/[A-Za-z0-9_.\$]*" | head -1)   # the screen that was open
  log "camera apps closed - in front: ${_fp:-?}"
  # reopened: a camera app closed here, or any other app in front that the restart closes (GCam & co. crash or close
  # their screen when the camera service restarts) - checked once the camera is back
  { [ "$(cset CT_REOPEN 1)" = 1 ] || [ -n "$CT_CLOSE" ]; } && [ -n "$_fp" ] && cam_reopen "$_fp" "$(prov)" "$([ -n "$_ro" ] && echo 0 || echo "${_fpid:-1}")" "$_fa"
  for p in $1; do
    c=$(cmdl $p); [ -n "$c" ] || continue
    if [ "$mode" = camera ]; then
      case "$c" in *camera.provider*) ;; *) RS_SKIPPED=1; log "restart skipped (camera only): ${c%% *}"; continue;; esac
    fi
    log "restart pid $p: $c"; kill $p 2>/dev/null
  done
  new_flush
  if [ $RS_SKIPPED = 1 ]; then touch $CT_HOME/.pending 2>/dev/null; elif [ "$mode" = full ]; then rm -f $CT_HOME/.pending; fi
}
# opens a camera app again once the restarted provider is up (a new pid, kept for 1.5 s): in the background, so the
# switch is not slower. $1 = package, $2 = provider pid before the restart, $3 = its pid (0: closed here, always reopen),
# $4 = its screen that was open
cam_reopen() {
  _ss=; command -v setsid >/dev/null 2>&1 && _ss=setsid
  $_ss sh -c 'a=$1; old=$2; L=$3; ap=$4; fa=$5; n=0
    # wait for a new provider pid that stays the same for 1.5 s (up to 10 s), then for the camera service to list it
    last=; k=0
    while [ $n -lt 40 ]; do sleep 0.25; n=$((n + 1)); p=$(pgrep -f camera.provider 2>/dev/null | head -1)
      if [ -n "$p" ] && [ "$p" != "$old" ] && [ "$p" = "$last" ]; then k=$((k + 1)); [ $k -ge 6 ] && break; else k=0; fi; last=$p; done
    sleep 0.5
    # an app that was not closed here is reopened only if the restart closed it: its process is gone, or it is
    # no longer in front (GCam ends its screen on a camera error but its process stays). 0 = closed here
    if [ "$ap" != 0 ] && [ -d "/proc/$ap" ]; then
      f="$(dumpsys activity activities 2>/dev/null | grep -m1 -E "topResumedActivity|mResumedActivity") $(dumpsys window displays 2>/dev/null | grep -m1 -E "mFocusedApp=")"
      case "$f" in *" $a/"*) exit 0;; esac
    fi
    c=$(cmd package resolve-activity --brief -c android.intent.category.LAUNCHER "$a" 2>/dev/null | tail -n1)
    # an app with more than one launcher icon (Rawr) gives the system chooser, which opens empty here: take the screen that
    # was open if it is one of them, else the first one
    case "$c" in */*Resolver*|android/*) l=$(cmd package query-activities --brief -a android.intent.action.MAIN -c android.intent.category.LAUNCHER "$a" 2>/dev/null | sed -n "s|^ *\\($a/[^ ]*\\).*|\\1|p")
      c=$(echo "$l" | grep -xF "$fa" | head -1); [ -n "$c" ] || c=$(echo "$l" | head -1);; esac
    case "$c" in */*) am start -n "$c" >/dev/null 2>&1 && r="reopened $c" || r="could not reopen $a";; *) monkey -p "$a" -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1; r="reopened $a (monkey)";; esac
    echo "$(date "+%m-%d %H:%M:%S") [camera] $r" >> $L' x "$1" "$2" "$LOG" "${3:-0}" "$4" </dev/null >/dev/null 2>&1 &
}
restart_msg() { case "$(cset CT_RESTART full)" in none) say "- camera services not restarted (setting: none)";; camera) say "- restarting the camera (codec services kept)";; *) say "- restarting camera services";; esac; }
pending_note() { [ $RS_SKIPPED = 1 ] && say "- note: some services were not restarted - changes to them apply after Restart now or a reboot"; return 0; }
ct_restart_now() { ID=camtoggle; P=$(find_pids); say "- restarting every camera and codec service"; restart "$P" full; rm -f $CT_HOME/.pending; sleep 1; say "- DONE"; }
prov() { pgrep -f camera.provider 2>/dev/null | head -1; }
# true when the restarted camera provider comes up and keeps the same pid for 2 s (a crash loop changes it or
# leaves it missing). $1 = provider pid before the restart (empty: nothing to compare, skip). Typically ~2.5 s.
provider_stable() {
  [ -n "$1" ] && prog check
  [ -n "$1" ] || return 0
  # sample every 0.5 s: stable = the same live pid for 4 samples in a row (2 s); a crash loop never gets there in 5 s
  _p=; _n=0; _t=0
  while [ $_t -lt 10 ]; do
    sleep 0.5; _t=$((_t + 1)); _c=$(prov)
    if [ -n "$_c" ] && [ "$_c" = "$_p" ]; then _n=$((_n + 1)); [ $_n -ge 3 ] && return 0; else _n=0; _p=$_c; fi
  done
  return 1
}
# a crash at provider start comes from libraries (.so): auto = check only when a .so of these units changed
# (CT_CHECK auto|always|off)
needs_check() {
  case "$(cset CT_CHECK auto)" in off) return 1;; always) return 0;; esac
  for _u in "$@"; do targets $_u | grep -q '\.so$' && return 0; done; return 1
}

# mods and sensor modes do not mix (most mods break with a forced sensor mode): a mod going ON drops the sensor
# mode first (no restart of its own: the mod's restart covers it). Same prop as ctm.sh's sm_apply.
sm_drop() {
  [ -f $CT_HOME/sensor ] || return 0
  grep -qx "$(cat $CT_HOME/sensor)" $CT_HOME/sm_coexist 2>/dev/null && return 0   # marked "with mods" in the manager
  _sp=vendor.debug.camera.overrideForceSensorMode; [ -n "$(getprop ro.vendor.mediatek.platform)" ] && _sp=vendor.debug.cameng.force_sensormode
  say "- sensor mode $(cat $CT_HOME/sensor): OFF (mods and sensor modes don't mix)"
  $RP --delete $_sp >/dev/null 2>&1 || $RP $_sp ""; rm -f $CT_HOME/sensor
  if [ -f $CT_HOME/sensor.raw ]; then _o=$(cut -c2- $CT_HOME/sensor.raw)
    if [ -n "$_o" ]; then $RP persist.vendor.camera.maxRAWSizes "$_o"; else $RP --delete persist.vendor.camera.maxRAWSizes >/dev/null 2>&1; fi
    rm -f $CT_HOME/sensor.raw; fi
}

ct_on() {   # $1 = unit
  u=$1; N=$(uname_of $u); ID=$(prop_of $u id)
  usable $u || { say "! $N is disabled or removed in the root manager"; return 1; }
  new_ready $u || { notify "⚠️ $N not turned on" "It adds files this ROM does not have: that takes the NoMount module."; return 1; }
  sw_mark; had=$(prov); P=$(find_pids); sm_drop
  for o in $(units); do
    [ "$o" = "$u" ] && continue
    [ "$(state $o)" = on ] || continue
    say "- $(uname_of $o): OFF (only one mod ON)"; prog off $(uname_of $o); umount_mod $o; label $o "⚪ OFF"
  done
  ID=$(prop_of $u id); say "- $N: ON"
  mount_mod $u
  if ! files_ok $u; then
    say "! not every file is in place - back to stock"; umount_mod $u; restart "$P"; label $u "⚠️ FAILED - see log"; return 1
  fi
  restart_msg; restart "$P"
  { [ "$(cset CT_RESTART full)" = none ] || ! needs_check $u; } && had=
  [ -n "$had" ] && say "- checking camera stability"
  if ! provider_stable "$had"; then
    say "! camera provider crashing with $N - back to stock"
    P=$(find_pids); umount_mod $u; restart "$P"; label $u "⚠️ CAMERA CRASHED - reverted"
    notify "⚠️ $N reverted" "The camera crashed with this mod on this ROM. Stock files restored."; return 2
  fi
  label $u "🟢 ON"; notify "🟢 $N ON" "Mod files live."; remember_last $u   # for the action button
  pending_note; say "- ON"
}
ct_off() {
  u=$1; N=$(uname_of $u); ID=$(prop_of $u id)
  P=$(find_pids); say "- $N: OFF (stock files)"
  umount_mod $u; restart "$P"; [ "$(cset CT_RESTART full)" = none ] || sleep 1
  label $u "⚪ OFF"; notify "⚪ $N OFF" "Stock camera files."
  pending_note; say "- OFF"
}
# haptics (CT_HAPTIC=1, Settings → Haptics): tap = a light click (WebUI taps), done = end of a switch, err = a failed one.
# -f: also when the phone's touch feedback is off. prebaked click where the HAL has it, else a short pulse.
ct_buzz() {
  [ "$(cset CT_HAPTIC 1)" = 1 ] || return 0
  case "${1:-done}" in
    tap) cmd vibrator_manager synced -f prebaked 0 >/dev/null 2>&1 || cmd vibrator_manager synced -f oneshot 12 >/dev/null 2>&1;;
    err) cmd vibrator_manager synced -f oneshot 250 >/dev/null 2>&1 || cmd vibrator vibrate 250 >/dev/null 2>&1;;
    *)   cmd vibrator_manager synced -f oneshot 60 >/dev/null 2>&1 || cmd vibrator vibrate 60 >/dev/null 2>&1;;
  esac
}
# the root manager's Action window: closed by itself 2 s after a switch made with the action button (CT_AUTOCLOSE=1).
# A module can't close it, so a "back" key is sent - only while the root manager app is still in front (else nothing).
# The manager is found from the processes that started this script (it may be hidden under a random package name).
MGRPKGS="com.rifsxd.ksunext me.weishu.kernelsu com.sukisu.ultra me.bmax.apatch com.topjohnwu.magisk io.github.huskydg.magisk"
mgr_pkg() {   # the first app (uid >= 10000) among this script's ancestors -> its package name
  _p=$$; _n=0
  while [ "$_p" -gt 1 ] 2>/dev/null && [ $_n -lt 12 ]; do
    _u=$(awk '/^Uid:/ { print $2; exit }' /proc/$_p/status 2>/dev/null)
    if [ "${_u:-0}" -ge 10000 ] 2>/dev/null; then   # the app's uid -> its package (the process itself may be a shell)
      awk -v u="$_u" '$2 == u { print $1; exit }' /data/system/packages.list 2>/dev/null; return 0; fi
    _p=$(awk '/^PPid:/ { print $2; exit }' /proc/$_p/status 2>/dev/null); _n=$((_n + 1))
  done
}
ct_autoclose() {   # $1 = seconds to wait (default 2)
  [ "$(cset CT_AUTOCLOSE 1)" = 1 ] || return 0
  [ -n "$CT_QUIET$CT_PROG" ] && return 0
  _m=$(mgr_pkg); log "autoclose: manager app ${_m:-not found}"
  _ss=; command -v setsid >/dev/null 2>&1 && _ss=setsid
  $_ss sh -c 'sleep $2; L=$1
    f=$(dumpsys activity activities 2>/dev/null | grep -m1 -E "mResumedActivity|topResumedActivity" | sed "s/^ *//")
    r="not in front"
    for p in $0 '"$MGRPKGS"'; do [ -n "$p" ] || continue; case "$f" in *" $p/"*) input keyevent 4 && r="closed ($p)" || r="back key failed"; break;; esac; done
    echo "$(date "+%m-%d %H:%M:%S") [autoclose] $r | front: $f" >> $L' "${_m:-x.none}" "$LOG" "${1:-2}" </dev/null >/dev/null 2>&1 &
  return 0
}
# the manager's line in the root manager's module list: "[🟢 mod + overlay]" or "[⚪ STOCK]"
mgr_status() {
  _d=$MODS/camtoggle-manager; [ -f $_d/module.prop ] || return 0
  _a=; for _m in $(units); do [ "$(state $_m)" = on ] && { _a=$(uname_of $_m); for _o in $(overlays_of $_m); do [ "$(state $_o)" = on ] && _a="$_a + $(prop_of $_o name)"; done; }; done
  _l="⚪ STOCK"; [ -n "$_a" ] && _l="🟢 $_a"
  grep -qF "description=[$_l]" $_d/module.prop || label $_d "$_l"
}
# the tiles app needs installing when it is missing, or its version differs from the module's tiles.ver
# (no tiles.ver: older builds - compare the APK's md5). The same app is never reinstalled: that can drop quick settings tiles.
tiles_need() {   # $1 = folder with tiles.apk
  [ -f $1/tiles.apk ] || return 1
  pm path com.camtoggle.tiles >/dev/null 2>&1 || return 0
  _w=$(tr -d '\r\n ' < $1/tiles.ver 2>/dev/null)
  if [ -z "$_w" ]; then [ "$(md5sum $1/tiles.apk | cut -d' ' -f1)" != "$(cat $CT_HOME/.tiles_sum 2>/dev/null)" ]; return; fi
  [ "$_w" != "$(dumpsys package com.camtoggle.tiles 2>/dev/null | sed -n 's/.*versionCode=\([0-9]*\).*/\1/p' | head -1)" ]
}
# after a switch made outside the tiles: send the tiles app the new state, so the quick settings tiles are right at once
# (the tiles app does this itself for its own taps: CT_PROG). In the background, the switch does not wait for it.
tiles_push() {
  guard_sync   # every switch ends here
  [ -n "$CT_PROG" ] && return 0
  _c=$MODS/camtoggle-manager/ctm.sh; [ -f $_c ] || return 0
  ( _o=$(CT_NS=1 sh $_c tilestat 2>/dev/null)
    [ -n "$_o" ] && am broadcast -f 0x20 -n com.camtoggle.tiles/.Refresh --es stat "$_o" >/dev/null 2>&1 ) </dev/null >/dev/null 2>&1 &
  return 0
}
# what the action button turns on again: the last mod ON and its overlays that were ON (1st line mod, then overlays)
remember_last() { { echo $1; for _o in $(overlays_of $1); do [ "$(state $_o)" = on ] && echo $_o; done; } > $CT_HOME/last; }
ct_toggle() { if [ "$(state $1)" = on ]; then ct_off $1; else ct_on $1; fi; }
ct_stock() {
  ID=camtoggle; P=$(find_pids); say "- back to stock"
  for o in $(units); do [ "$(state $o)" = on ] && { umount_mod $o; label $o "⚪ OFF"; }; done
  restart "$P"; [ "$(cset CT_RESTART full)" = none ] || sleep 1; notify "⚪ Stock camera" "Every camtoggle mod is OFF."; pending_note; say "- STOCK"
}
ct_boot() {   # post-fs-data: mount again a unit that was ON
  u=$1; ID=$(prop_of $u id)
  if [ "$(state $u)" = on ] && [ "$(conf_of $u BOOTMOUNT)" = 1 ] && usable $u && [ ! -f $OWNER ]; then
    rm -f $u/props.orig; mount_mod $u
    if files_ok $u; then
      echo $u > $OWNER; label $u "🟢 ON"; log "boot: ON"
      for _ov in $(overlays_of $u); do
        [ "$(state $_ov)" = on ] || continue
        rm -f $_ov/props.orig; mount_mod $_ov; files_ok $_ov || { umount_mod $_ov; new_flush; log "boot: overlay failed -> OFF"; }
      done
    else umount_mod $u; new_flush; label $u "⚠️ FAILED at boot - see log"; fi
  else
    [ "$(state $u)" = on ] && log "boot: not mounted (BOOTMOUNT=$(conf_of $u BOOTMOUNT), disabled, or another mod owns the camera) -> OFF"
    echo off > $u/state; rm -f $u/props.orig; label $u "⚪ OFF"
    for _ov in $(overlays_of $u); do echo off > $_ov/state; rm -f $_ov/props.orig; done
  fi
}
ct_bootcheck() {   # service: after boot, revert the boot-mounted unit if the camera provider is crash-looping
  mkdir /dev/.camtoggle_bootcheck 2>/dev/null || return 0
  [ -f $OWNER ] || return 0
  u=$(cat $OWNER); ID=$(prop_of $u id)
  until [ "$(getprop sys.boot_completed)" = 1 ]; do sleep 2; done
  sleep 10
  provider_stable x && return 0
  sleep 5
  if ! provider_stable x; then
    say "! boot: camera provider crashing with $(uname_of $u) - back to stock"
    P=$(find_pids); umount_mod $u; restart "$P"; label $u "⚠️ CAMERA CRASHED at boot - reverted"
  fi
}

# ---- overlays: a few files of an ON unit replaced again, on top of it
ov_on() {   # $1 = overlay
  o=$1; b=$(base_of $o); N=$(prop_of $o name); ID=$(prop_of $o id)
  [ -n "$b" ] || { say "! the mod this overlay belongs to is not installed"; return 1; }
  usable $b || { say "! $(uname_of $b) is disabled or removed in the root manager"; return 1; }
  new_ready $b && new_ready $o || return 1
  sw_mark; had=$(prov); P=$(find_pids); sm_drop
  bon=; if [ "$(state $b)" != on ]; then   # overlay switched on with its mod off: the mod goes on too (one camera restart for both)
    for x in $(units); do [ "$x" != "$b" ] && [ "$(state $x)" = on ] && { say "- $(uname_of $x): OFF (only one mod ON)"; prog off $(uname_of $x); umount_mod $x; label $x "⚪ OFF"; }; done
    ID=$(prop_of $b id); say "- $(uname_of $b): ON (needed by the overlay)"; prog base $(uname_of $b)
    mount_mod $b
    files_ok $b || { say "! not every file of the mod is in place - back to stock"; umount_mod $b; restart "$P"; label $b "⚠️ FAILED - see log"; return 1; }
    label $b "🟢 ON"; bon=$b
  fi
  active $o | sort > /data/local/tmp/.ct_ov.t
  for x in $(overlays_of $b); do   # overlays replacing the same files cannot be ON together
    [ "$x" = "$o" ] && continue; [ "$(state $x)" = on ] || continue
    [ -n "$(active $x | grep -Fxf /data/local/tmp/.ct_ov.t | head -1)" ] && { say "- overlay $(prop_of $x name): OFF (same files)"; umount_mod $x; }
  done
  rm -f /data/local/tmp/.ct_ov.t
  ID=$(prop_of $o id); say "- overlay $N: ON (on top of $(uname_of $b))"
  mount_mod $o
  if ! files_ok $o; then say "! not every file is in place - overlay OFF"; umount_mod $o; restart "$P"; return 1; fi
  restart_msg; restart "$P"
  { [ "$(cset CT_RESTART full)" = none ] || ! needs_check $o $bon; } && had=
  [ -n "$had" ] && say "- checking camera stability"
  if ! provider_stable "$had"; then
    say "! camera provider crashing with overlay $N - overlay OFF"
    P=$(find_pids); umount_mod $o; restart "$P"; return 2
  fi
  remember_last $b; pending_note; say "- ON"
}
ov_off() {
  o=$1; N=$(prop_of $o name); ID=$(prop_of $o id)
  P=$(find_pids); say "- overlay $N: OFF"
  umount_mod $o; restart "$P"; [ "$(cset CT_RESTART full)" = none ] || sleep 1
  b=$(base_of $o) && remember_last $b; pending_note; say "- OFF"
}
# one file of a mod or overlay off / on again ($1 unit or overlay, $2 path, $3 off|on). Applied at once if it is ON.
file_set() {
  u=$1; t=$2; f=$u/files.off; ID=$(prop_of $u id); N=$(uname_of $u)
  if [ "$3" = off ]; then grep -qxF "$t" $f 2>/dev/null || echo "$t" >> $f
  elif [ -f $f ]; then grep -vxF "$t" $f > $f.n; mv $f.n $f; [ -s $f ] || rm -f $f; fi
  say "- $N: ${t##*/} $3"; was=; inj_from $u "$t" && was=1; new_reset $u
  [ "$(state $u)" = on ] || { say "- the mod is OFF: applies when it is turned on"; return 0; }
  # a new file itself, or a file that is the only one asking for a new file
  new_ready $u || return 1
  nw=; for x in $(new_of $u); do injected "$x" || { new_add $u "$x" && nw=1; }; done
  on_rom "$t" || { [ -n "$was$nw" ] || { say "- not on this ROM: nothing to change now"; return 0; }
    P=$(find_pids); restart_msg; restart "$P"; pending_note; say "- DONE"; return 0; }
  # a file an ON overlay of this mod covers: the overlay stays in front, the change shows when the mod is switched again
  if [ -f $u/.camtoggle ]; then for _ov in $(overlays_of $u); do
    [ "$(state $_ov)" = on ] && active $_ov | grep -qxF "$t" && { say "- an overlay covers this file now: applies the next time the mod is switched"; return 0; }
  done; fi
  P=$(find_pids)
  if [ "$3" = off ]; then
    while mounted "$t" && ours $u "$t"; do umount -l "$t" || break; done
    ours $u "$t" && { say "! could not unmount $t"; return 1; }
  else
    s=$u/files$t; ctx=$(ls -Z "$t" 2>/dev/null | awk '{print $1}'); [ -n "$ctx" ] && chcon "$ctx" "$s"
    ours $u "$t" || mount -o bind "$s" "$t" || { say "! mount failed: $t"; return 1; }
  fi
  restart_msg; restart "$P"; pending_note; say "- DONE"
}
# delete one file from a mod or overlay ($1, $2 path). If it is in use now it is unmounted first (camera restart).
file_del() {
  u=$1; t=$2; f=$u/files.off
  if [ "$(state $u)" = on ] && [ -f "$t" ] && { ours $u "$t" || inj_from $u "$t"; }; then file_set $u "$t" off || return 1; fi
  rm -f "$u/files$t"; d=${t%/*}
  while [ -n "$d" ] && rmdir "$u/files$d" 2>/dev/null; do d=${d%/*}; done
  if [ -f $f ]; then grep -vxF "$t" $f > $f.n; mv $f.n $f; [ -s $f ] || rm -f $f; fi
  rm -f $u/.sizekb; new_reset $u; ID=$(prop_of $u id); say "- $(uname_of $u): ${t##*/} deleted"
}
ov_toggle() { if [ "$(state $1)" = on ]; then ov_off $1; else ov_on $1; fi; }

# ---- camera modules of this phone: persist.vendor.camera.modulenameN.info holds the sensor module file name
# with every byte shifted by +1. Output: "<index> <base>", base = <device>_<vendor>_<sensor>_<position>_<i|ii>
cam_modules() {
  for _n in 0 1 2 3 4 5 6 7; do
    _r=$(getprop persist.vendor.camera.modulename$_n.info); [ -n "$_r" ] || continue
    _d=$(printf '%s' "$_r" | od -An -tu1 | awk '{ for (i = 1; i <= NF; i++) if ($i > 32) printf "%c", $i - 1 }')
    _b=${_d##*/}; _b=${_b%.bin}; _b=${_b##*.}
    case "$_b" in *_*_*_*_*) echo "$_n $_b";; esac
  done
}
# a mod file made for another module vendor -> this phone's file name for the same sensor and position
# e.g. com.qti.tuned.nezha_ofilm_ovx10500u_wide_ii.bin -> com.qti.tuned.nezha_semco_ovx10500u_wide_i.bin (on a Semco phone)
CAMMODS=
adapt_name() {
  [ "$(cset CT_ADAPT 1)" = 1 ] || return 0
  [ -n "$CAMMODS" ] || CAMMODS=$(cam_modules | awk '{print $2}' | tr '\n' ' ')
  _f=$1; _x=${_f##*.}; _s=${_f%.*}; _t=${_s##*.}
  case "$_t" in *_*_*_*_*) ;; *) return 0;; esac
  _dev=${_t%%_*}; _r=${_t#*_}; _ven=${_r%%_*}; _r=${_r#*_}; _sen=${_r%%_*}; _r=${_r#*_}; _pos=${_r%%_*}
  for _m in $CAMMODS; do
    case "$_m" in "${_dev}_"*"_${_sen}_${_pos}_"*)
      [ "$_m" = "$_t" ] && return 0
      echo "${_s%$_t}$_m.$_x"; return 0;;
    esac
  done
}
adapt_tree() {   # $1 = a files/ folder (mirror of the partitions): rename files made for another module vendor
  find "$1" -type f 2>/dev/null | while IFS= read -r _p; do
    _bn=${_p##*/}; _nn=$(adapt_name "$_bn"); [ -n "$_nn" ] || continue
    _t=${_p#$1}; _nt=${_t%/*}/$_nn
    if [ -e "${_p%/*}/$_nn" ]; then echo "  ↻ $_bn: the mod also has $_nn - kept as it is"; continue; fi
    [ -f "$_nt" ] || { echo "  ⚠ $_bn: $_nn is not on this ROM - kept as it is"; continue; }
    mv "$_p" "${_p%/*}/$_nn" && echo "  ↻ $_bn -> $_nn (this phone's module)"
  done
}
