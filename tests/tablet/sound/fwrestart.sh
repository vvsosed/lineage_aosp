#!/system/bin/sh
# Runs on the tablet as root, detached. Restarts the framework (zygote, and with it system_server
# and every app) while audioserver is held back: audioserver starts DELAY seconds after the
# framework's AudioService began, as a slow audio start at boot does. DELAY 0: audioserver is
# left running (a plain framework restart). Output: /data/local/tmp/fwrestart.log.
#   setsid nohup sh /data/local/tmp/fwrestart.sh DELAY
exec </dev/null >/data/local/tmp/fwrestart.log 2>&1
d=${1:-8}
ts() { date +%H:%M:%S.%N | cut -c1-12; }
since=$(date +'%m-%d %H:%M:%S.000')
echo "since=$since"
echo "delay=$d client_wait_ms=$(getprop audio.service.client_wait_ms)"
echo "$(ts) stop zygote"
stop zygote_secondary; stop zygote
if [ "$d" != 0 ]; then echo "$(ts) stop audioserver"; stop audioserver; fi
sleep 2
echo "$(ts) start zygote"
start zygote; start zygote_secondary
if [ "$d" != 0 ]; then
    timeout 120 logcat -T "$since" -e '^StartAudioService$' -m 1 >/dev/null
    echo "$(ts) AudioService began"
    sleep "$d"
    echo "$(ts) start audioserver"; start audioserver
fi
timeout 180 logcat -b events -T "$since" -m 1 boot_progress_enable_screen:I '*:S' >/dev/null
echo "$(ts) framework up: $(logcat -b events -d -T "$since" | grep -c boot_progress_enable_screen) enable_screen line(s)"
echo "$(ts) $(logcat -d -T "$since" | grep -m1 'StartAudioService took' | sed 's/^.*: //')"
echo done
