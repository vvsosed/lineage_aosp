#!/usr/bin/env bash
# The map card must get its map back after the map's task or a process is taken away.
# A TEST VM ONLY, at the laptop's size (VM_RES=1920x1080): it removes tasks and ends the
# launcher and the maps app again and again.
#   tests/notebook/car-map/vm-card-lost-test.sh [LAUNCHER RESTARTS, default 10]   (exit code = failures)
# The launcher's restarts find a fault that needs two events some ten milliseconds apart
# (docs/notes/car-map.md, the fourth way to a white card): 1 run in 50 met it before the
# repair, so only a count of 200 or more says something about it. With that fault Android
# gives a start of the map up after 20 s, and with the second repair alone the map then
# comes back by itself 2 s later. So a new launcher gets 10 s for its map (it has needed
# 3 s at most in 400 restarts), and a start that Android gave up is a failure wherever the
# test did not make it (case 6 makes one).
# The run stops at the first card without a map and leaves the VM as it is, for a look at
# it; a start of the launcher anew ("am force-stop" of it) brings the map back there.
# The seconds it prints include the launcher's own wait before it starts the map again: 2 s,
# doubled for each loss within two minutes, at most 30 s. A new launcher process does not wait.
set -u
exec < /dev/null
restarts="${1:-10}"
export ANDROID_SERIAL=localhost:5555
launcher=com.android.car.carlauncher
fails=0
holding=0
flag=/data/local/tmp/card-lost-test-thaw
trap '(( holding )) && adb shell "su 0 touch $flag" > /dev/null 2>&1' EXIT
su0() { adb shell "su 0 sh -c '$*'" | tr -d '\r'; }
# "white": the card beside the panel has lost its map.
map() { adb exec-out screencap -p | magick png:- -crop 1400x850+460+100 +repage -format '%[fx:standard_deviation]' info: | awk '{print ($1 < 0.01) ? "white" : "map"}'; }
# Waits until the card shows a map again, at most $1 seconds; prints the seconds or "white".
back() {
    local t0=$SECONDS
    while (( SECONDS - t0 < $1 )); do
        sleep 2
        if [[ "$(map)" == map ]]; then echo $((SECONDS - t0)); return; fi
    done
    echo white
}
# The task in the card: in a car build only a task view's task is in multi-window mode.
card_task() { adb shell dumpsys activity activities | grep -m1 -E '^ +\* Task\{.*mode=multi-window' | tr -d '\r'; }
check() {   # NAME SECONDS-OR-WHITE LIMIT
    if [[ "$2" == white ]]; then
        echo "FAIL  $1: no map in the card after $3 s"; fails=$((fails + 1))
        echo "      the VM is left as it is"; summary; exit "$fails"
    fi
    echo "ok    $1: the map is back after $2 s"
}
# The system's log since the start (the three lines counted here are the system server's).
syslog() { adb logcat -d -b system -t "$since" 2>/dev/null; }
# Starts of an activity that Android gave up because the process for it never reported.
gave_up() { local n; n="$(syslog | grep -a -c 'is removed with pending start')"; echo "${n:-0}"; }
summary() {
    local log; log="$(syslog)"
    echo "      since the start: $(grep -a -c "Killing .*:$app/.*: remove task" <<< "$log") kills of the maps app for a removed task," \
         "$(grep -a -c "remove task: not killing .*$app" <<< "$log") kept from one, $(grep -a -c 'is removed with pending start' <<< "$log") starts that Android gave up"
}

[[ "$(adb shell getprop sys.boot_completed | tr -d '\r')" == 1 ]] || { echo "no VM that has started"; exit 1; }
[[ "$(adb shell getprop ro.boot.qemu | tr -d '\r')$(adb shell ls -d /sys/bus/virtio/devices/virtio0 2>/dev/null)" ]] || { echo "this is not a VM"; exit 1; }
[[ "$(adb shell wm size | grep -c 1920x1080)" == 1 ]] || { echo "the VM has to run with VM_RES=1920x1080"; exit 1; }
command -v magick > /dev/null || { echo "needs ImageMagick (magick)"; exit 1; }
adb shell input keyevent KEYCODE_WAKEUP; adb shell input keyevent HOME; sleep 4
[[ "$(map)" == map ]] || { echo "the card shows no map at the start: start the launcher anew or the VM"; exit 1; }
task="$(card_task)"
app="$(sed -E 's/.* A=[0-9]+:([^ ]+) .*/\1/' <<< "$task")"
[[ "$app" == *.* ]] || { echo "no task in the card: '$task'"; exit 1; }
since="$(adb shell "date +'%m-%d %H:%M:%S.000'" | tr -d '\r')"
echo "the map in the card: $app"

# 1. The task is removed while its app lives. Android closes it in a transition and tells the
#    shell that the task is gone only afterwards: the order that left the shell's task view
#    removing every later task.
su0 "am stack remove $(sed -E 's/.*#([0-9]+) .*/\1/' <<< "$task")" > /dev/null
check "the map's task removed" "$(back 40)" 40
sleep 3
# 2. The same twice more: the first new task after a removal is not the last one that holds.
for n in 2 3; do
    su0 "am stack remove $(card_task | sed -E 's/.*#([0-9]+) .*/\1/')" > /dev/null
    check "the map's task removed, time $n" "$(back 40)" 40
    sleep 3
done
# 3. The app is stopped as from Settings, and its process is killed.
su0 "am force-stop --user 10 $app"
check "the maps app stopped" "$(back 40)" 40
sleep 3
su0 "kill -9 \$(pidof $app)"
check "the maps app killed" "$(back 40)" 40
sleep 3
# 4. The launcher's process ends: SystemUI removes the card's task and the new launcher
#    starts the map in a new one, all within a second.
slowest=0
for n in $(seq 1 "$restarts"); do
    su0 "am force-stop --user 10 $launcher"
    s="$(back 10)"
    [[ "$s" == white ]] && check "the launcher's process ended, time $n of $restarts" white 10
    (( s > slowest )) && slowest=$s
done
echo "ok    the launcher's process ended $restarts times: the map was back each time, at the latest after $slowest s"
su0 "kill -9 \$(pidof $launcher)"
check "the launcher killed" "$(back 10)" 10
# 5. Up to here Android must not have given a start up: with the first fault it does (the
#    app's new process is killed for the removed task and never reports).
before="$(gave_up)"
if (( before > 0 )); then
    echo "FAIL  Android gave $before start(s) of the map up (\"is removed with pending start\" in its log)"; fails=$((fails + 1))
else
    echo "ok    Android gave no start of the map up"
fi
sleep 3
# 6. A start that Android gives up, made on purpose: the app's next process is frozen from
#    its birth (its control group), never reports, and Android takes the start back after
#    20 s. The launcher's next start must hold; before the second repair every later task
#    was removed at once. The case also shows that the count of case 5 sees such a start in
#    this build's log. It comes after a new launcher, whose waits begin at 2 s again.
freeze="/sys/fs/cgroup/apps/uid_$(su0 "stat -c %u /data/user/10/$app")/cgroup.freeze"
if [[ "$(su0 "ls $freeze 2>/dev/null")" != "$freeze" ]]; then
    echo "FAIL  the maps app has no control group to freeze its next process in"; fails=$((fails + 1))
else
    holding=1
    su0 "rm -f $flag; setsid sh -c \"while [ ! -e $flag ]; do echo 1 > $freeze; done; echo 0 > $freeze; rm -f $flag\" < /dev/null > /dev/null 2>&1 &"
    sleep 1
    t0=$SECONDS
    su0 "kill -9 \$(pidof $app)"
    gave=
    while (( SECONDS - t0 < 45 )); do
        sleep 1
        if (( $(gave_up) > before )); then gave=$((SECONDS - t0)); break; fi
    done
    su0 "touch $flag"; holding=0
    if [[ -z "$gave" ]]; then
        echo "FAIL  Android did not give the held start up within 45 s: the count of case 5 proves nothing"; fails=$((fails + 1))
        check "the maps app killed and its next process held" "$(back 40)" 40
    else
        check "a start that Android gave up (after $gave s)" "$(back 40)" 40
        more=$(( $(gave_up) - before - 1 ))
        if (( more != 0 )); then
            echo "FAIL  $more more start(s) given up than the one made on purpose"; fails=$((fails + 1))
        fi
    fi
fi
summary
echo "failures: $fails"
exit "$fails"
