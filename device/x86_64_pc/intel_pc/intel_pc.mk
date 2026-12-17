#
# Intel PCs in general (Intel NUCs): the product part, which is firmware. Not a device of its
# own: the notebook's image (device/x86_64_pc/tm1709) includes it and so is the image for both.
# Inherited by the device's device.mk; the board part is BoardConfigIntelPc.mk. Which NUC has
# which part, and what was tried where: docs/notes/intel-pc.md.
#

PRODUCT_SOONG_NAMESPACES += \
    device/x86_64_pc/intel_pc

# Graphics. Up to the 11th generation the GPU draws without any firmware, and the "dmc" files
# only let the display part save power. From the 12th on it needs the "guc" file to draw.
#   6th-10th generation, Celerons   skl, bxt, glk, icl      firmware/ (kbl: the notebook's)
#   11th to 14th ("Core Ultra")     tgl, adl, mtl           external/linux-firmware
PRODUCT_PACKAGES += \
    intel_pc_firmware_i915 \
    linux_firmware_i915_tgl \
    linux_firmware_i915_adl \
    linux_firmware_i915_mtl

# Wi-Fi and Bluetooth: one file for each pair of radio and controller. external/linux-firmware
# has those of AX201 and AX211 as laptops have them, and BE200; firmware/ has the others.
PRODUCT_PACKAGES += \
    intel_pc_firmware_iwlwifi \
    intel_pc_firmware_bluetooth \
    linux_firmware_iwlwifi-QuZ-a0-hr-b0-77 \
    linux_firmware_iwlwifi-so-a0-gf-a0-89 \
    linux_firmware_iwlwifi-so-a0-gf-a0-pnvm \
    linux_firmware_iwlwifi-gl-c0-fm-c0-101 \
    linux_firmware_iwlwifi-gl-c0-fm-c0-pnvm \
    linux_firmware_btusb-ibt_ax201 \
    linux_firmware_btusb-ibt_ax211 \
    linux_firmware_btusb-ibt_be200

# USB network adapters with Realtek's RTL8153 and RTL8156
PRODUCT_PACKAGES += \
    linux_firmware_r8152
