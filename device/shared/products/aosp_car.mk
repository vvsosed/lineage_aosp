#
# What makes one of this project's AOSP products an Android Automotive product.
# A car product inherits this file where the other products inherit full_base.mk:
#
#   PRODUCT_IS_AUTOMOTIVE := true                       (first line of the product file)
#   $(call inherit-product, $(SRC_TARGET_DIR)/product/core_64_bit_only.mk)
#   $(call inherit-product, device/shared/products/aosp_car.mk)
#   $(call inherit-product, device/shared/products/aosp_in_lineage_tree.mk)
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

# CarService settings of this project (device/shared/products/rro): no demo "user notice".
# lineage_car.mk above adds LineageOS's CarServiceOverlay for the same purpose, but that
# overlay is never applied (it does not name CarService's "CarServiceCustomization").
PRODUCT_PACKAGES += \
    CarServiceOverlayLocal

# Launcher setting that names Organic Maps for the map card of the home screen
# (device/shared/products/rro). It is in the image but switched off, and has no effect while
# AOSP's maps placeholder is enabled: AOSP has no maps app, so the app is installed
# afterwards, by scripts/car-map.sh, which then switches this on and the placeholder off.
PRODUCT_PACKAGES += \
    CarLauncherMapOverlayLocal

# Google Maps, with microG in place of Google Play services, as preinstalled apps: only when
# their modules are in the source tree, which they are when the build found the three APK
# files under ~/aosp/apps (install_project_apps in scripts/env.sh; the modules and what they
# install are in device/shared/apps/google/Android.bp). Google Maps then is the app in the
# map card from the first start, and AOSP's placeholder is not in the image. Without the
# files nothing changes: placeholder in the image, Organic Maps through scripts/car-map.sh.
ifneq ($(wildcard device/shared/apps/google/Android.bp),)
PRODUCT_PACKAGES += \
    MicrogServicesPrebuilt \
    MicrogCompanionPrebuilt \
    GoogleMapsPrebuilt

# microG's native libraries, unpacked from its APK by install_project_apps: Android does not
# unpack them for an app that is part of the image and looks for them next to the APK
# (Android.bp there has the details). The build accepts native binaries in this list only
# because the car boards set BUILD_BROKEN_ELF_PREBUILT_PRODUCT_COPY_FILES
# (BoardConfigLocalApps.mk in this directory).
PRODUCT_COPY_FILES += \
    $(foreach f,$(wildcard device/shared/apps/google/microg-lib/x86_64/*.so),\
        $(f):$(TARGET_COPY_OUT_PRODUCT)/app/MicrogServicesPrebuilt/lib/x86_64/$(notdir $(f)))

# The mouse wheel zooms the map. Google Maps has no use for a wheel, so for the apps named
# here the framework turns the wheel's steps into a pinch at the pointer
# (patches/frameworks/base/0004). More apps: package names with commas between them, 91
# characters at most. debug.wheel_zoom.step is the zoom of one notch in hundredths of a zoom
# level (50 without it). On a running system both can be changed with "setprop" (as root,
# until the next restart); an empty list switches the zoom off.
PRODUCT_PRODUCT_PROPERTIES += \
    debug.wheel_zoom.packages=com.google.android.apps.maps
endif

# Google's text-to-speech engine, when the build found its files under ~/aosp/apps
# (install_project_speech in scripts/env.sh; device/shared/apps/googletts/Android.bp). Without
# an engine an app that speaks (a voice assistant, a navigation app) gets an error from Android.
ifneq ($(wildcard device/shared/apps/googletts/Android.bp),)
PRODUCT_PACKAGES += \
    GoogleTtsPrebuilt
endif

# Broadcast radio HAL, AOSP's reference implementation (made-up stations). Without a radio
# HAL the Radio app, which the car product always includes, crashes when it starts.
PRODUCT_PACKAGES += \
    android.hardware.broadcastradio-service.default
PRODUCT_COPY_FILES += \
    frameworks/native/data/etc/android.hardware.broadcastradio.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.hardware.broadcastradio.xml

# The screen is a landscape one and cannot rotate
PRODUCT_COPY_FILES += \
    frameworks/native/data/etc/android.hardware.screen.landscape.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.hardware.screen.landscape.xml

# Needed for the map card of the home screen, which shows the maps app in a window embedded
# in the launcher. Android switches multi-window off at boot unless the device declares
# split-screen, free-form windows, picture-in-picture or this feature
# (ActivityTaskManagerService.retrieveSettings). Without any of them the maps app starts
# full-screen, is pushed behind the launcher, and the card stays blank. The PC products get
# free-form windows from device/virt/virt-common, which leaves them out of a car product;
# AOSP's car emulator declares this feature for the same purpose
# (device/generic/car/emulator/car_emulator_vendor.mk).
PRODUCT_COPY_FILES += \
    frameworks/native/data/etc/android.software.activities_on_secondary_displays.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.software.activities_on_secondary_displays.xml
