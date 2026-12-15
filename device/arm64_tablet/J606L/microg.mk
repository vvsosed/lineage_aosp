# microG (Services and Companion) as system apps, for Google Maps and YouTube, which
# scripts/tab-apps.sh installs as ordinary apps. A system app because the default permissions and
# the power exemption of device/shared/apps/google apply only to one (LineageOS would take an
# ordinary microG as location provider too: CurrentUserServiceSupplier), and a factory reset
# keeps it. install_project_apps (scripts/env.sh) puts the modules into the tree only when all
# three APK files are in ~/aosp/apps (microG's two and Google Maps', which the notebook's car
# image builds in). Without them the build stops here: an image without microG, once written,
# would leave the installed Maps and YouTube without Google's services (final review,
# 2026-11-30). Android does not unpack a system app's compressed libraries: they go beside the APK.
# Google's signature is granted on userdebug builds (ANDROID_DEBUGGABLE is compiled in although
# LineageOS makes ro.debuggable 0). Google Maps itself stays out of this image.
ifneq ($(wildcard device/shared/apps/google/Android.bp),)
PRODUCT_PACKAGES += \
    MicrogServicesPrebuilt \
    MicrogCompanionPrebuilt
PRODUCT_COPY_FILES += \
    $(foreach f,$(wildcard device/shared/apps/google/microg-lib/arm64/*.so),\
        $(f):$(TARGET_COPY_OUT_PRODUCT)/app/MicrogServicesPrebuilt/lib/arm64/$(notdir $(f)))
else
$(error J606L: microG is not in the tree. Put microg/com.google.android.gms-*.apk, microg/com.android.vending-*.apk and googlemaps/com.google.android.apps.maps_*.apk into ~/aosp/apps (install_project_apps, scripts/env.sh))
endif
