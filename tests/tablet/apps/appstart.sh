#!/usr/bin/env bash
# Task 5: start each app once (launcher activity), wait, and check: process up, no am_crash or
# am_anr for it since the start, one screenshot. TAB_SERIAL=... appstart.sh OUTDIR
set -uo pipefail
exec < /dev/null
S="${TAB_SERIAL:?}"; out="$1"; mkdir -p "$out"
sh_() { adb -s "$S" shell "$@" 2>/dev/null | tr -d '\r'; }
sh_ input keyevent KEYCODE_WAKEUP; sleep 1; sh_ wm dismiss-keyguard; sleep 1
problems=0
for p in com.aurora.store com.google.android.apps.maps com.google.android.youtube org.videolan.vlc org.mozilla.firefox; do
    act="$(sh_ cmd package resolve-activity --brief -c android.intent.category.LAUNCHER -a android.intent.action.MAIN "$p" | tail -n 1)"
    since="$(sh_ date '+%m-%d %H:%M:%S.000')"
    # single quotes for the device's shell: YouTube's activity is ...Shell$HomeActivity
    r="$(sh_ am start -W -n "'$act'" | grep -E '^Status|^TotalTime|^LaunchState' | tr '\n' ' ')"
    sleep 8
    pid="$(sh_ pidof "$p")"
    crash="$(sh_ logcat -b events -d -T "$since" | grep -E 'am_crash|am_anr' | grep -c "$p")"
    top="$(sh_ dumpsys activity activities | grep -m1 -E 'topResumedActivity' | sed 's/^ *//')"
    adb -s "$S" exec-out screencap -p > "$out/${p##*.}.png" 2>/dev/null
    if [[ -n "$pid" && "$crash" == 0 && ( "$top" == *"$p"* || "$top" == *GrantPermissionsActivity* ) ]]; then printf 'ok      %-30s %s %s\n' "$p" "$r" "$([[ "$top" == *GrantPermissionsActivity* ]] && echo '(asks for a permission)')"
    else printf 'PROBLEM %-30s pid=%s crashes=%s %s | %s\n' "$p" "${pid:-none}" "$crash" "$r" "$top"; problems=$((problems+1)); fi
done
sh_ input keyevent KEYCODE_HOME
echo "problems: $problems"; exit "$problems"
