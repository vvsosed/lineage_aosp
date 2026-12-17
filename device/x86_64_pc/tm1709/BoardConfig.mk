#
# Xiaomi Mi Laptop 15.6 (TIMI TM1709), booted from an SSD in its internal M.2 slot (SATA).
#
# The virtio_x86_64 board with the changes a real notebook needs. DEVICE_PATH stays
# device/virt/virtio_x86_64 (set by its device.mk), so the include below works as is.
#

include device/virt/virtio_x86_64/BoardConfig.mk

TM1709_PATH := device/x86_64_pc/tm1709

# /data is the GPT partition "userdata" on the same disk, not a second disk "vdb".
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

# Kernel: notebook drivers, with SATA for an SSD in the internal M.2 slot
TARGET_KERNEL_CONFIG_EXT += \
    $(TM1709_PATH)/configs/kernel/tm1709.config

# The drivers of other Intel PCs, NVMe among them: the same image also starts an Intel NUC
include device/x86_64_pc/intel_pc/BoardConfigIntelPc.mk

# Wi-Fi driver (pulls in rtw88_8821c, rtw88_pci, rtw88_core and mac80211)
BOARD_VENDOR_KERNEL_MODULES_LOAD += \
    rtw88_8821ce.ko

# Wi-Fi: the driver's "deep" power-save mode off. With it (the driver's default for this
# chip) the chip's firmware stops answering: "firmware failed to leave lps state" every
# two seconds from some minutes after boot, and after hours "failed to send h2c command"
# without end and a network that loses nearly every packet. A known fault of the RTL8821CE
# that the driver's maintainers leave to a setting per machine. Ordinary Wi-Fi power
# saving stays on. The module loader takes "module.parameter=value" from the kernel
# command line; check with: cat /sys/module/rtw88_core/parameters/disable_lps_deep
BOARD_KERNEL_CMDLINE += \
    rtw88_core.disable_lps_deep=Y

# SELinux
BOARD_VENDOR_SEPOLICY_DIRS += \
    $(TM1709_PATH)/sepolicy/vendor

# SELinux of this device's system_ext programs: the parameter parser of the microphone gain
# controls (audio/parameter_parser)
SYSTEM_EXT_PRIVATE_SEPOLICY_DIRS += \
    $(TM1709_PATH)/sepolicy/system_ext/private
