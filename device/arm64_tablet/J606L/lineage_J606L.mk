#
# Copyright (C) 2022-2023 The LineageOS Project
#
# SPDX-License-Identifier: Apache-2.0
#

# Inherit from those products. Most specific first.
# LTE tablet: telephony, as LineageOS's tablets with a modem.
$(call inherit-product, $(SRC_TARGET_DIR)/product/core_64_bit.mk)
$(call inherit-product, $(SRC_TARGET_DIR)/product/full_base_telephony.mk)

# Inherit from J606L device
$(call inherit-product, device/arm64_tablet/J606L/device.mk)

# Inherit some common Lineage stuff.
$(call inherit-product, vendor/lineage/config/common_full_tablet.mk)

PRODUCT_NAME := lineage_J606L
PRODUCT_DEVICE := J606L
PRODUCT_MANUFACTURER := LENOVO
PRODUCT_BRAND := Lenovo
PRODUCT_MODEL := Lenovo TB-J606L

PRODUCT_GMS_CLIENTID_BASE := android-lenovo

PRODUCT_BUILD_PROP_OVERRIDES += \
    BuildDesc="LenovoTB-J606L-user 11 RKQ1.210303.002 TB-J606L_USR_S320435_2503031352_Q00070_ROW release-keys" \
    BuildFingerprint=Lenovo/LenovoTB-J606L/J606L:11/RKQ1.210303.002/S320435_250303_ROW:user/release-keys \
    DeviceName=J606L \
    DeviceProduct=LenovoTB-J606L \
    SystemName=LenovoTB-J606L \
    SystemDevice=J606L
