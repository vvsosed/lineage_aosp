#
# Android Automotive for the Xiaomi Mi Laptop 15.6 (TIMI TM1709)
#

PRODUCT_MAKEFILES := \
    $(LOCAL_DIR)/aosp_tm1709_car.mk

$(foreach build_type, user userdebug eng, \
    $(eval COMMON_LUNCH_CHOICES += aosp_tm1709_car-$(build_type)))
