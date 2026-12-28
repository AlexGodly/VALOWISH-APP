#!/bin/bash
# $1 apk, $2 label
P=com.alexgodly.valowish; D=/data/data/$P/shared_prefs; F=$D/FlutterSharedPreferences.xml
adb root; sleep 3; adb uninstall $P >/dev/null 2>&1
adb install -g "$1"; python3 tool/smoke/seed.py > /tmp/seed.xml
adb shell mkdir -p $D; adb push /tmp/seed.xml $F >/dev/null
O=$(adb shell stat -c %u:%g /data/data/$P | tr -d '\r'); adb shell chown -R $O $D; adb shell chmod 771 $D; adb shell chmod 660 $F; adb shell restorecon -R /data/data/$P
adb logcat -c
A=$(adb shell cmd package resolve-activity --brief $P | tail -1 | tr -d '\r')
echo "== $2 start: $(adb shell am start -W -n $A | grep -E 'Status|TotalTime' | tr '\n' ' ')"; sleep 25
adb exec-out screencap -p > /tmp/$2-1.png
for i in 1 2 3 4 5 6; do adb shell input tap 540 1200; sleep 1; adb shell input tap 300 1700; sleep 1; adb shell input keyevent HOME; sleep 5; adb shell am start -n $A >/dev/null; sleep 4; done
adb shell input keyevent HOME; sleep 90; adb shell am start -n $A >/dev/null; sleep 12
adb exec-out screencap -p > /tmp/$2-2.png
echo "== $2 prefs: $(adb shell ls -la $D | tr '\n' ' ')"
echo "== $2 files: $(adb shell ls -la /data/data/$P/files/saved 2>&1 | tr '\n' ' ')"
echo "== $2 ANR: $(adb logcat -d | grep -c 'ANR in')  crash: $(adb logcat -d | grep -c 'FATAL EXCEPTION')  slow prefs: $(adb logcat -d | grep -ciE 'QueuedWork|Time required to fsync')  frames skipped: $(adb logcat -d | grep -oE 'Skipped [0-9]+ frames' | awk '{s+=$2} END {print s+0}')"
adb logcat -d | grep -iE 'ANR in|FATAL EXCEPTION|fsync|E/flutter' | head -12
adb shell dumpsys activity services $P | grep -E 'ServiceRecord|isForeground' | head -4
