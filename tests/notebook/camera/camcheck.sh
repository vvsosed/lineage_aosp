#!/bin/bash
# Reads the camera state of the notebook (or of a VM) over adb and prints it.
# Reads only: it starts no app, opens no camera and presses nothing, so the camera's
# light stays as it is.
#
#     camcheck.sh ADDRESS[:PORT]         (VM: localhost)
#
# What a good state looks like is said in each line's label.
set -u
dev="${1:?usage: camcheck.sh ADDRESS[:PORT]}"
[[ "$dev" == *:* ]] || dev="$dev:5555"
a() { adb -s "$dev" "$@" < /dev/null; }

echo "build:                         $(a shell getprop ro.build.date)"
echo "camera service switched off:   '$(a shell getprop config.disable_cameraservice)'   (empty = on)"
echo "video devices of the kernel (a webcam has two; owner media:camera):"
a shell 'ls -lZ /dev/video* 2>&1' | sed 's/^/    /'
echo "service of the camera hardware: $(a shell 'service check android.hardware.camera.provider.ICameraProvider/external/0' | tr -d '\r')"
echo "camera processes:"
a shell 'ps -A -o PID,USER,NAME' | grep -E 'camera' | sed 's/^/    /'
echo "what Android's camera service says:"
tmp=$(mktemp)
a shell 'dumpsys media.camera' > "$tmp" 2>&1
grep -E 'Number of camera devices|Number of normal camera|Device [0-9]+ maps to|^ *Camera [0-9]+ |Facing:|Device is closed|Device is open|Client package|Supported hardware level|Lens facing' "$tmp" \
    | awk '!seen[$0]++' | head -20 | sed 's/^/    /'
rm -f "$tmp"
echo "camera features:               $(a shell 'pm list features' | grep camera | tr -d '\r' | tr '\n' ' ')"
echo "refused by SELinux since boot (camera processes and video devices; none expected):"
den=$(mktemp)
a shell 'su 0 dmesg' | grep -E 'avc: +denied' | grep -E 'camera|video_device' > "$den"
grep -v 'tcontext=u:object_r:vendor_camera_prop:s0' "$den" | sed -E 's/^.*avc: +denied/    denied/' | cut -c1-200 | awk '!seen[$0]++' | head -10
# LineageOS's android.hardware.Camera reads the properties vendor.camera.aux.packagelist
# and ...packageexcludelist (lists of apps that may or may not see extra cameras) in every
# process that asks for the list of cameras. The family labels vendor.camera.* as a
# property of the vendor's own, so the read is refused and the default applies: every app
# sees every camera. One or two lines per such process; nothing depends on them.
echo "    (not counted: $(grep -c 'tcontext=u:object_r:vendor_camera_prop:s0' "$den") reads of the property vendor.camera.aux.*, refused and harmless)"
rm -f "$den"
echo "camera app:"
a shell 'pm list packages --user 10 org.lineageos.aperture' | tr -d '\r' | sed 's/^/    /'
a shell 'dumpsys package org.lineageos.aperture' | grep -E 'android.permission.(CAMERA|RECORD_AUDIO): granted' | awk '!seen[$0]++' | sed 's/^ */    /'
echo "the camera service's own log lines since boot (errors only; after an unplug one"
echo "\"deviceRemoved: cannot find camera device to remove /dev/video1\" is normal):"
a shell 'logcat -d -b main,system -s ExtCamPrvdr:E ExtCamDev:E ExtCamDevSsn:E ExtCamUtils:E CameraProviderManager:E' 2>/dev/null | grep -vE '^-+ beginning' | tail -8 | cut -c1-200 | sed 's/^/    /'
