# camtoggle test: sends the tiles their current state by hand (what tiles_push does after each switch)
o=$(CT_NS=1 sh /data/adb/modules/camtoggle-manager/ctm.sh tilestat 2>&1)
echo "tilestat:"; echo "$o"
am broadcast -f 0x20 -n com.camtoggle.tiles/.Refresh --es stat "$o"
