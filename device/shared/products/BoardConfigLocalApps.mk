#
# Board setting that the preinstalled apps of device/shared/apps/google need. Included by the
# BoardConfig.mk of this project's Android Automotive devices and of the tablet (J606L, whose
# own product has microG too: device/arm64_tablet/J606L/microg.mk).
#
# microG's native libraries are copied into the image with PRODUCT_COPY_FILES (aosp_car.mk
# says why), and the build stops at a native binary in that list ("Prebuilt ELF binary in
# PRODUCT_COPY_FILES") unless the board allows it. Allowed only while those apps are in the
# source tree, so that a build without them keeps the check.
#
ifneq ($(wildcard device/shared/apps/google/Android.bp),)
BUILD_BROKEN_ELF_PREBUILT_PRODUCT_COPY_FILES := true
endif
