#!/usr/bin/env bash
# camtoggle_convert.sh v3 - turns a camera mod zip (Magisk/KSU module that only replaces files) into a
# "camtoggle" module: files mounted / unmounted with the action button, no reboot.
# Output: <mod>_camtoggle.zip - flash it in KernelSU/Magisk, or import it in the camtoggle manager
# Usage: camtoggle_convert.sh <mod.zip> [new_id] [new_name]
# Termux: pkg install zip unzip
set -e
IN=$1; [ -f "$IN" ] || { echo "usage: $0 <mod.zip> [new_id] [new_name]"; exit 1; }
for b in unzip zip; do command -v $b >/dev/null || { echo "! missing '$b' (pkg install $b)"; exit 1; }; done
W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
unzip -q "$IN" -d "$W/src"
S=$W/src; O=$W/out; mkdir -p "$O/files"
[ -f "$S/module.prop" ] || { echo "! no module.prop in the zip"; exit 1; }
gp() { sed -n "s/^$1=//p" "$S/module.prop" | head -1 | tr -d '\r'; }
OID=$(gp id); ONAME=$(gp name); OVER=$(gp version); OVC=$(gp versionCode); OAUTH=$(gp author)
NID=${2:-${OID}_toggle}; NNAME=${3:-"camtoggle // $ONAME"}
case "$NID" in *[!A-Za-z0-9._-]*|"") echo "! invalid id '$NID'"; exit 1;; esac
WARN=()
warn() { WARN+=("$*"); }
[ "$OID" = example ] || [ "$OID" = stockmod ] && [ -z "$2" ] && warn "original id '$OID' is generic - pass a new_id (2nd argument)"

# ---- files: root/<part>/... and system/{vendor,odm,product,system_ext}/... -> files/<part>/...
if [ -d "$S/root" ]; then
  for p in "$S/root"/*; do [ -d "$p" ] || continue; mkdir -p "$O/files/${p##*/}"; cp -a "$p/." "$O/files/${p##*/}/"; done
fi
if [ -d "$S/system" ]; then
  for p in "$S/system"/*; do
    [ -e "$p" ] || continue; n=${p##*/}
    case $n in
      vendor|odm|product|system_ext) mkdir -p "$O/files/$n"; cp -a "$p/." "$O/files/$n/";;
      *) mkdir -p "$O/files/system"; cp -a "$p" "$O/files/system/";;
    esac
  done
fi
# ---- checks: what a bind mount cannot do
for d in root system; do
  [ -d "$S/$d" ] || continue
  r=$(cd "$S/$d" && find . -name .replace | sed 's|^\./||; s|/\.replace$||')
  [ -n "$r" ] && for x in $r; do warn "$d/$x/.replace (replace the whole folder) - NOT supported, only the files inside are mounted"; done
  l=$(cd "$S/$d" && find . -type l | sed 's|^\./||')
  [ -n "$l" ] && for x in $l; do warn "symlink $d/$x - NOT supported (skipped)"; done
  c=$(cd "$S/$d" && find . \( -type c -o -type b -o -type p \) | sed 's|^\./||')
  [ -n "$c" ] && for x in $c; do warn "whiteout/special file $d/$x (delete) - NOT supported"; done
done
find "$O/files" \( -name .replace -o -type l -o -type c -o -type b -o -type p \) -exec rm -f {} + 2>/dev/null || true
if [ -f "$S/customize.sh" ]; then
  if grep -Eq '^[[:space:]]*(REPLACE|REMOVE)=["'"'"']?[^"'"'"'[:space:]]' "$S/customize.sh"; then
    warn "customize.sh sets REPLACE= / REMOVE= (replace or delete folders) - NOT supported"; fi
  extra=$(grep -v '^[[:space:]]*#' "$S/customize.sh" | grep -v '^[[:space:]]*$' | \
    grep -Ev '^[[:space:]]*(\. .*kitsune\.sh"?|check_if_need_kitsune|check_valid_module|REQUIRED_KITSUNE_MAGISK=.*|SKIPUNZIP=0|REPLACE=""|REMOVE="")[[:space:]]*$' || true)
  [ -n "$extra" ] && { cp "$S/customize.sh" "$O/orig_customize.sh"; warn "customize.sh has its own install logic - saved as orig_customize.sh, NOT run: check it"; }
fi
for e in "$S"/* "$S"/.[!.]*; do
  [ -e "$e" ] || continue; n=${e##*/}
  case "$n" in
    META-INF|module.prop|customize.sh|kitsune.sh|root|system|early-mount|zygisk|sepolicy.rule|system.prop|\
    post-fs-data.sh|service.sh|action.sh|uninstall.sh|boot-completed.sh|post-mount.sh|skip_mount|update.json|\
    *.md|*.MD|*.txt|LICENSE*|README*|changelog*|CHANGELOG*|*.dctl|*.png|*.jpg) ;;
    *) warn "'$n' is outside root/ and system/ - not mounted (scripts of the original may use it)";;
  esac
done
find "$O/files" -type d -empty -delete 2>/dev/null || true
mkdir -p "$O/files"; NF=$(find "$O/files" -type f | wc -l)

# ---- things this base does not convert
if [ -d "$S/early-mount" ] && [ -n "$(find "$S/early-mount" -type f ! -name example.rc)" ]; then
  warn "early-mount/ has files (Kitsune pre-init) - NOT converted"; fi
[ -d "$S/zygisk" ] && [ -n "$(find "$S/zygisk" -type f)" ] && warn "zygisk/ has libraries - NOT converted"
real() { [ -f "$1" ] && grep -v '^[[:space:]]*#' "$1" | grep -v '^#!/' | grep -q '[^[:space:]]'; }
for s in post-fs-data.sh service.sh action.sh uninstall.sh boot-completed.sh post-mount.sh; do
  real "$S/$s" && { cp "$S/$s" "$O/orig_$s"; warn "$s has its own logic - saved as orig_$s, NOT run: port it by hand"; }
done
if real "$S/sepolicy.rule"; then cp "$S/sepolicy.rule" "$O/sepolicy.rule"; warn "sepolicy.rule kept (always loaded, also when OFF)"; fi
if [ -f "$S/system.prop" ]; then grep -v '^[[:space:]]*#' "$S/system.prop" | tr -d '\r' | grep '=' > "$O/props" || true; fi
[ -s "$O/props" ] || rm -f "$O/props"
if [ "$NF" = 0 ]; then
  echo "! no files to mount (nothing in root/ or system/) - this mod is not a file-replacement mod, not converted"
  for w in "${WARN[@]}"; do echo "   ! $w"; done; exit 1
fi
BOOTMOUNT=1
if [ -n "$(find "$O/files" -path '*/hw/*' -type f)" ]; then
  BOOTMOUNT=0; warn "replaces HAL libs in */hw/ - not mounted at boot (every boot starts OFF). Edit camtoggle.conf BOOTMOUNT=1 to change"; fi

# ---- module.prop, config, marker
cat > "$O/module.prop" <<EOF
id=$NID
name=$NNAME
version=${OVER:-v1}
versionCode=${OVC:-1}
author=${OAUTH:-unknown}
description=[⚪ OFF]\nAction button: ON/OFF without reboot. Also importable in the camtoggle manager.
EOF
echo "$OID" > "$O/orig_id"
cat > "$O/camtoggle.conf" <<EOF
# 1 = mount again at boot if it was ON, 0 = every boot starts OFF
BOOTMOUNT=$BOOTMOUNT
# apps force-stopped on each switch
CAMPKGS="com.android.camera com.motioncam.pro com.motioncam.pro.labs"
EOF
touch "$O/.camtoggle"

DEV=$(getprop ro.product.device 2>/dev/null || true)
jq() { printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g'; }
cat > "$O/camtoggle.json" <<EOF
{
  "id": "$(jq "$NID")",
  "name": "$(jq "$NNAME")",
  "version": "$(jq "${OVER:-v1}")",
  "author": "$(jq "$OAUTH")",
  "orig_id": "$(jq "$OID")",
  "device": "$(jq "$DEV")",
  "notes": ""
}
EOF

# ---- scripts: shared engine + module entry points
cat > "$O/common.sh" <<'CT_EOF'
# camtoggle engine - shared by every camtoggle module, pack and the manager.
# A "unit" is a folder with module.prop, files/ (mirror of /odm, /vendor, ...), state, props, camtoggle.conf, .camtoggle
# Units: /data/adb/modules/*/.camtoggle (modules) and /data/adb/camtoggle/packs/*/.camtoggle (manager packs)
# Overlays: /data/adb/camtoggle/overlays/<base id>/<overlay>/.ctoverlay - a few files mounted on top of an ON unit
CT_ENGINE_VER=7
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
mounted() { grep -q " $1 " /proc/self/mounts; }
# our file is what is visible at the target: a bind mount shows the same device:inode (no need to read big files)
ours() { [ "$(stat -Lc %d:%i "$1/files$2" 2>/dev/null)" = "$(stat -Lc %d:%i "$2" 2>/dev/null)" ]; }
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
  secs=6; [ -f $CT_HOME/settings.conf ] && . $CT_HOME/settings.conf; secs=${CT_NOTIFY_SECS:-$secs}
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
  ID=$(prop_of $1 id); n=0
  for t in $(targets $1); do
    s=$1/files$t
    [ -f "$t" ] || { say "! skip $t (not on this ROM)"; continue; }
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
  if [ -f $1/.camtoggle ]; then for _ov in $(overlays_of $1); do [ "$(state $_ov)" = on ] && umount_mod $_ov; done; fi
  ID=$(prop_of $1 id)
  for t in $(targets $1); do while mounted "$t" && ours $1 "$t"; do umount -l "$t" || break; done; done
  props_off $1; echo off > $1/state
  log "OFF: files unmounted"; prog umount $(prop_of $1 name | sed -e 's/ *(toggle)$//' -e 's|^camtoggle // ||')
}
files_ok() { for t in $(targets $1); do [ -f "$t" ] || continue; ours $1 "$t" || return 1; done; return 0; }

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
    pgrep -f 'camera\.provider|media\.c2|codec2' 2>/dev/null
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
# restart modes: full = camera provider + codec2 + any process using a mod lib (default)
#                camera = no codec2/media services (a running screen recording survives); none = files only
RS_SKIPPED=0
restart() {   # $1 = pid list from find_pids, $2 = force a mode
  mode=${2:-$(cset CT_RESTART full)}; RS_SKIPPED=0; prog restart $mode
  if [ -s $CT_HOME/.kept ]; then   # set by find_pids: other processes keep the old library until a reboot.
    # Not "pending": Restart now never restarts them either, so it would only ask again and again
    log "not restarted (not camera / media, they keep the old library until a reboot): $(sort -u $CT_HOME/.kept | cut -c1-40 | tr '\n' ',' | sed 's/,$//')"
  fi; rm -f $CT_HOME/.kept
  if [ "$mode" = none ]; then
    [ -n "$1" ] && { RS_SKIPPED=1; touch $CT_HOME/.pending 2>/dev/null; }; log "restart skipped (mode none)"; return 0
  fi
  for a in $CAMPKGS_DEF $(for m in $(units); do conf_of $m CAMPKGS; done | tr ' ' '\n' | sort -u); do
    am force-stop $a >/dev/null 2>&1
  done
  for p in $1; do
    c=$(cmdl $p); [ -n "$c" ] || continue
    if [ "$mode" = camera ]; then
      case "$c" in *camera.provider*) ;; *) RS_SKIPPED=1; log "restart skipped (camera only): ${c%% *}"; continue;; esac
    fi
    log "restart pid $p: $c"; kill $p 2>/dev/null
  done
  if [ $RS_SKIPPED = 1 ]; then touch $CT_HOME/.pending 2>/dev/null; elif [ "$mode" = full ]; then rm -f $CT_HOME/.pending; fi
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

ct_on() {   # $1 = unit
  u=$1; N=$(uname_of $u); ID=$(prop_of $u id)
  usable $u || { say "! $N is disabled or removed in the root manager"; return 1; }
  had=$(prov); P=$(find_pids)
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
  label $u "🟢 ON"; notify "🟢 $N ON" "Mod files live."
  pending_note; say "- ON"
}
ct_off() {
  u=$1; N=$(uname_of $u); ID=$(prop_of $u id)
  P=$(find_pids); say "- $N: OFF (stock files)"
  umount_mod $u; restart "$P"; [ "$(cset CT_RESTART full)" = none ] || sleep 1
  label $u "⚪ OFF"; notify "⚪ $N OFF" "Stock camera files."
  pending_note; say "- OFF"
}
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
        rm -f $_ov/props.orig; mount_mod $_ov; files_ok $_ov || { umount_mod $_ov; log "boot: overlay failed -> OFF"; }
      done
    else umount_mod $u; label $u "⚠️ FAILED at boot - see log"; fi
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
  had=$(prov); P=$(find_pids)
  bon=; if [ "$(state $b)" != on ]; then   # overlay switched on with its mod off: the mod goes on too (one camera restart for both)
    for x in $(units); do [ "$x" != "$b" ] && [ "$(state $x)" = on ] && { say "- $(uname_of $x): OFF (only one mod ON)"; prog off $(uname_of $x); umount_mod $x; label $x "⚪ OFF"; }; done
    ID=$(prop_of $b id); say "- $(uname_of $b): ON (needed by the overlay)"; prog base $(uname_of $b)
    mount_mod $b
    files_ok $b || { say "! not every file of the mod is in place - back to stock"; umount_mod $b; restart "$P"; label $b "⚠️ FAILED - see log"; return 1; }
    label $b "🟢 ON"; bon=$b
  fi
  targets $o | sort > /data/local/tmp/.ct_ov.t
  for x in $(overlays_of $b); do   # overlays replacing the same files cannot be ON together
    [ "$x" = "$o" ] && continue; [ "$(state $x)" = on ] || continue
    [ -n "$(targets $x | grep -Fxf /data/local/tmp/.ct_ov.t | head -1)" ] && { say "- overlay $(prop_of $x name): OFF (same files)"; umount_mod $x; }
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
  pending_note; say "- ON"
}
ov_off() {
  o=$1; N=$(prop_of $o name); ID=$(prop_of $o id)
  P=$(find_pids); say "- overlay $N: OFF"
  umount_mod $o; restart "$P"; [ "$(cset CT_RESTART full)" = none ] || sleep 1
  pending_note; say "- OFF"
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
CT_EOF
cat > "$O/action.sh" <<'CT_EOF'
#!/system/bin/sh
case $0 in */*) D=${0%/*};; *) D=.;; esac; MODDIR=$(cd "$D" && pwd)
# run in init's mount namespace, so the camera provider and codec HAL see the bind mounts
if [ -z "$CT_NS" ] && [ "$(readlink /proc/self/ns/mnt)" != "$(readlink /proc/1/ns/mnt)" ] && nsenter -t 1 -m -- true 2>/dev/null; then
  CT_NS=1 exec nsenter -t 1 -m -- /system/bin/sh "$MODDIR/action.sh" "$@"
fi
. $MODDIR/common.sh
ct_toggle $MODDIR
CT_EOF
cat > "$O/post-fs-data.sh" <<'CT_EOF'
#!/system/bin/sh
MODDIR=${0%/*}; MODDIR=$(cd "$MODDIR" && pwd)
. $MODDIR/common.sh
ct_boot $MODDIR
CT_EOF
cat > "$O/service.sh" <<'CT_EOF'
#!/system/bin/sh
MODDIR=${0%/*}; MODDIR=$(cd "$MODDIR" && pwd)
. $MODDIR/common.sh
ct_bootcheck &
until [ "$(getprop sys.boot_completed)" = 1 ]; do sleep 2; done
# disabled / removed in the root manager while ON -> back to stock without a reboot
( while true; do
    if [ "$(state $MODDIR)" = on ] && ! usable $MODDIR; then
      P=$(find_pids); umount_mod $MODDIR; restart "$P"; label $MODDIR "⚪ OFF"; log "disabled in the root manager -> OFF"
    fi
    sleep 5
  done ) &
CT_EOF
cat > "$O/uninstall.sh" <<'CT_EOF'
#!/system/bin/sh
n=0; for m in /data/adb/modules/* /data/adb/camtoggle/packs/*; do [ -f $m/.camtoggle ] && [ ! -f $m/remove ] && n=$((n+1)); done
[ $n = 0 ] && [ ! -d /data/adb/modules/camtoggle-manager ] && rm -f /data/local/tmp/camtoggle.log /data/local/tmp/camtoggle.log.old
CT_EOF
cat > "$O/customize.sh" <<'CT_EOF'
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
for f in $(cd $MODPATH/files && find . -type f | sed 's|^\.||'); do
  [ -f "$f" ] || ui_print "! $f does not exist on this ROM - it will be skipped"
done
set_perm_recursive $MODPATH 0 0 0755 0644
ui_print "- Tap the action button (KernelSU / Magisk 28+) to switch ON / OFF"
[ -d /data/adb/modules/camtoggle-manager ] && ui_print "- camtoggle manager found: also controlled from its WebUI"
CT_EOF

cat > "$O/README.txt" <<'CT_EOF'
camtoggle mod - switch this camera mod ON / OFF without rebooting
Telegram: t.me/XiaomiUltraCam

Two ways to use this zip:
  1. Flash it in KernelSU / Magisk 28+ and reboot. Tap the module's
     action button to switch it ON / OFF (the camera restarts by itself).
  2. Or import it in the camtoggle manager (IMPORT tab): no reboot, a
     WebUI, overlays and more. Don't do both.

Requirements: root (KernelSU / KernelSU Next / SukiSU / APatch / Magisk 28+),
Android 11+, and a mod made for your phone and ROM.
Only one camtoggle mod is ON at a time. Files the ROM doesn't have are
skipped. Turning the module off in the root manager goes back to stock.
CT_EOF
mkdir -p "$O/META-INF/com/google/android"
echo '#MAGISK' > "$O/META-INF/com/google/android/updater-script"
cat > "$O/META-INF/com/google/android/update-binary" <<'CT_EOF'
#!/sbin/sh
umask 022
ui_print() { echo "$1"; }
OUTFD=$2
ZIPFILE=$3
[ -f /data/adb/magisk/util_functions.sh ] || { echo "! Magisk/KernelSU install only"; exit 1; }
. /data/adb/magisk/util_functions.sh
install_module
exit 0
CT_EOF

# ---- pack
BASE="$(cd "$(dirname "$IN")" && pwd)/$(basename "${IN%.zip}")"
OUT="${BASE}_camtoggle.zip"
rm -f "$OUT"; (cd "$O" && zip -qr9 "$OUT" .)

echo "== $OUT  (flash it, or import it in the camtoggle manager)"
echo "   id: $NID   name: $NNAME   original id: $OID   files: $NF   boot mount: $BOOTMOUNT"
(cd "$O/files" && find . -type f | sed 's|^\.|   -> |' | sort)
[ -s "$O/props" ] && sed 's/^/   prop: /' "$O/props"
if [ ${#WARN[@]} -gt 0 ]; then echo "== warnings"; for w in "${WARN[@]}"; do echo "   ! $w"; done; fi
