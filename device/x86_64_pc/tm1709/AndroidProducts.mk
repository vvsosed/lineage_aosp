#
# Xiaomi Mi Laptop 15.6 (TIMI TM1709)
#

PRODUCT_MAKEFILES := \
    $(LOCAL_DIR)/aosp_tm1709.mk \
    $(LOCAL_DIR)/lineage_tm1709.mk

$(foreach build_type, user userdebug eng, \
    $(eval COMMON_LUNCH_CHOICES += aosp_tm1709-$(build_type)) \
    $(eval COMMON_LUNCH_CHOICES += lineage_tm1709-$(build_type)))
