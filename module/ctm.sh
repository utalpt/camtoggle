#!/system/bin/sh
# ctm.sh - camtoggle manager backend (called by the WebUI and by action.sh). JSON out for list/info/files/scan.
case $0 in */*) D=${0%/*};; *) D=.;; esac; MDIR=$(cd "$D" && pwd)
case "$1" in sensors|stamp|tilestat|peek|browse|log|jobstat|jobcancel|jobclean|scan|info|list|settings|set|cammods) CT_NS=1;; esac
if [ -z "$CT_NS" ] && [ "$(readlink /proc/self/ns/mnt)" != "$(readlink /proc/1/ns/mnt)" ] && nsenter -t 1 -m -- true 2>/dev/null; then
  CT_NS=1 exec nsenter -t 1 -m -- /system/bin/sh "$MDIR/ctm.sh" "$@"
fi
. $MDIR/common.sh
T=/data/local/tmp/.ctm; mkdir -p $T $PACKS
# one change at a time: two commands at once (a removal started twice, the WebUI reading the tiles during an import) shared
# the same temp files and could leave the tiles list empty. ct_lock [try]: waits up to 60 s, "try" gives up at once.
LK=$CT_HOME/.lock
ct_lock() {
  _w=0
  while ! mkdir $LK 2>/dev/null; do
    _p=$(cat $LK/pid 2>/dev/null)
    if [ -n "$_p" ] && [ ! -d /proc/$_p ]; then rm -rf $LK; continue; fi   # its owner is gone
    [ "$1" = try ] && return 1
    _w=$((_w + 1)); [ $_w -gt 15 ] && [ -z "$_p" ] && { rm -rf $LK; continue; }   # killed before it wrote its pid
    [ $_w -gt 300 ] && { echo "! another camtoggle command is still running - try again"; exit 1; }
    sleep 0.2
  done
  echo $$ > $LK/pid; trap '[ "${BASHPID:-$$}" = $$ ] && rm -rf $LK' EXIT; trap 'exit 1' HUP INT TERM
}
case "$1" in import|ovimport|remove|ovremove|delmissing|filedel|tileset|tileadd|tilemove|tileorder|tilewhere|tileicon|tiledel|tilefill|tilesync|nomodsgo) ct_lock;; esac
BB=; for b in /data/adb/ksu/bin/busybox /data/adb/magisk/busybox /data/adb/ap/bin/busybox; do [ -x $b ] && BB=$b && break; done
UNZIP="unzip"; command -v unzip >/dev/null 2>&1 || UNZIP="$BB unzip"
# quick scan: the usual places for mods (Browse storage reaches everything else). Zips over 1 GB (ROMs, backups) are skipped.
SCANDEF="/sdcard/Download|/sdcard/Download/Telegram|/sdcard/camtoggle"   # Settings → Mods folders can replace it (| separated)

alive() { [ -n "$1" ] && [ -d /proc/$1 ] && ! grep -q ') Z ' /proc/$1/stat 2>/dev/null; }
j() { printf '%s' "$1" | awk 'BEGIN{ORS=""} {gsub(/\\/,"\\\\"); gsub(/"/,"\\\""); gsub(/\t/," "); gsub(/\r/,""); if (NR>1) printf "\\n"; print}'; }
valid() { for m in $(units); do [ "$m" = "$1" ] && return 0; done; echo "! unknown mod: $1"; exit 1; }
tvalid() { case "$1" in sensor:*) [ -n "$(sm_get "${1#sensor:}")" ] || { echo "! unknown sensor mode"; exit 1; };; *) validany "$1";; esac; }
validany() { for m in $(units) $(all_overlays); do [ "$m" = "$1" ] && return 0; done; echo "! unknown mod: $1"; exit 1; }
# ---- sensor modes: one at a time, and never with a mod (most mods break with a forced sensor mode): setting one
# turns the mods off first, a mod going ON drops it (sm_drop). A mode marked "with mods" (sm_coexist) skips both. A debug prop read by the camera provider when it starts,
# chosen like ModTileManager does: Qualcomm (CamX) vendor.debug.camera.overrideForceSensorMode, MediaTek
# vendor.debug.cameng.force_sensormode. Not kept across reboots.
[ -n "$(getprop ro.vendor.mediatek.platform)" ] && SMPROP=vendor.debug.cameng.force_sensormode || SMPROP=vendor.debug.camera.overrideForceSensorMode
sm_dev() { getprop ro.product.device; }
sm_list() { d=$(sm_dev); grep -v '^#' $MDIR/sensor_modes.txt 2>/dev/null | awk -F'|' -v d="$d" '$1 == d { id = tolower($3); gsub(/[^a-z0-9]+/, "_", id); print id "|" $2 "|" $3 "|" $4 "|" $5 }'; }
sm_get() { sm_list | awk -F'|' -v i="$1" '$1 == i'; }   # id|value|name|lens|flags
sm_co() { grep -qx "$1" $CT_HOME/sm_coexist 2>/dev/null; }   # this sensor mode may stay with a mod ON (rare cases)
sm_cur() { c=$(cat $CT_HOME/sensor 2>/dev/null); [ -n "$c" ] && [ "$(getprop $SMPROP)" = "$(sm_get "$c" | cut -d'|' -f2)" ] && echo "$c"; }
sm_apply() {   # $1 = mode id or "" (auto). Restarts the camera provider only.
  ID=sensor; old=$(sm_cur); P=$(prov); FULL=
  if [ -n "$1" ]; then
    e=$(sm_get "$1"); [ -n "$e" ] || { say "! unknown sensor mode: $1"; return 1; }
    v=$(echo "$e" | cut -d'|' -f2); n=$(echo "$e" | cut -d'|' -f3); f=$(echo "$e" | cut -d'|' -f5)
    say "- sensor mode: $n (mode $v)"
    case "$f" in *raw55*)   # more hidden RAW streams; the previous value comes back when the mode is turned off
      [ -f $CT_HOME/sensor.raw ] || echo "x$(getprop persist.vendor.camera.maxRAWSizes)" > $CT_HOME/sensor.raw
      $RP persist.vendor.camera.maxRAWSizes 55; prog raw 55;;
    *) sm_rawback;; esac
    $RP $SMPROP "$v"; echo "$1" > $CT_HOME/sensor
    # mods OFF first (unless this mode is marked "with mods"): the stock camera files with the forced mode. Their
    # files need every camera service restarted.
    sm_co "$1" || for o in $(units); do [ "$(state $o)" = on ] || continue
      say "- $(uname_of $o): OFF (mods and sensor modes don't mix)"; prog off $(uname_of $o); umount_mod $o; label $o "⚪ OFF"; P=$(find_pids); FULL=1
    done; ID=sensor
  else
    say "- sensor mode: auto"
    $RP --delete $SMPROP >/dev/null 2>&1 || $RP $SMPROP ""; rm -f $CT_HOME/sensor; sm_rawback
  fi
  if [ -n "$FULL" ]; then restart "$P"; else restart "$P" camera; fi; RS_SKIPPED=0; rm -f $CT_HOME/.pending.sm
  if [ -n "$1" ] && [ "$(cset CT_CHECK auto)" != off ]; then
    if ! provider_stable "$P"; then
      say "! camera provider crashing with this sensor mode - back to auto"
      $RP --delete $SMPROP >/dev/null 2>&1 || $RP $SMPROP ""; rm -f $CT_HOME/sensor; sm_rawback; restart "$(prov)" camera; return 2
    fi
  fi
  say "- DONE"
}
sm_rawback() { [ -f $CT_HOME/sensor.raw ] || return 0; o=$(cut -c2- $CT_HOME/sensor.raw)
  if [ -n "$o" ]; then $RP persist.vendor.camera.maxRAWSizes "$o"; else $RP --delete persist.vendor.camera.maxRAWSizes >/dev/null 2>&1; fi
  rm -f $CT_HOME/sensor.raw; }
# quick settings tiles: $CT_HOME/tiles.conf = one mod / overlay dir per line, line N = tile N. The app has TMAX tiles;
# only the first N are enabled (pm), so quick settings → edit lists just the tiles in use
TMAX=50
tile_list() { [ -f $CT_HOME/tiles.conf ] && grep -v '^$' $CT_HOME/tiles.conf | sed 's/^[0-9]*=//'; }   # (old k=dir format read too)
tile_dir() { tile_list | sed -n "${1}p"; }
# drop tiles whose mod / overlay is gone (removed here, or its module uninstalled), and their icons
tile_prune() {
  [ -f $CT_HOME/tiles.conf ] || return 0
  tile_list | while IFS= read -r d; do case "$d" in sensor:*) echo "$d";; *) [ -d "$d" ] && echo "$d";; esac; done > $T/tp.t
  [ "$(wc -l < $T/tp.t)" = "$(tile_list | wc -l)" ] && { rm -f $T/tp.t; return 0; }
  log "tiles: $(tile_list | wc -l) -> $(wc -l < $T/tp.t) (their mod or overlay is gone)"
  tile_save $T/tp.t
  [ -f $CT_HOME/tile_icons ] && { while IFS="$(printf '\t')" read -r k i; do case "$k" in sensor:*) ;; *) [ -d "$k" ] || continue;; esac
    printf '%s\t%s\n' "$k" "$i"; done < $CT_HOME/tile_icons > $T/ti.t; mv -f $T/ti.t $CT_HOME/tile_icons; }
}
# tile icons, kept per mod / overlay / sensor mode (so they follow it when tiles move): $CT_HOME/tile_icons = dir<TAB>icon
TICONS="camera video crop default isz tele mp lens aperture sensor raw hdr log film night sun person"
tile_icon() { awk -F'\t' -v k="$1" '$1 == k { print $2; exit }' $CT_HOME/tile_icons 2>/dev/null; }
# where a tile shows: both (default) | qs (quick settings only) | widget (home screen widget only) - WebUI tiles list
tile_where() { _w=$(awk -F'\t' -v k="$1" '$1 == k { print $2; exit }' $CT_HOME/tile_where 2>/dev/null); echo "${_w:-both}"; }
tile_save() { mv -f $1 $CT_HOME/tiles.conf; tile_sync; }
# a new mod / overlay gets its own tile (WebUI Settings → Quick settings tiles no longer needed): appended when there is a
# free slot and no tile has it yet. tile_auto <dir> [old dir...]: a tile of an old dir (a module now replaced by a pack,
# or by its camtoggle module) switches the new one instead
# with root the tile also goes straight into the quick settings grid (secure setting sysui_qs_tiles, read live by
# SystemUI): qs_add <slot> puts custom(com.camtoggle.tiles/.T<slot>) after the last camtoggle tile there (else before "edit")
qs_add() {   # qs_add <slot>...
  pm path com.camtoggle.tiles >/dev/null 2>&1 || return 0
  _s=; for _k in "$@"; do [ "$(tile_where "$(tile_dir $_k)")" = widget ] || _s="$_s $_k"; done   # not the widget-only ones
  [ -n "$_s" ] || return 0; _try=0
  # SystemUI can rewrite the list right after the tile's component is enabled (pm enable): wait for it, write,
  # check a second later and write again if it was overwritten
  sleep 1
  while :; do
    _l=$(settings get secure sysui_qs_tiles 2>/dev/null)
    case "$_l" in ''|null) log "quick settings: no sysui_qs_tiles list on this system - tile$_s not added to the grid"; return 0;; esac
    _m=; for _k in $_s; do case ",$_l," in *",custom(com.camtoggle.tiles/.T$_k),"*) ;; *) _m="$_m${_m:+,}custom(com.camtoggle.tiles/.T$_k)";; esac; done
    [ -n "$_m" ] || { [ $_try -gt 0 ] && log "quick settings: tile$_s in the grid"; return 0; }
    [ $_try -lt 3 ] || { log "quick settings: still not in the grid: $_m - SystemUI keeps its own list"; return 0; }
    _try=$((_try + 1))
    _v=$(echo "$_l" | awk -v c="$_m" -F, '{ for (i = 1; i <= NF; i++) if (index($i, "custom(com.camtoggle.tiles/") == 1) last = i
      at = last; if (!at) { for (i = 1; i <= NF; i++) if ($i == "edit") at = i - 1; if (!at) at = NF }
      o = ""; if (at == 0) o = c; for (i = 1; i <= NF; i++) { o = o (o == "" ? "" : ",") $i; if (i == at) o = o "," c } print o }')
    [ -n "$_v" ] || { log "quick settings: could not build the new list"; return 0; }
    _e=$(settings put secure sysui_qs_tiles "$_v" 2>&1) || log "quick settings: write failed: $_e"
    log "quick settings: written to the grid (try $_try): $_m"; sleep 1
  done
}
tile_auto() {
  _new=$1; shift
  for _old in "$@"; do
    [ -n "$_old" ] && [ "$_old" != "$_new" ] && tile_list | grep -qxF "$_old" || continue
    if tile_list | grep -qxF "$_new"; then tile_list | grep -vxF "$_old" > $T/ta.t; else tile_list | awk -v o="$_old" -v n="$_new" '$0 == o { print n; next } { print }' > $T/ta.t; fi
    tile_save $T/ta.t; say "- its tile now switches this one"
  done
  tile_list | grep -qxF "$_new" && return 0
  _n=$(tile_list | wc -l); [ "$_n" -lt $TMAX ] || { say "- no free tile (max $TMAX): add one in Settings → Quick settings tiles"; return 0; }
  { tile_list; echo "$_new"; } > $T/ta.t; tile_save $T/ta.t; qs_add $((_n + 1)); say "- tile $((_n + 1)) added to quick settings"
}
tile_sync() {   # enable component Tk for each slot shown in quick settings, disable the rest - only those that change
  pm path com.camtoggle.tiles >/dev/null 2>&1 || return 0
  want=; k=0; tile_list > $T/ts.t
  while IFS= read -r d; do k=$((k + 1)); [ "$(tile_where "$d")" = widget ] || want="$want $k"; done < $T/ts.t; rm -f $T/ts.t
  want="$want "
  o=$(cat $CT_HOME/.tiles_on 2>/dev/null)   # the slots enabled last time (older builds: a count, slots 1..n)
  case "$o" in ''|x) o=x;; *' '*) ;; *[!0-9]*) o=x;; *) o=" $(seq -s ' ' 1 $o 2>/dev/null) ";; esac
  k=0; while [ $k -lt $TMAX ]; do k=$((k + 1))
    case "$want" in *" $k "*) w=enable;; *) w=disable;; esac
    case "$o" in x) ch=1;; *" $k "*) [ $w = enable ] && ch=0 || ch=1;; *) [ $w = disable ] && ch=0 || ch=1;; esac
    [ $ch = 1 ] && pm $w com.camtoggle.tiles/com.camtoggle.tiles.T$k >/dev/null 2>&1
  done
  echo "$want" > $CT_HOME/.tiles_on
}
# tile lines for the app: slot<TAB>on|off|none<TAB>name<TAB>detail ("mod" or "+ base") ; slot 0 = stock (on when no mod
# is on, else its name = the mod that is on); T / TL = theme colors (dark / light) for the pill:
# bg accent on off fail text muted neon. $1 = only this slot (fast path for a tap). Kept cheap: no binder calls.
tile_stat() {
  any=; for m in $(units); do [ "$(cat $m/state 2>/dev/null)" = on ] && any=$(uname_of $m); done
  [ -n "$any" ] && printf '0\toff\t%s\t\n' "$any" || printf '0\ton\tstock\t\n'
  case "$(cset CT_THEME synthwave)" in
    acid) echo "T	#14141c	#e8ff47	#47ffaa	#6a6a8a	#ff47aa	#e0e0f0	#6a6a8a	1";;
    toxic) echo "T	#0d160f	#39ff14	#7dff5a	#5f8a66	#ff4d4d	#dcffe0	#5f8a66	1";;
    ultraviolet) echo "T	#120e2c	#7df9ff	#5dffb0	#706a9e	#ff5fa2	#ece9ff	#706a9e	1";;
    minimal) echo "T	#141417	#fafafa	#4ade80	#a1a1aa	#f87171	#e4e4e7	#a1a1aa	0"
             echo "TL	#ffffff	#18181b	#15803d	#71717a	#b91c1c	#27272a	#71717a	0";;
    default) echo "T	#181b22	#22d3ee	#4ade80	#9ca3af	#f87171	#e5e7eb	#9ca3af	0"
             echo "TL	#ffffff	#0e7490	#15803d	#6b7280	#dc2626	#1f2937	#6b7280	0";;
    *) echo "T	#0a0e20	#00f0ff	#39ff88	#6f87a8	#ff3b5c	#d8f6ff	#6f87a8	1";;
  esac
  echo "O	$(cset CT_PILL 92)"; echo "W	$(cset CT_PILLW 0)"   # opacity %, width % of the screen (0 = fit the text)   # pill background opacity, % (Settings → Quick settings tiles)
  k=0; tile_list > $T/tl.r.$$; [ -n "$1" ] || n=$TMAX
  while [ $k -lt ${n:-999} ]; do k=$((k + 1)); IFS= read -r d || { [ -n "$1" ] && break; d=; }
    [ -n "$1" ] && [ "$k" != "$1" ] && continue
    case "$d" in sensor:*) e=$(sm_get "${d#sensor:}")
      if [ -n "$e" ]; then printf '%s\t%s\t%s\tsensor\t%s\t%s\n' $k "$([ "$(sm_cur)" = "${d#sensor:}" ] && echo on || echo off)" "$(echo "$e" | cut -d'|' -f3)" "$(tile_icon "$d")" "$(tile_where "$d")"
      else printf '%s\tnone\t\t\n' $k; fi; [ -n "$1" ] && break; continue;; esac
    if [ -n "$d" ] && [ -f "$d/.camtoggle" ]; then x=$(uname_of $d); printf '%s\t%s\t%s\tmod\t%s\t%s\n' $k "$(state $d)" "${x:-${d##*/}}" "$(tile_icon "$d")" "$(tile_where "$d")"
    elif [ -n "$d" ] && [ -f "$d/.ctoverlay" ]; then bi=$(cat $d/base 2>/dev/null); b=
      for c in $MODS/$bi $PACKS/$bi; do [ -f $c/.camtoggle ] && b=$c; done; [ -n "$b" ] || b=$(base_of $d)
      printf '%s\t%s\t%s\t+ %s\t%s\t%s\n' $k "$(state $d)" "$(prop_of $d name)" "$(uname_of "$b")" "$(tile_icon "$d")" "$(tile_where "$d")"
    else printf '%s\tnone\t\t\n' $k; fi
    [ -n "$1" ] && break
  done < $T/tl.r.$$; rm -f $T/tl.r.$$
}
validov() { for m in $(all_overlays); do [ "$m" = "$1" ] && return 0; done; echo "! unknown overlay: $1"; exit 1; }
jfield() { [ -f $1/camtoggle.json ] && sed -n "s/^[[:space:]]*\"$2\"[[:space:]]*:[[:space:]]*\"\(.*\)\"[[:space:]]*,\{0,1\}[[:space:]]*$/\1/p" $1/camtoggle.json | head -1; }

# ---- ids and names of imported zips. Mod makers often ship every test build with the same module.prop id
# (George reuses one zip): when the id is already taken by a mod from another zip, or another zip in the mods
# folders has it too, the mod gets an id and a name made from the zip's file name instead.
zname() {   # the name shown for a mod from its zip: separators as spaces, no device prefix (X17U, nezha...)
  _b=${1##*/}; _b=${_b%.*}
  _n=$(printf '%s' "$_b" | sed 's/[_-]\{1,\}/ /g; s/  */ /g; s/^ //; s/ $//' | sed 's/^[Xx][0-9]\{1,\}[Uu] //; s/^[Nn][Ee][Zz][Hh][Aa] //')
  printf '%s' "${_n:-$_b}"
}
# a short id from the zip name: no device prefix (X17U, nezha...) and no version (V1, v1.1); $2 = 1 keeps the version
zslug() {
  _b=${1##*/}; _b=${_b%.*}
  _v=$(printf '%s' "$_b" | sed -n 's/.*[-_ .]\([vV][0-9][0-9._]*\)$/\1/p' | tr 'A-Z.' 'a-z_' | sed 's/_*$//')
  printf '%s' "$_b" | sed 's/[-_ .][vV][0-9][0-9._]*$//' | tr 'A-Z' 'a-z' | sed 's/[^a-z0-9]\{1,\}/ /g' | awk -v v="$_v" -v k="$2" '{
    o = ""; for (i = 1; i <= NF; i++) { t = $i
      if (t ~ /^x[0-9]+u$/ || t ~ /^[0-9]+u$/ || t == "nezha" || t == "xuanyuan" || t == "camtoggle" || t == "toggle") continue
      o = o (o == "" ? "" : "_") t }
    if (k == 1 && v != "") o = o (o == "" ? "" : "_") v
    print substr(o, 1, 60) }'
}
# pick_id <zip> <module.prop id> [scan list] -> "id|name rule|already imported from this zip (0/1)"
# name rule: 0 = the mod's own name, 1 = the zip's name, 2 = keep the name of the mod already imported from this zip
pick_id() {
  _f=$1; _p=$2; _c=${3:-$CT_HOME/.scancache}; _bn=${_f##*/}
  for _u in $PACKS/*; do [ -f $_u/.camtoggle ] && [ "$(cat $_u/source 2>/dev/null)" = "$_bn" ] && { echo "$(prop_of $_u id)|2|1"; return; }; done
  _g=0; case "$_p" in ""|example|stockmod|module|test) _g=1;; esac
  if [ $_g = 0 ]; then
    _x=0; [ -d "$PACKS/$_p" ] && _x=1
    if [ $_x = 0 ] && [ -f "$_c" ]; then   # another zip in the mods folders with the same id
      grep -F "\"id\":\"$_p\"" "$_c" 2>/dev/null | cut -d'|' -f2 | while IFS= read -r _o; do [ "$_o" != "$_f" ] && [ -f "$_o" ] && echo x; done | grep -q x && _x=1
    fi
    [ $_x = 0 ] && { echo "$_p|0|0"; return; }
  fi
  _s=$(zslug "$_f"); [ -n "$_s" ] || _s=$(printf '%s' "${_bn%.*}" | sed 's/[^A-Za-z0-9._-]/_/g' | cut -c1-60)
  _free() { [ ! -d "$PACKS/$1" ] && { [ $_g = 1 ] || [ "$1" != "$_p" ]; }; }
  if ! _free "$_s"; then
    _v=$(zslug "$_f" 1); [ "$_v" != "$_s" ] && _free "$_v" && { echo "$_v|1|0"; return; }
    _k=2; while ! _free "${_s}_$_k"; do _k=$((_k + 1)); done; _s=${_s}_$_k
  fi
  echo "$_s|1|0"
}
setmp() {   # setmp <dir> <id> [name]: id (and name) in a staged module.prop
  awk -v i="$2" -v n="$3" '/^id=/ { print "id=" i; next } /^name=/ && n != "" { print "name=" n; next } { print }' $1/module.prop > $1/mp.t && mv $1/mp.t $1/module.prop
}
# zip a folder with the tiles app's Java zip code (the phone has no zip tool): app_process runs it, the app needs no install
mkzip() {   # mkzip <folder> <out.zip>
  [ -f $MDIR/tiles.apk ] || { echo "! no tiles app in this build - the zip needs it"; return 1; }
  cp -f $MDIR/tiles.apk /data/local/tmp/ct-zip.apk && chmod 644 /data/local/tmp/ct-zip.apk
  CLASSPATH=/data/local/tmp/ct-zip.apk app_process /system/bin com.camtoggle.tiles.Zip "$1" "$2" 2>&1 | grep -v '^$' | tail -3
  _r=$?; rm -f /data/local/tmp/ct-zip.apk; [ -s "$2" ]
}
CONVD=/sdcard/camtoggle/converted   # zips made by ⧉ Module

# map the files of an unpacked zip ($1) into a files/ mirror ($2). Folder paths (odm/..., vendor/..., root/..., system/...)
# are used as they are; loose files are matched by name: first the mod's own files ($3, a list), then the camera folders
# of the ROM. Files made for another camera module vendor are renamed to this phone's (adapt_name).
map_files() {
  (cd "$1" && find . -type f | sed 's|^\./||') | while IFS= read -r rel; do
    case "$rel" in META-INF/*|module.prop|*.sh|*.md|*.MD|camtoggle.*|.camtoggle|props|system.prop|sepolicy.rule|orig_id|state|*.dctl|*.png|*.jpg|*.jpeg|*.apk) continue;; esac
    r=$rel
    case "$r" in files/*|root/*) r=${r#*/};; esac
    case "$r" in system/vendor/*|system/odm/*|system/product/*|system/system_ext/*) r=${r#system/};; esac
    bn=${r##*/}; nn=$(adapt_name "$bn"); [ -n "$nn" ] && say "  ↻ $bn -> $nn (this phone's module)"; [ -n "$nn" ] || nn=$bn
    t=
    case "$r" in
      odm/*|vendor/*|product/*|system_ext/*|system/*) d=/${r%/*}; t=$d/$nn;;
      *) m=; [ -n "$3" ] && [ -f "$3" ] && m=$(awk -F/ -v b="$nn" '$NF == b' "$3")
         [ "$(printf '%s\n' "$m" | grep -c .)" = 1 ] || m=
         if [ -z "$m" ]; then
           m=$(for d in /odm/lib64/camera /odm/etc/camera /vendor/lib64/camera /vendor/etc/camera /odm/lib64 /vendor/lib64 /vendor/lib64/hw /odm/etc /vendor/etc; do [ -f "$d/$nn" ] && echo "$d/$nn"; done)
           [ "$(printf '%s\n' "$m" | grep -c .)" = 1 ] || { [ -n "$m" ] && say "! $rel: found in several places - put it in a folder path (odm/... or vendor/...)"; m=; }
         fi
         t=$m;;
    esac
    # a .txt can be a camera file (camxoverridesettings.txt) or just the mod's notes: those are left out without a word
    case "$t" in "") case "$bn" in *.txt) ;; *) say "  ⚠ $rel: no matching file on the phone - skipped";; esac; continue;; esac
    # a file that is not on this ROM is kept for now: drop_unneeded decides once all files are here
    mkdir -p "$2${t%/*}" && cp "$1/$rel" "$2$t" && echo "  $bn -> $t"
  done
}

# after map_files ($1 = the unit or overlay being imported): the files the ROM does not have and nothing asks for
drop_unneeded() {
  _nw=$(new_of $1)
  for t in $(targets $1); do on_rom "$t" && continue
    echo "$_nw" | grep -qxF "$t" && continue
    say "  ⚠ $t does not exist on this ROM - skipped"; rm -f "$1/files$t"
  done
}
# import: say which new files the mod brings
new_note() {
  new_list $1 | while IFS='|' read -r _p _w _k; do
    [ "$_k" = read ] && _y="its path is in $_w" || _y="$_w needs it"
    if nm_ok; then say "  ＋ ${_p} is new to this ROM: added while this is ON, with NoMount ($_y)"
    elif nm_can; then say "  ⚠ $_w needs $_p, which this ROM does not have: install the NoMount module, without it this can't be turned on"
    else say "  ⚠ $_w needs $_p, which this ROM does not have: it can't be turned on here (that takes the NoMount module, only for KernelSU and APatch)"; fi
  done
}

root_impl() {   # cached per boot (pm and ksud take ~1 s)
  b=$(cat /proc/sys/kernel/random/boot_id 2>/dev/null); c=$T/.root
  if [ -f $c ] && [ "$(head -1 $c)" = "$b" ]; then sed -n 2p $c; return; fi
  r=$(root_impl_live); printf '%s\n%s\n' "$b" "$r" > $c; echo "$r"
}
root_impl_live() {
  if [ -d /data/adb/ksu ]; then
    n=KernelSU; pm path com.rifsxd.ksunext >/dev/null 2>&1 && n="KernelSU Next"
    v=$(/data/adb/ksud -V 2>/dev/null | head -1 | sed 's/^ksud[[:space:]]*//; s/[[:space:]]*(.*//; s/-.*//'); echo "$n${v:+ $v}"
  elif [ -d /data/adb/ap ]; then echo APatch
  elif command -v magisk >/dev/null 2>&1; then echo "Magisk $(magisk -v 2>/dev/null)"
  else echo unknown; fi
}

# ⧉ Module: the staged mod ($U, id $i, zip $f) as a camtoggle module for the root manager - a zip in $CONVD, and installed if asked
mod_out() {
  [ -n "$nn" ] && awk -v n="$nn" '/^name=/ { print "name=" n; next } { print }' $U/module.prop > $U/mp.t && mv $U/mp.t $U/module.prop
  case "$i" in *_toggle) mid=$i;; *) mid=${i}_toggle;; esac
  nm=$(sed -n 's/^name=//p' $U/module.prop | head -1 | sed -e 's/ *(toggle)$//' -e 's|^camtoggle // ||')
  M=$T/imp/m; rm -rf $M; mkdir -p $M; cp -a $U/files $M/
  for k in props camtoggle.conf orig_id source files.off; do [ -f $U/$k ] && cp $U/$k $M/; done
  [ -f $M/camtoggle.conf ] || printf 'BOOTMOUNT=1\nCAMPKGS="com.android.camera com.motioncam.pro com.motioncam.pro.labs"\n' > $M/camtoggle.conf
  ID=$mid; new_note $U
  [ -f $U/orig_id ] && [ -n "$(new_of $U)" ] && grep -q '^BOOTMOUNT=1' $M/camtoggle.conf && {
    sed -i 's/^BOOTMOUNT=.*/BOOTMOUNT=0/' $M/camtoggle.conf; say "  - adds new files: every boot starts OFF"; }
  printf 'id=%s\nname=camtoggle // %s\nversion=%s\nversionCode=%s\nauthor=%s\ndescription=[⚪ OFF]\\nAction button: ON/OFF without reboot. Also importable in the camtoggle manager.\n' \
    "$mid" "$nm" "$(prop_of $U version)" "$(v=$(prop_of $U versionCode); echo ${v:-1})" "$(prop_of $U author)" > $M/module.prop
  cp $MDIR/common.sh $M/; cp -a $MDIR/templates/. $M/; touch $M/.camtoggle
  [ -f $MDIR/banner.jpg ] && cp $MDIR/banner.jpg $M/ && echo banner=banner.jpg >> $M/module.prop   # same card as the manager in KSU Next
  zb=${f##*/}; zb=${zb%.*}; out=$CONVD/${zb}_camtoggle.zip
  mkdir -p $CONVD; rm -f "$out"
  if mkzip $M "$out"; then say "- module zip: $out"; else say "! the module zip was not made"; [ "$mode" = modinstall ] || { rm -rf $T/imp; return 1; }; fi
  if [ "$mode" = modinstall ]; then
    D=$MODS/$mid
    [ -d $D ] && [ "$(state $D)" = on ] && { say "! $nm is ON in the root manager - switch it OFF before updating"; rm -rf $T/imp; return 1; }
    rm -rf $D; cp -a $M $D; echo off > $D/state; chown -R 0:0 $D; chmod -R u=rwX,go=rX $D
    o=$(cat $D/orig_id 2>/dev/null)
    [ -n "$o" ] && [ "$o" != "$mid" ] && [ -d $MODS/$o ] && usable $MODS/$o && { touch $MODS/$o/disable; say "- original module '$o' disabled (it mounts the same files at boot)"; }
    [ -d $PACKS/$i ] && say "  ⚠ this mod is also imported here as a pack - remove one of them"
    ID=$mid; label $D "⚪ OFF"; say "- installed as module '$mid': refresh the root manager's list - the action button switches it ON / OFF"
    tile_auto $D ${o:+"$MODS/$o"}; tiles_push
  fi
  rm -rf $T/imp; return 0
}

case "$1" in
info)
  a=; for m in $(units); do [ "$(state $m)" = on ] && a=$m; done
  mdl=$(getprop ro.product.marketname); [ -z "$mdl" ] && mdl=$(getprop ro.product.model)
  printf '{"engine":%s,"device":"%s","model":"%s","rom":"%s","android":"%s","fingerprint":"%s","root":"%s","active":"%s","activeName":"%s","packsDir":"%s","nomount":%s}\n' \
    "$CT_ENGINE_VER" "$(j "$(getprop ro.product.device)")" "$(j "$mdl")" \
    "$(j "$(getprop ro.build.version.incremental)")" "$(j "$(getprop ro.build.version.release)")" "$(j "$(getprop ro.build.fingerprint)")" \
    "$(j "$(root_impl)")" "$(j "$a")" "$(j "$( [ -n "$a" ] && uname_of $a)")" "$PACKS" "$(nm_ok && echo true || echo false)"
  ;;
list)   # one line per mod / overlay with raw fields, turned into JSON by one awk at the end: no subshell or awk per field
  # (the WebUI waits for this when it opens - forks per field made it take seconds with many mods)
  US=$(printf '\037')
  for m in $(units); do
    case $m in $PACKS/*) k=pack;; *) k=module;; esac
    P_id=; P_name=; P_version=; P_author=; P_description=
    while IFS='=' read -r key val; do case $key in id|name|version|author|description) eval "P_$key=\$val";; esac; done < $m/module.prop
    st=; [ -f $m/state ] && read -r st < $m/state
    [ $k = module ] && ! usable $m && [ -d "$PACKS/$P_id" ] && continue   # replaced by its pack
    [ $k = module ] && [ -f $m/remove ] && [ "$st" != on ] && continue   # removed in the root manager: gone at the next reboot
    targets $m > $T/list.t
    nf=0; miss=0; nw=0; while read -r t; do nf=$((nf+1)); on_rom "$t" || miss=$((miss+1)); done < $T/list.t
    [ $miss -gt 0 ] && { nw=$(new_of $m | wc -l); nw=$((nw)); miss=$((miss-nw)); }
    sz=; [ -f $m/.sizekb ] && read -r sz < $m/.sizekb   # files never change after install/import: compute once
    [ -n "$sz" ] || { sz=$(du -sk $m/files 2>/dev/null | awk '{print $1}'); echo "$sz" > $m/.sizekb; }
    us=true; usable $m || us=false
    np=0; [ -s $m/props ] && np=$(grep -c = $m/props)
    bm=1; [ -f $m/camtoggle.conf ] && while IFS='=' read -r key val; do [ "$key" = BOOTMOUNT ] && { val=${val#\"}; bm=${val%\"}; }; done < $m/camtoggle.conf
    n=${P_name%\(toggle\)}; while [ "${n% }" != "$n" ]; do n=${n% }; done; n=${n#camtoggle // }; n=${n:-${m##*/}}
    lab=; case $P_description in \[*\]*) lab=${P_description#\[}; lab=${lab%%\]*};; esac
    src=; [ -f $m/source ] && read -r src < $m/source
    printf 'M%s%s%s%s%s%s%s%s%s%s%s%s%s%s%s%s%s%s%s%s%s%s%s%s%s%s%s%s%s%s%s%s%s%s%s\n' "$US" "$m" "$US" "$P_id" "$US" "$n" "$US" "$P_version" "$US" "$P_author" \
      "$US" "$k" "$US" "${st:-off}" "$US" "$us" "$US" "${bm:-1}" "$US" "$nf" "$US" "$miss" "$US" "$np" "$US" "${sz:-0}" "$US" "$lab" "$US" "$(jfield $m notes)" "$US" "$src" "$US" "$nw"
    for o in $(overlays_of $m); do
      on=$(prop_of $o name); os=; [ -f $o/state ] && read -r os < $o/state
      osz=; [ -f $o/.sizekb ] && read -r osz < $o/.sizekb
      [ -n "$osz" ] || { osz=$(du -sk $o/files | awk '{print $1}'); echo "$osz" > $o/.sizekb; }
      targets $o > $T/list.t; of=0; while read -r t; do of=$((of+1)); done < $T/list.t
      osrc=; [ -f $o/source ] && read -r osrc < $o/source
      printf 'O%s%s%s%s%s%s%s%s%s%s%s%s\n' "$US" "$o" "$US" "$on" "$US" "${os:-off}" "$US" "$of" "$US" "${osz:-0}" "$US" "$osrc"
    done
  done | awk -v FS="$US" '
    function e(s) { gsub(/\\/, "\\\\", s); gsub(/"/, "\\\"", s); gsub(/\t/, " ", s); gsub(/\r/, "", s); return s }
    function flush() { if (cur != "") { printf "%s%s%s]}", (nm++ ? "," : ""), cur, ol } cur = ""; ol = "" }
    $1 == "M" { flush()
      cur = sprintf("{\"dir\":\"%s\",\"id\":\"%s\",\"name\":\"%s\",\"version\":\"%s\",\"author\":\"%s\",\"kind\":\"%s\",\"state\":\"%s\",\"usable\":%s,\"boot\":%s,\"files\":%s,\"missing\":%s,\"props\":%s,\"sizeKB\":%s,\"label\":\"%s\",\"notes\":\"%s\",\"src\":\"%s\",\"new\":%s,\"overlays\":[", \
        e($2), e($3), e($4), e($5), e($6), $7, e($8), $9, $10, $11, $12, $13, $14, e($15), $16, e($17), $18)
      no = 0; next }
    $1 == "O" { ol = ol (no++ ? "," : "") sprintf("{\"dir\":\"%s\",\"name\":\"%s\",\"state\":\"%s\",\"files\":%s,\"sizeKB\":%s,\"src\":\"%s\"}", e($2), e($3), e($4), $5, $6, e($7)) }
    BEGIN { printf "[" }
    END { flush(); printf "]\n" }'
  rm -f $T/list.t
  ;;
files)   # a unit or an overlay: mod = its file is visible, overlay = an overlay covers it, stock, missing
  # one stat for all visible files and one per source folder (a bind mount shows the source's device:inode)
  validany "$2"; u=$2
  targets $u > $T/f.t
  { tr '\n' '\0' < $T/f.t | xargs -0 stat -L -c 'V|%d:%i|%n' 2>/dev/null
    for src in $u $( [ -f $u/.camtoggle ] && overlays_of $u ); do
      tag=O; [ "$src" = "$u" ] && tag=M
      find $src/files -type f 2>/dev/null | tr '\n' '\0' | xargs -0 stat -L -c "$tag|%d:%i|%n" 2>/dev/null | sed "s#|$src/files/#|/#"
    done
    [ -s $u/files.off ] && sed 's/^/X||/' $u/files.off
    new_of $u | sed 's/^/N||/'; [ -s $INJ ] && awk -F'|' -v u="$u/files/" '{ print "I|" (index($3, u) == 1 ? "mod" : "overlay") "|" $2 }' $INJ
  } | awk -F'|' -v list=$T/f.t '
    $1 == "X" { off[$3] = 1; next }
    $1 == "N" { nw[$3] = 1; next }
    $1 == "I" { inj[$3] = $2; next }
    $1 == "V" { vis[$3] = $2; next }
    $1 == "M" { mine[$3] = $2; next }
    $1 == "O" { ov[$3 SUBSEP $2] = 1; next }
    END {
      first = 1; printf "["
      while ((getline t < list) > 0) {
        if (t in inj) s = inj[t]; else if (!(t in vis)) s = (t in nw) ? "new" : "missing"; else if (vis[t] == mine[t]) s = "mod"; else if ((t SUBSEP vis[t]) in ov) s = "overlay"; else s = "stock"
        o = (t in off) ? "true" : "false"
        gsub(/\\/, "\\\\", t); gsub(/"/, "\\\"", t)
        printf "%s{\"path\":\"%s\",\"status\":\"%s\",\"off\":%s}", (first ? "" : ","), t, s, o; first = 0
      }
      printf "%s", (first ? "" : "")
      print first > "/dev/stderr"
    }' 2>$T/f.first
  first=$(cat $T/f.first); rm -f $T/f.t $T/f.first
  if [ -s $u/props ]; then while IFS='=' read k v; do
    [ -n "$k" ] || continue; [ "$first" = 1 ] || printf ','; first=0
    printf '{"path":"%s","status":"prop","now":"%s"}' "$(j "$k=$v")" "$(j "$(getprop $k)")"
  done < $u/props; fi
  printf ']\n'
  ;;
browse)   # root file browser: folders + .zip/.ctpack of one folder (one stat + awk for the whole folder)
  d="${2:-/sdcard}"; miss=false
  if [ "$d" = @telegram ]; then   # Telegram's download folder differs between versions and forks
    # current Telegram and forks save files to Download/Telegram; older builds to their own "Telegram Documents"
    d=$( { ls -d /sdcard/Download/Telegram /sdcard/Android/media/*/Telegram/"Telegram Documents" /sdcard/Telegram/"Telegram Documents" 2>/dev/null; } | head -1)
    [ -n "$d" ] || { d=/sdcard; miss=true; }
  fi
  [ -d "$d" ] || { d=/sdcard; miss=true; }; d=$(cd "$d" 2>/dev/null && pwd -P || echo /sdcard)
  case "$d" in /storage/emulated/0*) d="/sdcard${d#/storage/emulated/0}";; /data/media/0*) d="/sdcard${d#/data/media/0}";; esac
  par=${d%/*}; [ -z "$par" ] && par=/
  printf '{"dir":"%s","parent":"%s","missing":%s,"entries":[' "$(j "$d")" "$(j "$par")" "$miss"
  b="${d%/}"; set -- "$b"/*; [ -e "$1" ] || set --
  [ $# -gt 0 ] && stat -L -c '%F|%s|%n' "$@" 2>/dev/null | awk -F'|' -v p="$b/" '
    { n = substr($0, length($1) + length($2) + 3); if (index(n, p) == 1) n = substr(n, length(p) + 1)
      if ($1 == "directory") print "0\t" n "\t0"
      else if (tolower(n) ~ /\.(zip|ctpack)$/) print "1\t" n "\t" int($2 / 1024) }' |
    sort -f | awk -F'\t' 'BEGIN { ORS = "" } { gsub(/\\/, "\\\\", $2); gsub(/"/, "\\\"", $2)
      if (NR > 1) print ","; printf "{\"name\":\"%s\",\"type\":\"%s\",\"sizeKB\":%s}", $2, ($1 == "0" ? "d" : "f"), $3 }'
  printf ']}\n'
  ;;
ovimport)   # ovimport <mod dir> <zip>: the zip's files go on top of that mod; flat zips are matched by file name
  valid "$2"; z="$3"; [ -f "$z" ] || { echo "! file not found: $z"; exit 1; }
  b=$2; bid=$(prop_of $b id); targets $b > $T/ov.bt
  rm -rf $T/ov; mkdir -p $T/ov/x $T/ov/u/files
  $UNZIP -o -q "$z" -d $T/ov/x || { echo "! not a valid zip"; rm -rf $T/ov; exit 1; }
  zn=${z##*/}; zn=${zn%.*}
  oid=$(printf '%s' "$zn" | sed 's/[^A-Za-z0-9._-]/_/g' | cut -c1-60)
  echo "- overlay for $(uname_of $b): $zn"
  map_files $T/ov/x $T/ov/u/files $T/ov.bt
  find $T/ov/u/files -type f -name '* *' 2>/dev/null | while IFS= read -r x; do echo "  ⚠ ${x##*/}: name with spaces - skipped"; rm -f "$x"; done
  echo "$bid" > $T/ov/u/base; touch $T/ov/u/.ctoverlay; drop_unneeded $T/ov/u; rm -f $T/ov/u/newfiles
  n=$(find $T/ov/u/files -type f | wc -l)
  [ "$n" -gt 0 ] || { echo "! no file matched - overlay not imported"; rm -rf $T/ov $T/ov.bt; exit 1; }
  [ -f $T/ov/x/system.prop ] && grep -v '^[[:space:]]*#' $T/ov/x/system.prop | tr -d '\r' | grep = > $T/ov/u/props
  D=$OVL/$bid/$oid
  if [ -d $D ] && [ "$(state $D)" = on ]; then echo "! this overlay is ON - switch it OFF before updating"; rm -rf $T/ov $T/ov.bt; exit 1; fi
  printf 'id=%s\nname=%s\nversion=\nauthor=\ndescription=[⚪ OFF] overlay\n' "$oid" "$zn" > $T/ov/u/module.prop
  echo "$bid" > $T/ov/u/base; echo "${z##*/}" > $T/ov/u/source; echo off > $T/ov/u/state; touch $T/ov/u/.ctoverlay
  mkdir -p $OVL/$bid; rm -rf $D; mv $T/ov/u $D; rm -rf $T/ov $T/ov.bt
  chown -R 0:0 $D; chmod -R u=rwX,go=rX $D
  ID=$oid; new_note $D; say "- overlay imported: $n file(s)"; tile_auto $D; tiles_push
  ;;
ovtoggle) validov "$2"; ov_toggle "$2"; r=$?; mgr_status; tiles_push; exit $r;;
settings)
  # the WebUI asks this first: remember which root manager app it runs in (KernelSU Next can hide under a random
  # package name), so the home screen widget can open the WebUI (ctm.sh webui)
  ( _m=$(mgr_pkg); case "$_m" in ''|com.camtoggle.tiles|sh) ;; *) [ "$(cat $CT_HOME/.mgr 2>/dev/null)" = "$_m" ] || echo "$_m" > $CT_HOME/.mgr;; esac ) 2>/dev/null
  sd=$(cset CT_SCANDIRS "$SCANDEF" | awk -F'|' '{ for (i = 1; i <= NF; i++) { g = $i; gsub(/\\/, "\\\\", g); gsub(/"/, "\\\"", g); printf "%s\"%s\"", (i > 1 ? "," : ""), g } }')
  printf '{"scandirs":[%s],"theme":"%s","restart":"%s","check":"%s","adapt":%s,"autoclose":%s,"haptic":%s,"reopen":%s,"notify":%s,"pill":%s,"pillw":%s,"pending":%s}\n' "$sd" "$(j "$(cset CT_THEME synthwave)")" "$(cset CT_RESTART full)" "$(cset CT_CHECK auto)" \
    "$( [ "$(cset CT_ADAPT 1)" = 1 ] && echo true || echo false)" "$( [ "$(cset CT_AUTOCLOSE 1)" = 1 ] && echo true || echo false)" "$( [ "$(cset CT_HAPTIC 1)" = 1 ] && echo true || echo false)" "$( [ "$(cset CT_REOPEN 1)" = 1 ] && echo true || echo false)" "$(cset CT_NOTIFY_SECS 6)" "$(cset CT_PILL 92)" "$(cset CT_PILLW 0)" "$( [ -f $CT_HOME/.pending ] && echo true || echo false)"
  ;;
set)   # set <key> <value> - only known keys and values
  case "$2" in
    theme) case "$3" in synthwave|acid|toxic|ultraviolet|minimal|default) k=CT_THEME;; *) echo "! bad value"; exit 1;; esac;;
    restart) case "$3" in full|camera|none) k=CT_RESTART;; *) echo "! bad value"; exit 1;; esac;;
    adapt) case "$3" in 0|1) k=CT_ADAPT;; *) echo "! bad value"; exit 1;; esac;;
    autoclose) case "$3" in 0|1) k=CT_AUTOCLOSE;; *) echo "! bad value"; exit 1;; esac;;
    haptic) case "$3" in 0|1) k=CT_HAPTIC;; *) echo "! bad value"; exit 1;; esac;;
    reopen) case "$3" in 0|1) k=CT_REOPEN;; *) echo "! bad value"; exit 1;; esac;;
    check) case "$3" in auto|always|off) k=CT_CHECK;; *) echo "! bad value"; exit 1;; esac;;
    pill) case "$3" in ''|*[!0-9]*) echo "! bad value"; exit 1;; esac; [ "$3" -ge 40 ] && [ "$3" -le 100 ] || { echo "! 40-100"; exit 1; }; k=CT_PILL;;
    pillw) case "$3" in 0|60|70|80|90|100) k=CT_PILLW;; *) echo "! bad value"; exit 1;; esac;;
    notify) case "$3" in ''|*[!0-9]*) echo "! bad value"; exit 1;; *) k=CT_NOTIFY_SECS;; esac;;
    scandirs) case "$3" in /*) k=CT_SCANDIRS;; default) k=CT_SCANDIRS; set -- "$1" "$2" "$SCANDEF";; *) echo "! bad value"; exit 1;; esac
              case "$3" in *'
'*|*'"'*) echo "! bad value"; exit 1;; esac;;
    *) echo "! unknown setting"; exit 1;;
  esac
  mkdir -p $CT_HOME; touch $CT_HOME/settings.conf
  grep -a '^CT_[A-Z_]*=' $CT_HOME/settings.conf | grep -av "^$k=" > $T/set.t;   # only valid lines are kept
  echo "$k=$3" >> $T/set.t; cat $T/set.t > $CT_HOME/settings.conf; rm -f $T/set.t
  echo "- $2 = $3"
  ;;
cammods)   # camera modules of this phone: [{idx,pos,vendor,sensor,base}]
  printf '['; first=1
  cam_modules | while read n b; do
    r=${b#*_}; v=${r%%_*}; r=${r#*_}; se=${r%%_*}; r=${r#*_}; po=${r%%_*}
    [ $first = 1 ] || printf ','; first=0
    printf '{"idx":%s,"pos":"%s","vendor":"%s","sensor":"%s","base":"%s"}' "$n" "$(j "$po")" "$(j "$v")" "$(j "$se")" "$(j "$b")"
  done
  printf ']\n'
  ;;
restartnow) ct_restart_now;;
ovremove) validov "$2"; [ "$(state $2)" = on ] && ov_off "$2"; ID=$(prop_of $2 id); n=$(prop_of $2 name); rm -rf "$2"; rmdir ${2%/*} 2>/dev/null; tile_prune; log "overlay removed"; echo "- removed overlay $n";;
shared)   # files of a mod that other mods also replace: [{path, with:[names]}]
  valid "$2"; targets $2 | sort > $T/me.t; printf '['; first=1
  while read t; do
    w=; for o in $(units); do [ "$o" = "$2" ] && continue; targets $o | grep -qxF "$t" && w="$w${w:+,}\"$(j "$(uname_of $o)")\""; done
    [ -n "$w" ] || continue
    [ $first = 1 ] || printf ','; first=0
    printf '{"path":"%s","with":[%s]}' "$(j "$t")" "$w"
  done < $T/me.t
  printf ']\n'; rm -f $T/me.t
  ;;
on) valid "$2"; ct_on "$2"; r=$?; mgr_status; tiles_push; exit $r;;
off) valid "$2"; ct_off "$2"; r=$?; mgr_status; tiles_push; exit $r;;
fileset)   # fileset <mod or overlay dir> <path> <off|on>: one file of it switched off / on again
  validany "$2"; targets "$2" | grep -qxF "$3" || { echo "! not a file of this mod: $3"; exit 1; }
  case "$4" in off|on) ;; *) echo "! off or on"; exit 1;; esac
  file_set "$2" "$3" "$4"; r=$?; mgr_status; tiles_push; exit $r;;
filedel)   # filedel <mod or overlay dir> <path>: delete one file of it
  validany "$2"; targets "$2" | grep -qxF "$3" || { echo "! not a file of this mod: $3"; exit 1; }
  file_del "$2" "$3"; r=$?; mgr_status; tiles_push; exit $r;;
delmissing)   # delmissing <dir>...: delete the files of these mods that are not on this ROM (never mounted: no restart)
  shift; for u in "$@"; do validany "$u"; nw=$(new_of $u); for t in $(targets $u); do on_rom "$t" && continue; echo "$nw" | grep -qxF "$t" || file_del $u "$t"; done; done;;
toggle) valid "$2"; ct_toggle "$2"; r=$?; mgr_status; tiles_push; exit $r;;
stock) ct_stock; mgr_status; tiles_push;;
boot)
  valid "$2"; v=1; [ "$3" = 0 ] && v=0
  if grep -q '^BOOTMOUNT=' $2/camtoggle.conf 2>/dev/null; then sed -i "s/^BOOTMOUNT=.*/BOOTMOUNT=$v/" $2/camtoggle.conf
  else echo "BOOTMOUNT=$v" >> $2/camtoggle.conf; fi
  ID=$(prop_of $2 id); say "- boot mount = $v"
  ;;
log) tail -n ${2:-150} $LOG 2>/dev/null;;
clearlog) : > $LOG; rm -f $LOG.old; echo "- log cleared";;
scan)   # mod zips in the usual folders. Each zip is read once and remembered (path + size + date) in .scancache
  C=$CT_HOME/.scancache; touch $C 2>/dev/null; : > $T/scan.new
  printf '['; first=1
  OIFS=$IFS; IFS='|'; set -- $(cset CT_SCANDIRS "$SCANDEF"); IFS=$OIFS
  for d in "$@"; do for f in "$d"/*.zip "$d"/*.ctpack; do
    [ -f "$f" ] || continue
    sz=$(stat -c %s "$f"); [ "$sz" -gt 1073741824 ] && continue
    key="$sz.$(stat -c %Y "$f")|$f"
    e=$(grep -F -m1 "$key|" $C | cut -d'|' -f3-)
    if [ -z "$e" ]; then
      l=$($UNZIP -l "$f" 2>/dev/null | awk 'NR > 3 && $4 != "" && $4 !~ /\/$/ { print $4 }')
      k=; n=; i=; v=
      if printf '%s\n' "$l" | grep -qx 'module\.prop'; then
        if printf '%s\n' "$l" | grep -qx '\.camtoggle'; then k=camtoggle
        elif printf '%s\n' "$l" | grep -qE '^(root|system)/.+'; then k=convert; fi
        if [ -n "$k" ]; then
          mp=$($UNZIP -p "$f" module.prop 2>/dev/null | tr -d '\r')
          n=$(printf '%s\n' "$mp" | sed -n 's/^name=//p' | head -1 | sed -e 's/ *(toggle)$//' -e 's|^camtoggle // ||')
          i=$(printf '%s\n' "$mp" | sed -n 's/^id=//p' | head -1); v=$(printf '%s\n' "$mp" | sed -n 's/^version=//p' | head -1)
        fi
      elif [ -n "$l" ] && ! printf '%s\n' "$l" | grep -qvE '\.(bin|so|json|xml|txt|md)$'; then
        printf '%s\n' "$l" | grep -qE '\.(bin|so|json|xml)$' && { k=files; n=${f##*/}; n=${n%.*}; i=$(printf '%s' "$n" | sed 's/[^A-Za-z0-9._-]/_/g' | cut -c1-60); }
      fi
      [ -n "$k" ] && e="{\"name\":\"$(j "${n:-?}")\",\"id\":\"$(j "$i")\",\"version\":\"$(j "$v")\",\"kind\":\"$k\"}" || e=none
    fi
    echo "$key|$e" >> $T/scan.new
  done; done
  # pass 2: the id each zip gets on import (a taken or shared id -> one from the zip name)
  # (no ${x%%|*} here: mksh reads a bare | in a pattern as "or")
  while IFS='|' read -r key f e; do
    [ -n "$f" ] && [ "$e" != none ] || continue
    pid=$(printf '%s' "$e" | sed -n 's/.*"id":"\([^"]*\)".*/\1/p')
    r=$(pick_id "$f" "$pid" $T/scan.new); i=$(echo "$r" | cut -d'|' -f1); fz=$(echo "$r" | cut -d'|' -f2); ins=false; [ "$(echo "$r" | cut -d'|' -f3)" = 1 ] && ins=true
    n=$(printf '%s' "$e" | sed -n 's/.*"name":"\([^"]*\)".*/\1/p'); [ "$fz" = 1 ] && n=$(j "$(zname "$f")"); [ "$fz" = 2 ] && n=$(j "$(uname_of $PACKS/$i)")
    v=$(printf '%s' "$e" | sed -n 's/.*"version":"\([^"]*\)".*/\1/p'); k=$(printf '%s' "$e" | sed -n 's/.*"kind":"\([^"]*\)".*/\1/p')
    ovs=; for o in $(all_overlays); do [ "$(cat $o/source 2>/dev/null)" = "${f##*/}" ] && { b=$(base_of $o) && ovs="$ovs${ovs:+,}\"$(j "$(uname_of $b)")\""; }; done
    [ $first = 1 ] || printf ','; first=0
    printf '{"path":"%s","sizeKB":%s,"installed":%s,"overlayOf":[%s],"name":"%s","id":"%s","version":"%s","kind":"%s","fromZip":%s}' \
      "$(j "$f")" "$(( $(stat -c %s "$f") / 1024 ))" $ins "$ovs" "$n" "$(j "$i")" "$v" "$k" "$( [ "$fz" = 0 ] && echo false || echo true)"
  done < $T/scan.new
  printf ']\n'; mv -f $T/scan.new $C 2>/dev/null
  ;;
sensors)   # sensor modes of this phone, for the WebUI
  c=$(sm_cur); printf '{"device":"%s","active":"%s","modes":[' "$(j "$(sm_dev)")" "$c"; sep=
  sm_list | while IFS='|' read id v n l f; do printf '%s{"id":"%s","value":%s,"name":"%s","lens":"%s","flags":"%s","co":%s}' "$sep" "$id" "$v" "$(j "$n")" "$(j "$l")" "$f" "$(sm_co "$id" && echo true || echo false)"; sep=,; done
  echo ']}'
  ;;
smco)   # smco <mode id> <0|1>: may this sensor mode stay ON together with a mod
  [ -n "$(sm_get "$2")" ] || { echo "! unknown sensor mode"; exit 1; }
  touch $CT_HOME/sm_coexist; grep -vx "$2" $CT_HOME/sm_coexist > $T/smco.t; [ "$3" = 1 ] && echo "$2" >> $T/smco.t
  mv -f $T/smco.t $CT_HOME/sm_coexist; echo "- $2: $([ "$3" = 1 ] && echo "with mods" || echo "mods off")";;
sensor)   # sensor <mode id | auto>
  case "$2" in auto|off|"") sm_apply "";; *) sm_apply "$2";; esac; r=$?; mgr_status; tiles_push; exit $r
  ;;
nomods)   # the camera apps of this phone, and which ones always run without mods: [{pkg,on}]
  printf '['; c=; for a in $(cam_apps); do printf '%s{"pkg":"%s","on":%s}' "$c" "$a" "$(grep -qxF $a $NOMODS 2>/dev/null && echo true || echo false)"; c=,; done; printf ']\n';;
nomodsset)   # nomodsset <package> <0|1>
  case "$2" in ''|*[!A-Za-z0-9_.]*) echo "! bad package"; exit 1;; esac; case "$3" in 0|1) ;; *) echo "! bad value"; exit 1;; esac
  { grep -vxF "$2" $NOMODS 2>/dev/null; [ "$3" = 1 ] && echo "$2"; } > $T/nm.t; cat $T/nm.t > $NOMODS; rm -f $T/nm.t; [ -s $NOMODS ] || rm -f $NOMODS
  log "apps without mods: $2 $([ "$3" = 1 ] && echo added || echo removed)"; guard_sync; echo "- $2 = $3";;
guard)   # started by guard_sync (its own session): waits for an app without mods to open the camera
  echo $$ > $CT_HOME/.guard; log "guard: watching for $(wc -l < $NOMODS | tr -d ' ') app(s) without mods"
  using() { dumpsys media.camera 2>/dev/null | grep -o 'Client Package Name: [A-Za-z0-9_.]*' | sed 's/.*: //' | grep -qxF "$1"; }
  # the switch runs in a session of its own and stops this guard first
  hit() { log "guard: $1 opened the camera with a mod ON"; setsid sh "$MDIR/ctm.sh" nomodsgo "$1" </dev/null >/dev/null 2>&1 & sleep 30; }
  seen() { for a in $(cat $NOMODS); do using $a && hit $a; done; }
  seen; ( sleep 3; seen ) &   # already open when the mod went ON, or opened just before the log below is read
  while :; do
    # CameraService::connect call (PID 3574 "com.agc.gcam96", camera ID 4) and Camera API version 2
    logcat -T 1 -v brief -s CameraService:I 2>/dev/null | while IFS= read -r l; do
      case "$l" in *"connect call (PID "*) ;; *) continue;; esac
      a=${l#*\"}; a=${a%%\"*}; grep -qxF "$a" $NOMODS 2>/dev/null || continue
      # the log can start with an old line: go on only if the app really has the camera now
      n=0; while [ $n -lt 5 ]; do using "$a" && { hit "$a"; break; }; sleep 0.3; n=$((n + 1)); done
    done
    sleep 2
  done;;
nomodsgo)   # nomodsgo <package>: back to stock, then that app opens again
  grep -qxF "$2" $NOMODS 2>/dev/null || exit 0
  any_on || exit 0
  w=$(cat $CT_HOME/.switching 2>/dev/null); sw_mark; guard_stop   # marked first, so service.sh does not start the guard again meanwhile
  # closed at once: nothing is taken with the mod while the switch runs
  CT_FRONT="$(dumpsys activity activities 2>/dev/null | grep -m1 -E "topResumedActivity|mResumedActivity")"; am force-stop $2 >/dev/null 2>&1; k=0
  while [ $k -lt 20 ]; do [ -n "$w" ] && [ "$w" != $$ ] && [ -d /proc/$w ] || break; sleep 1; k=$((k + 1)); done   # another switch is running
  n=; for m in $(units); do [ "$(state $m)" = on ] && n=$(uname_of $m); done
  notify "⏳ $n" "Turning it off: this camera app runs without mods…" keep &
  CT_CLOSE=$2; ct_stock
  notify "⚪ $n OFF" "This camera app runs without mods (Settings → Apps without mods)."
  ct_buzz done; mgr_status; tiles_push;;
stamp)   # cheap fingerprint of every mod / overlay state: the WebUI polls it to see switches made elsewhere (tiles, action button)
  { grep -H . $MODS/*/state $PACKS/*/state $OVL/*/*/state 2>/dev/null; sm_cur; } | md5sum | cut -c1-12;;
tilestat) tile_stat;;   # for the tiles app (see tile_stat)
tilego)   # tilego <slot>: what a tile tap runs, in one root call: state for the app's pill, then the switch, then the new state
  ( cmd statusbar collapse >/dev/null 2>&1 & )   # close quick settings at once (in the background: it takes ~0.3 s)
  tile_stat "$2"; echo "@go"
  sh "$MDIR/ctm.sh" tiletap "$2"; r=$?; guard_sync
  echo "@end"; tile_stat; exit $r
  ;;
tiletap)   # tiletap <slot>: what a tile does when tapped (0 = back to stock)
  [ -n "$CT_PROG" ] || ( cmd statusbar collapse >/dev/null 2>&1 & )   # tilego already did it
  # with the tiles app's pill up (CT_PROG) the app buzzes itself, when the pill shows the result: buzzing here came 1-2 s early
  buzz() { [ -n "$CT_PROG" ] && return; cmd vibrator_manager synced -f oneshot 60 >/dev/null 2>&1 || cmd vibrator vibrate 60 >/dev/null 2>&1; }
  case "$2" in 0) notify "⏳ Stock camera" "Turning every mod off…" keep; ct_stock; notify "⚪ Stock camera" "Every camtoggle mod is OFF."; prog done 0; buzz; exit;; esac
  d=$(tile_dir "$2"); [ -n "$d" ] || { echo "! tile $2 is not set"; exit 1; }
  case "$d" in sensor:*)   # a sensor mode: on = this mode, off = auto
    i=${d#sensor:}; nm=$(sm_get "$i" | cut -d'|' -f3); [ -n "$nm" ] || { echo "! unknown sensor mode"; exit 1; }
    if [ "$(sm_cur)" = "$i" ]; then notify "⏳ $nm" "Back to auto…" keep; sm_apply ""; else notify "⏳ $nm" "Setting the sensor mode…" keep; sm_apply "$i"; fi; r=$?
    if [ $r -ne 0 ]; then notify "⚠️ $nm" "Not set - see the manager's log."
    elif [ "$(sm_cur)" = "$i" ]; then notify "🟢 $nm ON" "Sensor mode set."; else notify "⚪ $nm OFF" "Sensor mode: auto."; fi
    prog done $r; buzz; exit $r;;
  esac
  if [ -f "$d/.ctoverlay" ]; then nm=$(prop_of $d name); else nm=$(uname_of $d); fi
  if [ "$(state $d)" = on ]; then w="Turning it off"; else w="Loading the mod"; fi
  notify "⏳ $nm" "$w… the camera restarts in a few seconds." keep
  if [ -f "$d/.ctoverlay" ]; then ov_toggle "$d"; else valid "$d"; ct_toggle "$d"; fi; r=$?
  # the result replaces "loading" (also for overlays and failed switches, which post nothing of their own)
  if [ $r -ne 0 ]; then notify "⚠️ $nm" "Not switched - see the manager's log."
  elif [ "$(state $d)" = on ]; then notify "🟢 $nm ON" "Mod files live."; else notify "⚪ $nm OFF" "Stock camera files."; fi
  prog done $r; buzz; exit $r
  ;;
tiles)   # tiles setup for the WebUI
  ap=false; pm path com.camtoggle.tiles >/dev/null 2>&1 && ap=true
  ct_lock try && lk=1 || lk=
  if $ap && [ -n "$lk" ]; then   # app (re)installed by hand: enabled tiles reset to the app's defaults - sync them again
    u=$(dumpsys package com.camtoggle.tiles 2>/dev/null | sed -n 's/.*lastUpdateTime=//p' | head -1)
    [ "$u" = "$(cat $CT_HOME/.tiles_upd 2>/dev/null)" ] || { rm -f $CT_HOME/.tiles_on; tile_sync >/dev/null; echo "$u" > $CT_HOME/.tiles_upd; }
  fi
  [ -n "$lk" ] && tile_prune >/dev/null 2>&1
  printf '{"app":%s,"apk":%s,"max":%s,"slots":[' $ap "$([ -f $MDIR/tiles.apk ] && echo true || echo false)" $TMAX
  c=; for d in $(tile_list); do printf '%s"%s"' "$c" "$(j "$d")"; c=,; done; printf '],"icons":['
  c=; for d in $(tile_list); do i=$(tile_icon "$d"); printf '%s"%s"' "$c" "${i:-default}"; c=,; done; printf '],"where":['
  c=; for d in $(tile_list); do printf '%s"%s"' "$c" "$(tile_where "$d")"; c=,; done; echo ']}'
  ;;
tileset)   # tileset <slot> <mod or overlay dir | sensor:id> | tileadd <dir> | tiledel <slot> | tilefill (a tile for every mod and overlay) | tileicon <slot> <icon>
  tvalid "$3"; tile_list | awk -v k="$2" -v d="$3" 'NR == k { print d; next } { print }' > $T/tl.t; tile_save $T/tl.t; echo "- tile $2: $(case "$3" in sensor:*) sm_get "${3#sensor:}" | cut -d"|" -f3;; *) uname_of $3;; esac)"
  ;;
tileadd) tvalid "$2"; { tile_list; echo "$2"; } | head -$TMAX > $T/tl.t; tile_save $T/tl.t; qs_add $(tile_list | wc -l); echo "- tile added to quick settings";;
tilemove)   # tilemove <slot> <up|down>: swap with the tile above / below (the quick settings tiles follow the order)
  n=$(tile_list | wc -l); case "$3" in up) o=$(($2 - 1));; *) o=$(($2 + 1));; esac
  [ "$2" -ge 1 ] && [ "$o" -ge 1 ] && [ "$o" -le "$n" ] || { echo "! can't move tile $2 $3"; exit 1; }
  tile_list | awk -v a="$2" -v b="$o" '{ l[NR] = $0 } END { t = l[a]; l[a] = l[b]; l[b] = t; for (i = 1; i <= NR; i++) print l[i] }' > $T/tl.t
  tile_save $T/tl.t; echo "- tile $2 moved $3";;
tileorder)   # tileorder <slot> <slot> ...: the tiles in this new order (drag and drop in the WebUI)
  shift; n=$(tile_list | wc -l); [ $# = "$n" ] || { echo "! expected $n slots"; exit 1; }
  tile_list > $T/to.t; : > $T/tl.t
  for k in "$@"; do case "$k" in ''|*[!0-9]*) echo "! bad slot"; exit 1;; esac; sed -n "${k}p" $T/to.t >> $T/tl.t; done
  [ "$(sort $T/tl.t | uniq | wc -l)" = "$n" ] || { echo "! bad order"; rm -f $T/to.t $T/tl.t; exit 1; }
  rm -f $T/to.t; tile_save $T/tl.t; echo "- tiles reordered"; tiles_push;;
tilewhere)   # tilewhere <slot> <both|qs|widget>: where this tile shows (quick settings, the home screen widget, both)
  case "$3" in both|qs|widget) ;; *) echo "! where: both, qs or widget"; exit 1;; esac
  d=$(tile_dir "$2"); [ -n "$d" ] || { echo "! tile $2 is not set"; exit 1; }
  touch $CT_HOME/tile_where; awk -F'\t' -v k="$d" '$1 != k' $CT_HOME/tile_where > $T/tw.t
  [ "$3" = both ] || printf '%s\t%s\n' "$d" "$3" >> $T/tw.t; mv -f $T/tw.t $CT_HOME/tile_where
  tile_sync; tiles_push
  # back into the quick settings grid: in the background (it waits for SystemUI, ~2 s) - the WebUI waits for this command
  [ "$3" = widget ] || ( trap - EXIT; qs_add "$2" ) </dev/null >/dev/null 2>&1 &
  echo "- tile $2: $(case $3 in both) echo "quick settings + widget";; qs) echo "quick settings only";; *) echo "widget only";; esac)";;
tileicon)   # tileicon <slot> <icon from TICONS>
  case " $TICONS " in *" $3 "*) ;; *) echo "! unknown icon: $3"; exit 1;; esac
  d=$(tile_dir "$2"); [ -n "$d" ] || { echo "! tile $2 is not set"; exit 1; }
  touch $CT_HOME/tile_icons; awk -F'\t' -v k="$d" '$1 != k' $CT_HOME/tile_icons > $T/ti.t
  [ "$3" = default ] || printf '%s\t%s\n' "$d" "$3" >> $T/ti.t; mv -f $T/ti.t $CT_HOME/tile_icons; echo "- tile $2: icon $3"; tiles_push;;
tiledel) tile_list | awk -v k="$2" 'NR != k' > $T/tl.t; log "tile $2 removed: $(tile_dir "$2")"; tile_save $T/tl.t; echo "- tile removed"; tiles_push;;
tilefill) { for m in $(units); do echo $m; for o in $(overlays_of $m); do echo $o; done; done; tile_list | grep "^sensor:"; } | head -$TMAX > $T/tl.t; tile_save $T/tl.t
  n=$(tile_list | wc -l); log "tiles rebuilt: $n"
  # all of them into the quick settings grid too, in the background (it waits for SystemUI)
  [ $n -gt 0 ] && ( trap - EXIT; qs_add $(seq 1 $n); tiles_push ) </dev/null >/dev/null 2>&1 &
  echo "- $n tile(s)";;
tilesync) tile_sync; echo "- tiles in sync";;
tileapp)   # (re)install the tiles app shipped in the module
  [ -f $MDIR/tiles.apk ] || { echo "! no tiles app in this module"; exit 1; }
  cp -f $MDIR/tiles.apk /data/local/tmp/ct-tiles.apk && chmod 644 /data/local/tmp/ct-tiles.apk
  pm install -r /data/local/tmp/ct-tiles.apk 2>&1 | tail -1; rm -f /data/local/tmp/ct-tiles.apk; md5sum $MDIR/tiles.apk | cut -d' ' -f1 > $CT_HOME/.tiles_sum; rm -f $CT_HOME/.tiles_on; tile_sync
  ;;
peek)   # the id an import of this zip would use, and whether this zip is already imported
  f=$2; [ -f "$f" ] || { echo '{}'; exit 0; }
  mp=$($UNZIP -p "$f" module.prop 2>/dev/null | tr -d '\r')
  i=$(printf '%s\n' "$mp" | sed -n 's/^id=//p' | head -1); n=$(printf '%s\n' "$mp" | sed -n 's/^name=//p' | head -1 | sed -e 's/ *(toggle)$//' -e 's|^camtoggle // ||')
  [ -n "$mp" ] || i=
  r=$(pick_id "$f" "$i"); i=$(echo "$r" | cut -d'|' -f1); fz=$(echo "$r" | cut -d'|' -f2)
  [ "$fz" = 1 ] && n=$(zname "$f"); [ "$fz" = 2 ] && n=$(uname_of $PACKS/$i); [ -n "$n" ] || n=$(zname "$f")
  ex=false; en=; [ "$(echo "$r" | cut -d'|' -f3)" = 1 ] && { ex=true; en=$(prop_of $PACKS/$i name); }
  on=false; [ "$ex" = true ] && [ "$(state $PACKS/$i)" = on ] && on=true
  printf '{"id":"%s","name":"%s","zipName":"%s","exists":%s,"on":%s,"existsName":"%s","existsSrc":"%s"}\n' "$(j "$i")" "$(j "$n")" "$(j "$(zname "$f")")" $ex $on "$(j "$en")" "$(j "$(cat $PACKS/$i/source 2>/dev/null)")"
  ;;
rename)   # rename <dir> <name>: the name shown for a mod or an overlay (its id does not change)
  validany "$2"; n=$(printf '%s' "$3" | tr -d '\r\n' | cut -c1-80); [ -n "$n" ] || { echo "! empty name"; exit 1; }
  V="$n" putprop $2 '/^name=/ && !d { print "name=" ENVIRON["V"]; d = 1; next } { print }'
  echo "- renamed to $n"
  ;;
buzz) ct_buzz "$2";;   # buzz <tap|done|err>: the WebUI's haptics
webui)   # webui [mods|import|tiles|sensor]: opens the manager's WebUI (home screen widget), on that page
  case "$2" in import|tiles|sensor) echo "$2" > $CT_HOME/.starttab;; *) rm -f $CT_HOME/.starttab;; esac
  p=$(cat $CT_HOME/.mgr 2>/dev/null)
  [ -n "$p" ] && pm path "$p" >/dev/null 2>&1 || { p=; for k in com.rifsxd.ksunext me.weishu.kernelsu com.sukisu.ultra; do pm path $k >/dev/null 2>&1 && { p=$k; break; }; done; }
  [ -n "$p" ] || { echo "! root manager app not found - open the WebUI once from it"; exit 1; }
  MID=$(prop_of $MDIR id); MID=${MID:-camtoggle-manager}
  # the same intent as the manager's own "WebUI" shortcut
  am start -n "$p/.ui.webui.WebUIActivity" -a android.intent.action.VIEW -d "kernelsu://webui/$MID" \
    --es id "$MID" --es name "$(prop_of $MDIR name)" --ez from_webui_shortcut true >/dev/null 2>&1 || { echo "! could not open the WebUI in $p"; exit 1; }
  ;;
starttab)   # the page the widget asked for (read once by the WebUI when it opens)
  [ -f $CT_HOME/.starttab ] && { cat $CT_HOME/.starttab; rm -f $CT_HOME/.starttab; }; exit 0
  ;;
importall)   # importall <zip>...: imports each zip in turn (WebUI: Quick scan → Import all new, in alphabetical order)
  shift; ok=0; bad=0
  for z in "$@"; do say ""; say "▸ ${z##*/}"; if sh "$MDIR/ctm.sh" import "$z"; then ok=$((ok+1)); else bad=$((bad+1)); fi; done
  say ""; say "- $ok imported$([ $bad -gt 0 ] && echo ", $bad failed (see above)")"; [ $bad -eq 0 ]
  ;;
import)   # import <zip> [update|copy|module|modinstall] [name]: a camtoggle module zip (or old .ctpack) as it is, or an original file-replacing mod converted
           # module = a camtoggle module zip in /sdcard/camtoggle/converted (for the root manager's action button), modinstall = also installed
  f=$2; mode=${3:-update}; nn=$(printf '%s' "$4" | tr -d '\r\n' | cut -c1-80); [ -f "$f" ] || { say "! file not found: $f"; exit 1; }
  X=$T/imp/x; U=$T/imp/u; rm -rf $T/imp; mkdir -p $X $U
  $UNZIP -o -q "$f" -d $X || { say "! not a valid zip"; rm -rf $T/imp; exit 1; }
  gp() { sed -n "s/^$1=//p" $X/module.prop 2>/dev/null | head -1 | tr -d '\r'; }
  oid=$(gp id); conv=0
  if [ ! -f $X/module.prop ]; then   # loose camera files (how mods are often shared): mapped by name, like an overlay
    say "- zip with loose files: matching them to the phone"
    mkdir -p $U/files; map_files $X $U/files; drop_unneeded $U; rm -f $U/newfiles
    zn=${f##*/}; zn=${zn%.*}; i=$(printf '%s' "$zn" | sed 's/[^A-Za-z0-9._-]/_/g' | cut -c1-60)
    printf 'id=%s\nname=%s\nversion=\nversionCode=1\nauthor=\ndescription=[⚪ OFF]\\nImported from %s.\n' "$i" "$zn" "${f##*/}" > $U/module.prop
    printf 'BOOTMOUNT=1\nCAMPKGS="com.android.camera com.motioncam.pro com.motioncam.pro.labs"\n' > $U/camtoggle.conf
    oid=
  elif [ -f $X/.camtoggle ] && [ -d $X/files ]; then
    cp -a $X/files $U/
    for k in module.prop props camtoggle.conf camtoggle.json orig_id; do [ -f $X/$k ] && cp $X/$k $U/; done
    i=$oid; adapt_tree $U/files
  else   # original mod: root/<partition>/... and system/{vendor,odm,product,system_ext}/... -> files/<partition>/...
    conv=1; say "- original mod: converting it on the phone"
    if [ -d $X/root ]; then for p in $X/root/*; do [ -d "$p" ] || continue; mkdir -p "$U/files/${p##*/}"; cp -a "$p/." "$U/files/${p##*/}/"; done; fi
    if [ -d $X/system ]; then for p in $X/system/*; do
      [ -e "$p" ] || continue; n=${p##*/}
      case $n in vendor|odm|product|system_ext) mkdir -p "$U/files/$n"; cp -a "$p/." "$U/files/$n/";; *) mkdir -p $U/files/system; cp -a "$p" $U/files/system/;; esac
    done; fi
    mkdir -p $U/files; adapt_tree $U/files
    [ -n "$(find $U/files -name .replace)" ] && say "  ⚠ .replace folders are not supported: only the files inside are used"
    [ -n "$(find $U/files -type l)" ] && say "  ⚠ symlinks are not supported: skipped"
    find $U/files \( -name .replace -o -type l -o -type c -o -type b -o -type p \) -exec rm -f {} + 2>/dev/null
    find $U/files -type d -empty -delete 2>/dev/null
    real() { [ -f "$1" ] && grep -v '^[[:space:]]*#' "$1" | grep -v '^#!/' | grep -q '[^[:space:]]'; }
    for sc in post-fs-data.sh service.sh action.sh boot-completed.sh post-mount.sh; do real $X/$sc && say "  ⚠ $sc has its own logic - it is NOT run (check the mod works without it)"; done
    if [ -f $X/customize.sh ] && grep -v '^[[:space:]]*#' $X/customize.sh | grep -v '^[[:space:]]*$' | \
       grep -Evq '^[[:space:]]*(\. .*kitsune\.sh"?|check_if_need_kitsune|check_valid_module|REQUIRED_KITSUNE_MAGISK=.*|SKIPUNZIP=0|REPLACE=""|REMOVE="")[[:space:]]*$'; then
      say "  ⚠ customize.sh has its own install logic - it is NOT run"; fi
    [ -d $X/zygisk ] && [ -n "$(find $X/zygisk -name '*.so')" ] && say "  ⚠ zygisk libraries are not supported"
    [ -d $X/early-mount ] && [ -n "$(find $X/early-mount -type f ! -name example.rc)" ] && say "  ⚠ early-mount files are not supported"
    real $X/sepolicy.rule && say "  ⚠ sepolicy.rule is not applied"
    [ -f $X/system.prop ] && grep -v '^[[:space:]]*#' $X/system.prop | tr -d '\r' | grep = > $U/props
    [ -s $U/props ] || rm -f $U/props
    i=$oid
    bm=1; [ -n "$(find $U/files -path '*/hw/*' -type f)" ] && { bm=0; say "  ⚠ replaces HAL libs in hw/: every boot starts OFF (Boot: auto turns it on)"; }
    printf 'id=%s\nname=%s\nversion=%s\nversionCode=%s\nauthor=%s\ndescription=[⚪ OFF]\\nConverted by the camtoggle manager.\n' \
      "$i" "$(gp name)" "$(gp version)" "$(gp versionCode)" "$(gp author)" > $U/module.prop
    printf '# 1 = mount again at boot if it was ON, 0 = every boot starts OFF\nBOOTMOUNT=%s\nCAMPKGS="com.android.camera com.motioncam.pro com.motioncam.pro.labs"\n' $bm > $U/camtoggle.conf
    echo "$oid" > $U/orig_id
  fi
  # ROM files never have spaces in their names: such files are leftovers (e.g. "file (2).xml")
  find $U/files -type f -name '* *' 2>/dev/null | while IFS= read -r x; do say "  ⚠ ${x##*/}: name with spaces, not a ROM file - skipped"; rm -f "$x"; done
  n=$(find $U/files -type f 2>/dev/null | wc -l)
  [ "$n" -gt 0 ] || { say "! no files to mount - this mod does not replace camera files, not imported"; rm -rf $T/imp; exit 1; }
  echo "${f##*/}" > $U/source
  r=$(pick_id "$f" "$oid"); i=$(echo "$r" | cut -d'|' -f1)
  case "$(echo "$r" | cut -d'|' -f2)" in
    1) setmp $U "$i" "$(zname "$f")"
       case "$oid" in ""|example|stockmod|module|test) ;; *) say "- id '$oid' is already used by another mod: this one is '$(zname "$f")' (id $i)";; esac;;
    2) setmp $U "$i" "$(uname_of $PACKS/$i)"; say "- same zip as '$(uname_of $PACKS/$i)': updating it";;
    *) setmp $U "$i";;
  esac
  for x in $(find $U/files/system -name '*.so' 2>/dev/null); do x=${x##*/}
    service_lib $x && continue   # e.g. libmediaplayerservice.so: works in mediaserver, which is restarted
    if grep -q "/$x" /proc/$(pidof zygote64 2>/dev/null | awk '{ print $1 }')/maps 2>/dev/null; then say "  - $x also runs inside the camera app: with this mod ON it opens about 1 s slower (no reboot needed)"
    else say "  ⚠ $x: a system library - the camera services use it at once, apps may keep the phone's own"; fi
  done
  if [ "$mode" = module ] || [ "$mode" = modinstall ]; then mod_out; exit $?; fi
  if [ "$mode" = copy ] && [ -d $PACKS/$i ]; then   # keep both: a new id and a name that shows the zip
    zn=${f##*/}; zn=${zn%.*}; b="${i}_$(printf '%s' "$zn" | sed 's/[^A-Za-z0-9._-]/_/g' | cut -c1-40)"; ni=$b; k=2
    while [ -d $PACKS/$ni ]; do ni="${b}_$k"; k=$((k + 1)); done
    on=$(sed -n 's/^name=//p' $U/module.prop | head -1)
    awk -v i="$ni" -v n="$on · $zn" '/^id=/ { print "id=" i; next } /^name=/ { print "name=" n; next } { print }' $U/module.prop > $U/mp.t && mv $U/mp.t $U/module.prop
    say "- kept the existing mod: this one is imported as '${nn:-$on · $zn}'"; i=$ni
  fi
  [ -n "$nn" ] && awk -v n="$nn" '/^name=/ { print "name=" n; next } { print }' $U/module.prop > $U/mp.t && mv $U/mp.t $U/module.prop
  case "$i" in ""|*[!A-Za-z0-9._-]*) say "! invalid id '$i'"; rm -rf $T/imp; exit 1;; esac
  sed -i -e 's/^\(name=.*\) *(toggle)$/\1/' -e 's|^name=camtoggle // |name=|' $U/module.prop
  touch $U/.camtoggle; echo off > $U/state
  if [ -d $PACKS/$i ] && [ "$(state $PACKS/$i)" = on ]; then say "! $i is ON - switch it OFF before updating"; rm -rf $T/imp; exit 1; fi
  ID=$i
  # the same mod installed as a module (camtoggle module, or the original mod) would mount the same files: disable it
  for m in "$MODS/$i" "$MODS/$(cat $U/orig_id 2>/dev/null)"; do
    [ -d "$m" ] && [ "$m" != "$MODS/" ] && usable "$m" || continue
    [ -f "$m/.camtoggle" ] && [ "$(state $m)" = on ] && ct_off "$m" >/dev/null
    touch "$m/disable"; say "- module '${m##*/}' disabled in the root manager (now a pack here) - you can uninstall it there"
    # mounted by NoMount: its files go out now, else the phone would look like it has them until a reboot
    if [ ! -f "$m/.camtoggle" ] && nm_ok && $NMB module unload "$m" >/dev/null 2>&1; then say "- its files were taken out (NoMount), the camera restarts"; restart "$(find_pids)"; fi
  done
  rm -rf $PACKS/$i; mkdir -p $PACKS; mv $U $PACKS/$i; rm -rf $T/imp
  chown -R 0:0 $PACKS/$i; chmod -R u=rwX,go=rX $PACKS/$i
  miss=0; [ -d $OVL/$i ] && say "- this mod's overlays are kept"
  nw=$(new_of $PACKS/$i); new_note $PACKS/$i
  if [ -n "$nw" ] && [ $conv = 1 ] && [ "$(conf_of $PACKS/$i BOOTMOUNT)" = 1 ]; then
    sed -i 's/^BOOTMOUNT=.*/BOOTMOUNT=0/' $PACKS/$i/camtoggle.conf; say "  - adds new files: every boot starts OFF (Boot: auto turns it on)"; fi
  for t in $(targets $PACKS/$i); do on_rom "$t" && continue; echo "$nw" | grep -qxF "$t" && continue
    say "  ⚠ $t does not exist on this ROM - it will be skipped"; miss=$((miss+1)); done
  label $PACKS/$i "⚪ OFF"; say "- imported $(uname_of $PACKS/$i) ($n files, $miss missing)"
  [ $miss -gt 0 ] && echo "#ct missing $PACKS/$i $miss"   # the WebUI offers to delete them
  o=$(cat $PACKS/$i/orig_id 2>/dev/null); tile_auto $PACKS/$i "$MODS/$i" ${o:+"$MODS/$o"}; tiles_push
  ;;
remove)   # a pack, or a camtoggle module (no partition files: its folder can go at once, no reboot)
  case "$2" in $PACKS/?*) [ -d "$2" ] || { echo "- already removed"; exit 0; };; esac   # the same removal started twice
  valid "$2"
  if [ "$(kind_of $2)" = module ]; then
    [ -f $2/.camtoggle ] && [ ! -d $2/system ] || { echo "! this module is removed in KernelSU / Magisk"; exit 1; }
    [ "$(state $2)" = on ] && ct_off "$2"
    ID=$(prop_of $2 id); n=$(uname_of $2)
    for p in $(pgrep -f "$2/service.sh" 2>/dev/null); do kill $p 2>/dev/null; done   # its boot loop, if it ran
    rm -rf "$2" ${ID:+"$OVL/$ID"}; tile_prune; log "module removed without a reboot"; echo "- removed $n (refresh the root manager's list)"; exit 0
  fi
  [ "$(state $2)" = on ] && ct_off "$2"
  ID=$(prop_of $2 id); n=$(uname_of $2); rm -rf "$2" ${ID:+"$OVL/$ID"}; tile_prune; log "pack removed (with its overlays)"; echo "- removed $n"
  ;;
job)   # run a slow command in the background (the WebUI bridge blocks while a command runs): prints the job path
  shift; RD=$MDIR/webroot/run; mkdir -p $RD; find $RD -name 'job.*' -mmin +30 -delete 2>/dev/null
  J=$RD/job.$(date +%s).$$; rm -f $J.*; : > $J.out
  SS=; command -v setsid >/dev/null 2>&1 && SS=setsid
  # double fork + new session: the job survives the end of the WebUI's root shell. J.cancel (foreground fallback) stops a late start.
  ( cd /; CT_QUIET=1 $SS sh -c 'J=$1; shift; [ -f "$J.cancel" ] && exit 0; echo $$ > "$J.pid"; sh "$0" "$@" >> "$J.out" 2>&1; echo $? > "$J.rc"' \
      "$MDIR/ctm.sh" "$J" "$@" </dev/null >/dev/null 2>&1 & ) </dev/null >/dev/null 2>&1
  echo $J
  ;;
jobstat)   # prints the output so far. Exit code carries the state (works even if the bridge loses stdout):
           # 3 = not started, 4 = running, 20+rc = done (files kept until jobclean), 30 = killed
  case "$2" in $MDIR/webroot/run/job.*) ;; *) echo "! bad job"; exit 1;; esac
  cat $2.out 2>/dev/null
  [ -f $2.rc ] && exit $((20 + $(cat $2.rc)))
  [ -f $2.pid ] || exit 3
  alive $(cat $2.pid) && exit 4
  sleep 1; [ -f $2.rc ] && exit $((20 + $(cat $2.rc)))
  exit 30
  ;;
jobcancel) case "$2" in $MDIR/webroot/run/job.*) touch $2.cancel; [ -f $2.pid ] && exit 4; exit 0;; esac;;
jobclean) case "$2" in $MDIR/webroot/run/job.*) rm -f $2.*;; esac; exit 0;;
selftest) for i in 1 2 3; do echo "- selftest line $i"; sleep 1; done; echo "- selftest done";;
cycle)   # action button: a mod ON -> back to stock; stock -> the last mod that was ON with its overlays (else the 1st mod)
  set -- $(for m in $(units); do usable $m && echo $m; done)
  [ $# = 0 ] && { echo "! no camtoggle mods installed"; exit 0; }
  cur=; for m in "$@"; do [ "$(state $m)" = on ] && cur=$m; done
  if [ -n "$cur" ]; then ct_stock
  else
    l=$(head -1 $CT_HOME/last 2>/dev/null); nx=$1
    for m in "$@"; do [ "$m" = "$l" ] && nx=$m; done
    ovs=; [ "$nx" = "$l" ] && ovs=$(tail -n +2 $CT_HOME/last 2>/dev/null)
    first=1
    for o in $ovs; do [ -f $o/.ctoverlay ] || continue
      ov_on $o; first=0   # the 1st overlay turns its mod on too (one camera restart)
    done
    [ $first = 1 ] && ct_on $nx
  fi
  ct_buzz done; mgr_status; tiles_push; ct_autoclose   # the list line is right when the window closes (if the root manager re-reads it)
  ;;
*) echo "usage: ctm.sh info|list|files <dir>|on|off|toggle <dir>|stock|boot <dir> 0|1|log [n]|clearlog|scan|import <file>|remove <dir>|cycle";;
esac
