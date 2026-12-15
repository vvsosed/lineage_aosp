#
# Android Automotive (LineageOS) for the Lenovo Tab P11 LTE (TB-J606L).
#
# The tablet's configuration (device/arm64_tablet/J606L: kernel, Lenovo's vendor files, display,
# sound, camera, the LTE modem and its telephony, microG, the FFmpeg codecs) with AOSP's car
# product in place of the tablet one. A device of its own (J606L_car) only so that its build
# goes to out/target/product/J606L_car and the tablet's build output stays; it reports the
# tablet's device name (DeviceName=J606L below), so the tablet's scripts find it.
#
# Built like LineageOS's car product for the Pixel Tablet (device/google_car/tangorpro_car):
# vendor/lineage/config/common_car.mk, AOSP's car product in four parts, a vehicle HAL, and
# the panel turned to landscape.
#

# Has to be the first line: the device makefiles test it (device/arm64_tablet/J606L/device.mk
# leaves the tablet's feature list out), and a product file is read before what it inherits.
PRODUCT_IS_AUTOMOTIVE := true

# Android's camera service for the tablet's two cameras: AOSP's car product switches it off
# and hides the camera apps unless this is set (car_generic_system.mk).
ENABLE_CAMERA_SERVICE := true

# services.jar is not shrunk and optimized by R8, as in Google's car builds
# (device/google_car/common/pre_google_car.mk). The car's jars come after services on the system
# server's classpath, and R8 does not see them: it turned the default method flushLog() of
# LaunchParamsController.LaunchParamsModifier, which the car's CarLaunchParamsModifier inherits,
# into an abstract one, and the system server died at its first activity start
# (AbstractMethodError; the first install of 2026-12-01 restarted for ever, "zycold-fatal").
# AOSP switches the optimization off by itself when jars follow services
# (build/make/core/android_soong_config_vars.mk), but LineageOS's common.mk sets
# "SYSTEM_OPTIMIZE_JAVA ?= true" before that; this file is read before what it inherits.
SYSTEM_OPTIMIZE_JAVA := false

$(call inherit-product, $(SRC_TARGET_DIR)/product/core_64_bit.mk)

# Android Automotive in place of full_base_telephony.mk, with the telephony that the tablet
# has: the car makefiles add telephony's system, system_ext and product parts unless
# TARGET_NO_TELEPHONY is set, and the vendor part is added here, as Google's car builds for
# Pixel phones do (device/google_car/common/pre_google_car.mk).
$(call inherit-product, packages/services/Car/car_product/build/car_generic_system.mk)
$(call inherit-product, packages/services/Car/car_product/build/car_system_ext.mk)
$(call inherit-product, packages/services/Car/car_product/build/car_product.mk)
$(call inherit-product, packages/services/Car/car_product/build/car_vendor.mk)
$(call inherit-product, $(SRC_TARGET_DIR)/product/telephony_vendor.mk)

# The tablet's file for a Lenovo pen (vendor 0xbeef, product 0xdead), turned with the display
# (below). It has to come before the tablet's device.mk, which installs the tablet's file at the
# same path: of two copies to one path the build takes the first.
PRODUCT_COPY_FILES += \
    device/arm64_tablet/J606L_car/configs/idc/Vendor_beef_Product_dead.idc:$(TARGET_COPY_OUT_VENDOR)/usr/idc/Vendor_beef_Product_dead.idc

# The tablet
$(call inherit-product, device/arm64_tablet/J606L/device.mk)

# LineageOS for a car (vendor/lineage/config/common.mk and device/lineage/car/lineage_car.mk:
# set up at first boot, no setup wizard) and LineageOS's telephony settings as the tablet has
# them (APN list, SIM toolkit, messaging, mobile data off until switched on).
$(call inherit-product, vendor/lineage/config/common_car.mk)
$(call inherit-product, vendor/lineage/config/telephony.mk)

# The vehicle: AOSP's reference Vehicle HAL (a simulated car: parked, fixed speed and fuel
# level) and audio control HAL, with their SELinux rules. There is no connection to a real car.
$(call inherit-product, device/lineage/car/lineage_car_vendor.mk)

# CarService settings of this project (device/shared/products/rro): no demo "user notice".
# LineageOS's own CarServiceOverlay is never applied (device/shared/products/aosp_car.mk).
PRODUCT_PACKAGES += \
    CarServiceOverlayLocal

# Google Maps in the map card of the home screen. microG is in the image through the tablet's
# device.mk (device/arm64_tablet/J606L/microg.mk), which also requires the Maps file to be there.
# The module leaves AOSP's maps placeholder out of the image.
PRODUCT_PACKAGES += \
    GoogleMapsPrebuilt

# The tablet's camera, gallery and voice recorder: LineageOS's Aperture, Glimpse ("Gallery")
# and Recorder, which the tablet's product gets from vendor/lineage/config/common_mobile.mk and
# common_mobile_full.mk, and common_car.mk does not inherit. Without them the two cameras have
# no app, and nothing opens a picture or a video (the car product's stand-ins say "no app for
# this"). None of them needs a car-specific service. Each holds the runtime permissions it asks
# for from its first start (configs/default-permissions), as in the notebook's car product.
PRODUCT_PACKAGES += \
    Aperture \
    Glimpse \
    Recorder \
    J606L_car_aperture_default_permissions \
    J606L_car_glimpse_default_permissions \
    J606L_car_recorder_default_permissions

# The picture shown while the tablet charges switched off: LineageOS's charger animation, as on
# the tablet (common_mobile.mk again). AOSP's own charger pictures come with the car product
# (car_system.mk: charger_res_images).
ifneq ($(WITH_LINEAGE_CHARGER),false)
PRODUCT_PACKAGES += \
    lineage_charger_animation \
    lineage_charger_animation_vendor
endif

# The car's list of features (touchscreen, input methods, home screen, telecom, ...), in place of
# the tablet's tablet_core_hardware.xml, which device.mk leaves out of a car product. The
# notebook's car product gets it from device/mainline/common/mainline_common.mk.
PRODUCT_COPY_FILES += \
    frameworks/native/data/etc/car_core_hardware.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/car_core_hardware.xml

# Network location, which the tablet's feature list declares and the car's does not: microG is
# the network location provider here too, and apps that need the feature (Aurora Store hides them
# otherwise) or offer Wi-Fi and cell positioning only with it look for this.
PRODUCT_COPY_FILES += \
    device/arm64_tablet/J606L_car/configs/permissions/android.hardware.location.network.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.hardware.location.network.xml

# Broadcast radio HAL, AOSP's reference implementation (made-up stations): the Radio app,
# which the car product always has, crashes without one.
PRODUCT_PACKAGES += \
    android.hardware.broadcastradio-service.default
PRODUCT_COPY_FILES += \
    frameworks/native/data/etc/android.hardware.broadcastradio.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.hardware.broadcastradio.xml

# The map card shows the maps app in a window embedded in the launcher, which needs
# multi-window; Android switches it off at boot unless a feature like this one is declared
# (device/shared/products/aosp_car.mk has the details).
PRODUCT_COPY_FILES += \
    frameworks/native/data/etc/android.software.activities_on_secondary_displays.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.software.activities_on_secondary_displays.xml

# Landscape. The panel is a portrait one (1200x2000); the car interface is made for landscape,
# so the display is turned a quarter turn for good (2000x1200, the way the tablet is held at
# ROTATION_90 today), and the touchscreen and the pen with it (configs/idc: the same value).
# The Pixel Tablet's car product does the same (device/google_car/tangorpro_car).
PRODUCT_COPY_FILES += \
    frameworks/native/data/etc/android.hardware.screen.landscape.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.hardware.screen.landscape.xml \
    device/arm64_tablet/J606L_car/configs/idc/NVTCapacitiveTouchScreen.idc:$(TARGET_COPY_OUT_VENDOR)/usr/idc/NVTCapacitiveTouchScreen.idc \
    device/arm64_tablet/J606L_car/configs/idc/NVTCapacitivePen.idc:$(TARGET_COPY_OUT_VENDOR)/usr/idc/NVTCapacitivePen.idc
PRODUCT_VENDOR_PROPERTIES += \
    ro.surface_flinger.primary_display_orientation=ORIENTATION_90

# The cameras, the motion sensors and the speakers turned with it: their HALs work in the portrait
# panel's frame, so without this the camera's picture was a quarter turn off, the accelerometer
# read gravity on x with the tablet upright in landscape, and the speaker amplifiers got the
# portrait arrangement (aw882xx_spin_switch spin_0, where the tablet build held the same way has
# spin_270), because the car's display stays at rotation 0 (2026-12-01). The same quarter turn, as
# Android's camera, sensor and audio services apply it (patches/frameworks/av/0001,
# patches/frameworks/native/0001, patches/frameworks/base/0007; debug.* is readable by every
# service). Not turned: events of a sensor direct channel, which go from the HAL to the app.
PRODUCT_PRODUCT_PROPERTIES += \
    debug.audio.rotation_turn=90 \
    debug.camera.orientation_turn=90 \
    debug.sensors.axes_turn=90

# The default notification sound of LineageOS's set, as on the tablet (common_mobile.mk): AOSP's
# car product names Tethys.ogg (car_product.mk), which is not in that set, and the first boot
# left the Driver with no notification sound at all. The alarm (Oxygen) and the ringtone
# (Orion) of the car product are in it.
PRODUCT_PRODUCT_PROPERTIES += \
    ro.config.notification_sound=Argon.ogg

# The tablet's battery level in the car's top bar (patches/packages/apps/Car/SystemUI/0002).
PRODUCT_PRODUCT_PROPERTIES += \
    debug.systembar.battery=1

# The switch to the Driver at boot finished at once when every resumed activity is already idle
# (patches/frameworks/base/0008). Here the system UI answers the switch about 2 s late, the
# Driver's "Android is starting..." screen is resumed and idle before it, and without this the
# Driver started only when something else opened: a tap, the USB debugging dialog (2026-12-02).
PRODUCT_PRODUCT_PROPERTIES += \
    debug.wm.user_switch_idle_now=1

# The car's alert dialog in landscape with its custom panel below the message: AOSP's layout
# drew the two over each other, and the "Always allow from this computer" checkbox of the USB
# debugging dialog lay over the key's fingerprint (2026-12-02; rro_overlays/FrameworksOverlay).
PRODUCT_PACKAGES += \
    J606LCarFrameworksOverlay

PRODUCT_CHARACTERISTICS := automotive

PRODUCT_NAME := lineage_J606L_car
PRODUCT_DEVICE := J606L_car
PRODUCT_MANUFACTURER := LENOVO
PRODUCT_BRAND := Lenovo
PRODUCT_MODEL := Lenovo TB-J606L

# The system partition names the tablet too, as in the tablet's build (where these default to
# the values above). AOSP's car system (car_generic_system.mk) sets them to Android,
# car_generic and generic; microG's device check, which YouTube needs, passed on the tablet with
# the tablet's values.
PRODUCT_SYSTEM_NAME := lineage_J606L_car
PRODUCT_SYSTEM_BRAND := Lenovo
PRODUCT_SYSTEM_MANUFACTURER := LENOVO
PRODUCT_SYSTEM_MODEL := Lenovo TB-J606L
PRODUCT_SYSTEM_DEVICE := J606L

PRODUCT_GMS_CLIENTID_BASE := android-lenovo

# The same identity as the tablet's product (lineage_J606L.mk): Lenovo's stock fingerprint,
# and the tablet's device name, which the tablet's scripts and the flashable zip look for.
PRODUCT_BUILD_PROP_OVERRIDES += \
    BuildDesc="LenovoTB-J606L-user 11 RKQ1.210303.002 TB-J606L_USR_S320435_2503031352_Q00070_ROW release-keys" \
    BuildFingerprint=Lenovo/LenovoTB-J606L/J606L:11/RKQ1.210303.002/S320435_250303_ROW:user/release-keys \
    DeviceName=J606L \
    DeviceProduct=LenovoTB-J606L \
    SystemName=LenovoTB-J606L \
    SystemDevice=J606L
