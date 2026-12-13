#!/system/bin/sh
case $0 in */*) D=${0%/*};; *) D=.;; esac
exec /system/bin/sh "$(cd "$D" && pwd)/ctm.sh" cycle
