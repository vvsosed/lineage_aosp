#
# AOSP product for the Xiaomi Mi Laptop 15.6 (TIMI TM1709).
# Same structure as device/virt/virtio_x86_64/aosp_virtio_x86_64.mk.
#

$(call inherit-product, $(SRC_TARGET_DIR)/product/core_64_bit_only.mk)
$(call inherit-product, $(SRC_TARGET_DIR)/product/full_base.mk)

# Settings an AOSP product needs in the LineageOS tree (kept in this project)
$(call inherit-product, device/shared/products/aosp_in_lineage_tree.mk)

$(call inherit-product, device/x86_64_pc/tm1709/device.mk)

# Packages that are allowed to be missing, as in the upstream AOSP virtio product.
$(call enforce-product-packages-exist,\
    android.hardware.health@2.0-impl-default.recovery \
    com.android.ranging \
    DeviceDiagnostics \
    product_manifest.xml \
    uprobestats)

PRODUCT_NAME := aosp_tm1709
PRODUCT_DEVICE := tm1709
PRODUCT_BRAND := Xiaomi
PRODUCT_MANUFACTURER := Xiaomi
PRODUCT_MODEL := Mi Laptop 15.6

PRODUCT_VENDOR_PROPERTIES += \
    ro.soc.manufacturer=Intel \
    ro.soc.model=i5-8250U
