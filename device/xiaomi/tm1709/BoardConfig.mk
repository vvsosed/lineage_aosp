#
# Xiaomi Mi Laptop 15.6 (TIMI TM1709), booted from an SD card.
#
# The virtio_x86_64 board with the changes a real notebook needs. DEVICE_PATH stays
# device/virt/virtio_x86_64 (set by its device.mk), so the include below works as is.
#

include device/virt/virtio_x86_64/BoardConfig.mk

TM1709_PATH := device/xiaomi/tm1709

# /data is the GPT partition "userdata" on the same card, not a second disk "vdb".
# androidboot.hardware stays "virtio" so that the init scripts, HAL names and SELinux
# rules of the virtio device keep applying; only the fstab is replaced.
BOARD_BOOTCONFIG := $(filter-out androidboot.partition_map=%,$(BOARD_BOOTCONFIG))
BOARD_BOOTCONFIG += \
    androidboot.fstab_suffix=tm1709
TARGET_RECOVERY_FSTAB := $(TM1709_PATH)/configs/fstab/fstab.tm1709

# GRUB: the notebook's own menu entries, booted by default.
# LineageOS's Intel GPU entries (device/virt/virtio_x86_64/bootmgr/grub/grub-boot.cfg) are
# left out because they no longer work: they use GRUB variables that the common config
# stopped defining, and stop with "error: Path / is unsupported for boot".
TARGET_GRUB_BOOT_CONFIGS := $(filter-out device/virt/virtio_x86_64/bootmgr/grub/grub-boot.cfg,$(TARGET_GRUB_BOOT_CONFIGS))
TARGET_GRUB_BOOT_CONFIGS += $(TM1709_PATH)/bootmgr/grub/grub-boot.cfg

# The USB card reader that holds the card (14cd:1212, "Generic Mass Storage Device")
# returns wrong data now and then when several files are read at the same time: garbage, or
# the data of another address, with no error reported. With transfers of at most 32 KiB
# that is much rarer, but it still happens (one of the first three boots read a damaged
# library). "m" is usb-storage's setting for that (at most 64 sectors per transfer). It is
# on the kernel command line so that it holds from the first read, and it does not affect
# any other reader.
BOARD_KERNEL_CMDLINE += \
    usb-storage.quirks=14cd:1212:m

# Kernel: notebook drivers; internal NVMe and SATA disks are deliberately left out
TARGET_KERNEL_CONFIG_EXT += \
    $(TM1709_PATH)/configs/kernel/tm1709.config

# Wi-Fi driver (pulls in rtw88_8821c, rtw88_pci, rtw88_core and mac80211)
BOARD_VENDOR_KERNEL_MODULES_LOAD += \
    rtw88_8821ce.ko

# SELinux
BOARD_VENDOR_SEPOLICY_DIRS += \
    $(TM1709_PATH)/sepolicy/vendor
