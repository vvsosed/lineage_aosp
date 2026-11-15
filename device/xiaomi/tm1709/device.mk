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
