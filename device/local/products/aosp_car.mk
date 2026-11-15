#
# What makes one of this project's AOSP products an Android Automotive product.
# A car product inherits this file where the other products inherit full_base.mk:
#
#   PRODUCT_IS_AUTOMOTIVE := true                       (first line of the product file)
#   $(call inherit-product, $(SRC_TARGET_DIR)/product/core_64_bit_only.mk)
#   $(call inherit-product, device/local/products/aosp_car.mk)
#   $(call inherit-product, device/local/products/aosp_in_lineage_tree.mk)
#   $(call inherit-product, <the device's device.mk>)
#
# PRODUCT_IS_AUTOMOTIVE has to be set by the product file itself. The device makefiles
# (device/virt/virt-common, device/mainline/common) test it to leave out the PC and tablet
# settings, and a product file is read before everything it inherits, while the inherited
# files are read in alphabetical order of their paths: device/... comes before
# packages/services/Car/..., where AOSP sets the variable.
#

# Neither the VM nor the notebook has a mobile modem, and the PC products have no telephony
# either (they use full_base.mk, not full_base_telephony.mk). Set before the car makefiles
# are inherited, which test it. It is also what makes the build work here: with telephony,
# car_product.mk copies AOSP's sample APN list to product/etc/apns-conf.xml whenever
# LINEAGE_BUILD is empty, and that collides with the install rule of LineageOS's own
# apns-conf.xml module ("overriding commands for target .../product/etc/apns-conf.xml").
TARGET_NO_TELEPHONY := true

# AOSP's car product in its four parts (system, system_ext, product, vendor), the same
# split that Cuttlefish's auto product and the Pixel car products use. It brings CarService,
# the android.car library, the car system UI, launcher, settings and apps.
$(call inherit-product, packages/services/Car/car_product/build/car_generic_system.mk)
$(call inherit-product, packages/services/Car/car_product/build/car_system_ext.mk)
$(call inherit-product, packages/services/Car/car_product/build/car_product.mk)
$(call inherit-product, packages/services/Car/car_product/build/car_vendor.mk)

# LineageOS's settings for a car build on generic hardware: the device counts as set up
# at first boot (there is no setup wizard), and no "user notice" screen.
$(call inherit-product, device/lineage/car/lineage_car.mk)

# Vehicle HAL and audio control HAL, with their SELinux rules. Both are AOSP's reference
# implementations: the vehicle is simulated (fixed speed, gear, fuel level and so on),
# there is no connection to a real car.
$(call inherit-product, device/lineage/car/lineage_car_vendor.mk)

# CarService settings of this project (device/local/products/rro): no demo "user notice".
# lineage_car.mk above adds LineageOS's CarServiceOverlay for the same purpose, but that
# overlay is never applied (it does not name CarService's "CarServiceCustomization").
PRODUCT_PACKAGES += \
    CarServiceOverlayLocal

# Broadcast radio HAL, AOSP's reference implementation (made-up stations). Without a radio
# HAL the Radio app, which the car product always includes, crashes when it starts.
PRODUCT_PACKAGES += \
    android.hardware.broadcastradio-service.default
PRODUCT_COPY_FILES += \
    frameworks/native/data/etc/android.hardware.broadcastradio.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.hardware.broadcastradio.xml

# The screen is a landscape one and cannot rotate
PRODUCT_COPY_FILES += \
    frameworks/native/data/etc/android.hardware.screen.landscape.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.hardware.screen.landscape.xml
