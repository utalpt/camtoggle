# camtoggle test (reads only): quick settings grid, camtoggle tiles and the log lines about them
echo "== grid (camtoggle tiles)"; settings get secure sysui_qs_tiles | tr ',' '\n' | grep -n "camtoggle"
echo "== tiles.conf (slot = line)"; grep -n . /data/adb/camtoggle/tiles.conf 2>/dev/null
echo "== log"; grep -E "quick settings|tile [0-9]+ added|imported" /data/local/tmp/camtoggle.log 2>/dev/null | tail -20
