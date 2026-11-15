#
# Android Automotive for the QEMU virtual machine (this project's product, not LineageOS's)
#

PRODUCT_MAKEFILES := \
    $(LOCAL_DIR)/aosp_virtio_x86_64_car.mk

$(foreach build_type, user userdebug eng, \
    $(eval COMMON_LUNCH_CHOICES += aosp_virtio_x86_64_car-$(build_type)))
