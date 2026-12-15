#
# LineageOS product for the Xiaomi Mi Laptop 15.6 (TIMI TM1709).
#
# Needed for the kernel stage: only lineage_* products can build the kernel from
# source. It is also the fallback if the AOSP product will not build.
#

$(call inherit-product, $(SRC_TARGET_DIR)/product/core_64_bit_only.mk)
$(call inherit-product, $(SRC_TARGET_DIR)/product/full_base.mk)

$(call inherit-product, vendor/lineage/config/common_full_tablet_wifionly.mk)

$(call inherit-product, device/x86_64_pc/tm1709/device.mk)

PRODUCT_NAME := lineage_tm1709
PRODUCT_DEVICE := tm1709
PRODUCT_BRAND := Xiaomi
PRODUCT_MANUFACTURER := Xiaomi
PRODUCT_MODEL := Mi Laptop 15.6

PRODUCT_VENDOR_PROPERTIES += \
    ro.soc.manufacturer=Intel \
    ro.soc.model=i5-8250U
