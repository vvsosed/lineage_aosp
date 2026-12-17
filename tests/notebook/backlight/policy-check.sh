#!/bin/bash
# Does a compiled SELinux policy let the composer set the backlight?
#   policy-check.sh POLICY_FILE      (from the device: adb exec-out su 0 cat /sys/fs/selinux/policy)
# sepolicy-analyze has no "is this allowed" query, but its neverallow check reports a rule
# that allows what a statement forbids: a reported violation means "allowed". It reports
# when any one permission of a set is allowed, so every permission is asked on its own.
source "$(dirname "${BASH_SOURCE[0]}")/../../../scripts/env.sh"
tool=$AOSP_OUT/host/linux-x86/bin/sepolicy-analyze
ok=0
while read -r what source target perms; do
    missing=""
    for p in $perms; do
        "$tool" "$1" neverallow -n "neverallow $source $target $p;" 2>&1 | grep -q "violated by allow" || missing+=" $p"
    done
    if [[ -z "$missing" ]]; then echo "allowed   $what ($source $target: $perms)"
    else echo "MISSING   $what ($source $target:$missing)"; ok=1; fi
done <<'RULES'
list-/sys/class/backlight hal_graphics_composer_default vendor_sysfs_backlight:dir open read search
follow-the-device-link    hal_graphics_composer_default sysfs:lnk_file read
enter-the-device-dir      hal_graphics_composer_default sysfs_gpu:dir search
read-its-files            hal_graphics_composer_default sysfs_gpu:file open read
write-its-files           hal_graphics_composer_default sysfs_gpu:file open write
ueventd-may-chown         ueventd sysfs_gpu:file setattr
RULES
exit $ok
