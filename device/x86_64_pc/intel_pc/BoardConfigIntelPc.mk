#
# Intel PCs in general (Intel NUCs): the board part. Included by the BoardConfig.mk of a device
# of this directory, after device/virt/virtio_x86_64/BoardConfig.mk. See intel_pc.mk.
#

TARGET_KERNEL_CONFIG_EXT += \
    device/x86_64_pc/intel_pc/intel_pc.config

# Nothing in Android loads a module because its hardware is there: each has to be named. A
# module without its hardware stays idle. iwlwifi takes the chip, iwlmvm or iwlmld (the
# newest chips) then runs it; the kernel would fetch them with a program that Android lacks.
BOARD_VENDOR_KERNEL_MODULES_LOAD += \
    e1000e.ko \
    igb.ko \
    igc.ko \
    iwlwifi.ko \
    iwlmvm.ko \
    iwlmld.ko

# USB network adapters (Realtek RTL8153/8156, ASIX): the way out where the PC's own network
# does not work.
BOARD_VENDOR_KERNEL_MODULES_LOAD += \
    r8152.ko \
    ax88179_178a.ko \
    asix.ko
