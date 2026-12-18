#
# Android Automotive (AOSP) for the Xiaomi Mi Laptop 15.6 (TIMI TM1709).
#
# The notebook configuration of device/x86_64_pc/tm1709 (kernel, firmware, fstab, GRUB
# entries, two-slot disk layout), with AOSP's car product in place of the PC/tablet one.
# It is a device of its own (tm1709_car) only so that its build output gets its own
# directory, out/target/product/tm1709_car, next to the PC build. It uses the kernel that
# was built for tm1709; there is no kernel stage for this device.
#

# Has to be the first line; device/shared/products/aosp_car.mk explains why.
PRODUCT_IS_AUTOMOTIVE := true

# Android's camera service, for the notebook's webcam (device/x86_64_pc/tm1709/device.mk has
# the camera's own service). AOSP's car product switches it off unless this is set
# (packages/services/Car/car_product/build/car_generic_system.mk): it sets
# config.disable_cameraservice=true, with which no app gets a camera whatever the
# hardware, and installs HideCameraApps, a package that only keeps camera apps out of the
# image. Set here, before the inherit lines, because that file is read after this one.
ENABLE_CAMERA_SERVICE := true

$(call inherit-product, $(SRC_TARGET_DIR)/product/core_64_bit_only.mk)

# Android Automotive, in place of full_base.mk
$(call inherit-product, device/shared/products/aosp_car.mk)

# Settings an AOSP product needs in the LineageOS tree
$(call inherit-product, device/shared/products/aosp_in_lineage_tree.mk)

# The notebook
$(call inherit-product, device/x86_64_pc/tm1709/device.mk)

PRODUCT_NAME := aosp_tm1709_car
PRODUCT_DEVICE := tm1709_car
PRODUCT_BRAND := Xiaomi
PRODUCT_MANUFACTURER := Xiaomi
PRODUCT_MODEL := Mi Laptop 15.6 Car

PRODUCT_VENDOR_PROPERTIES += \
    ro.soc.manufacturer=Intel \
    ro.soc.model=i5-8250U

# The debug panel on the home screen: the app under test and its log, in the media panel's
# place (patches/packages/apps/Car/Launcher/0002; debugpanel/debugpanel.cpp collects the
# data; debugpanel/tm1709-debugpanel.rc switches it on, on the notebook only).
PRODUCT_PACKAGES += \
    tm1709-debugpanel

# The log reaches further back: 4 MiB for each buffer, where Android has 256 KiB. logd takes
# the property only on a car build (system/logging/logd/LogSize.cpp).
PRODUCT_PRODUCT_PROPERTIES += \
    ro.logd.size=4M
