#
# Android Automotive for the Lenovo Tab P11 LTE: the J606L board, unchanged. The kernel is
# built from the same source and configuration (into this device's own output directory).
#

include device/arm64_tablet/J606L/BoardConfig.mk

# The flashable zip checks the device it is installed on; the car product reports the
# tablet's device name (DeviceName=J606L in lineage_J606L_car.mk).
TARGET_OTA_ASSERT_DEVICE := J606L

# The tablet's property files and board requirements. The build reads vendor.prop, odm.prop,
# product.prop, system_ext.prop and board-info.txt from the folder of the board configuration
# (TARGET_DEVICE_DIR: build/make/core/config.mk, sysprop.mk, soong_config.mk), which is this
# folder, and quietly does without when there is none: the first car build had none of the
# tablet's 180 vendor properties (audio, radio, Bluetooth, the Adreno driver names, ...).
TARGET_VENDOR_PROP := device/arm64_tablet/J606L/vendor.prop
TARGET_ODM_PROP := device/arm64_tablet/J606L/odm.prop
TARGET_PRODUCT_PROP := device/arm64_tablet/J606L/product.prop
TARGET_SYSTEM_EXT_PROP := device/arm64_tablet/J606L/system_ext.prop
TARGET_BOARD_INFO_FILE := device/arm64_tablet/J606L/board-info.txt
