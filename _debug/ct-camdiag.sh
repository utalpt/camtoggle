# camtoggle test (reads only): camera reopen after a switch
echo "== log (last switch)"; tail -40 /data/local/tmp/camtoggle.log
echo "== camera lines"; grep -E "in front|\[camera\]" /data/local/tmp/camtoggle.log | tail -8
echo "== gcam processes now"; ps -A -o PID,NAME 2>/dev/null | grep -iE "gcam|google.android.GoogleCamera|camera" | head
echo "== top-app cpuset now"; for p in $(cat /dev/cpuset/top-app/cgroup.procs 2>/dev/null); do cat /proc/$p/cmdline 2>/dev/null | tr '\0' ' ' | cut -c1-60; echo; done | grep -v '^$' | sort -u | head -15
echo "== camera launcher activity"; cmd package resolve-activity --brief -c android.intent.category.LAUNCHER com.android.camera 2>&1 | tail -2
echo "== timing: dumpsys activity activities"; s=$(date +%s%N); dumpsys activity activities 2>/dev/null | grep -m1 -E "topResumedActivity|mResumedActivity"; e=$(date +%s%N); echo "$(( (e - s) / 1000000 )) ms"
echo "== setsid"; command -v setsid
