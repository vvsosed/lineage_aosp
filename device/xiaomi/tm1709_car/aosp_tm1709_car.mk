#
# Android Automotive (AOSP) for the Xiaomi Mi Laptop 15.6 (TIMI TM1709).
#
# The notebook configuration of device/xiaomi/tm1709 (kernel, firmware, fstab, GRUB
# entries, two-slot disk layout), with AOSP's car product in place of the PC/tablet one.
# It is a device of its own (tm1709_car) only so that its build output gets its own
# directory, out/target/product/tm1709_car, next to the PC build. It uses the kernel that
# was built for tm1709; there is no kernel stage for this device.
#

# Has to be the first line; device/local/products/aosp_car.mk explains why.
PRODUCT_IS_AUTOMOTIVE := true

$(call inherit-product, $(SRC_TARGET_DIR)/product/core_64_bit_only.mk)

# Android Automotive, in place of full_base.mk
$(call inherit-product, device/local/products/aosp_car.mk)

# Settings an AOSP product needs in the LineageOS tree
$(call inherit-product, device/local/products/aosp_in_lineage_tree.mk)

# The notebook
$(call inherit-product, device/xiaomi/tm1709/device.mk)

PRODUCT_NAME := aosp_tm1709_car
PRODUCT_DEVICE := tm1709_car
PRODUCT_BRAND := Xiaomi
PRODUCT_MANUFACTURER := Xiaomi
PRODUCT_MODEL := Mi Laptop 15.6 Car

PRODUCT_VENDOR_PROPERTIES += \
    ro.soc.manufacturer=Intel \
    ro.soc.model=i5-8250U
