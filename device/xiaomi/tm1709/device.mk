#
# Xiaomi Mi Laptop 15.6 (TIMI TM1709), booted from an SD card.
#
# This is LineageOS's virtio_x86_64 device (a generic UEFI PC with Intel graphics
# support) plus what the notebook needs. Product makefiles are read parent first:
# everything set here is visible to the files inherited below, and anything those
# files assign with ":=" cannot be changed from here.
#

# Compact layout: no A/B slots, 5 GiB system image (EFI, super 4 GB, boot, recovery, ...).
# virt-common.mk has "AB_OTA_UPDATER ?= true".
AB_OTA_UPDATER := false

# Own prebuilt kernel directory (device/virt/kernel-virtio/6.18-tm1709/...), so the
# notebook kernel does not replace the one built for the virtual machine.
TARGET_PREBUILT_KERNEL_USE := 6.18-tm1709

# The system modules (APEX) stay uncompressed in the system partition. By default 27 of
# them are compressed; Android unpacks those to /data at first boot (340 MB) and from the
# second boot on reads them from there, through dm-verity in "restart_on_corruption" mode
# (apexd mounts every module that it unpacked this way; "dmctl table com.android.wifi").
# The notebook's USB card reader now and then returns wrong data without an error
# (README.md), and a single such read in one of those modules restarts the machine at
# once and without a message. An uncompressed module is mounted from /system as it is,
# without verity: a wrong read there damages what one process sees and leaves a log.
# Set after three boots in a row restarted about 65 s in, with nothing in the log, while
# the card's contents were intact (2026-11-15; that those restarts were verity is the
# likely explanation, not a proven one). What makes the reader return wrong data at that
# point of the boot was found the same night and is dealt with by tm1709_readerguard
# below; this stays as the second line of defence.
PRODUCT_COMPRESSED_APEX := false

# Six times Android's time limits (process start, answer to input, broadcasts, services,
# the system server's watchdog). The system runs from a card in a USB reader that delivers
# about 8 MB/s, and much less to one process while the others start. A process has 15 s to
# finish starting; a car build doubles that (ro.hw_timeout_multiplier=2 in AOSP's
# car_generic_system.mk) and, having no "wait or close" dialog, kills whatever misses a
# limit. In the first two boots of the car image of 2026-11-16 that hit Google Maps (the
# map card of the home screen stayed red), microG and the media provider; the day before,
# SystemUI and the phone app. In the VM, with the card file limited to 2 MB/s and an empty
# page cache, Google Maps shows its first screen 80 s after its start: with the factor 2
# it is killed 37 s in and has to be started again, with 6 it is not killed. The price: an
# app that really hangs is closed after 30 s instead of 10.
# The car build's own value has to give way for this, which needs
# patches/packages/services/Car/0001-hw-timeout-multiplier-can-be-overridden.patch: two
# different values for one property stop the build.
PRODUCT_PRODUCT_PROPERTIES += ro.hw_timeout_multiplier=6

$(call inherit-product, device/virt/virtio_x86_64/device.mk)

TM1709_PATH := device/xiaomi/tm1709

PRODUCT_SOONG_NAMESPACES += \
    $(TM1709_PATH)

# Storage: fstab with /data on the "userdata" partition of the card
# (selected with androidboot.fstab_suffix, see BoardConfig.mk)
PRODUCT_PACKAGES += \
    fstab.tm1709 \
    fstab.tm1709.vendor_ramdisk

# Kernel log and logcat of the last three boots, kept on the unencrypted cache
# partition so that a boot that fails can be examined on another machine
# (configs/bootlog/bootlog.sh; read with scripts/card-check.py)
PRODUCT_PACKAGES += \
    tm1709_bootlog

# Closes the USB device node of the card reader that the system runs from, before
# Android's USB service can open it. That service asks every USB device for its name
# strings when the system server is ready, and this reader returns wrong data for a read
# that is in progress when such a request arrives: the cause of the bad boots of
# 2026-11-15 (configs/readerguard/readerguard.sh; README.md, "Reading the card").
PRODUCT_PACKAGES += \
    tm1709_readerguard

# Firmware, installed to /vendor/firmware. The kernel asks ueventd for firmware
# (dlkm_loader_mainline.rc sets force_sysfs_fallback), and ueventd looks there.
#   Wi-Fi     rtw88/rtw8821c_fw.bin              (external/linux-firmware-mainline)
#   Ethernet  rtl_nic/rtl8168*.fw                (external/linux-firmware-mainline)
#   Bluetooth rtl_bt/rtl8821c_{fw,config}.bin    (this directory, see firmware/README.md)
#   Graphics  i915/kbl_dmc_ver1_04.bin           (this directory, see firmware/README.md)
PRODUCT_PACKAGES += \
    linux_firmware_rtw88-rtw8821c \
    linux_firmware_r8168 \
    tm1709_firmware_bluetooth \
    tm1709_firmware_i915
