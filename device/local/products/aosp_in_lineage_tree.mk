#
# Settings that an AOSP (non-LineageOS) product needs in order to build in the LineageOS
# source tree. LineageOS products get them from vendor/lineage/config/common.mk, which
# AOSP products do not inherit.
#

# Directories that Soong must not scan. hardware/lineage/compat defines the same modules
# as prebuilts/misc/protobuf_vendorcompat ("module ... already defined" otherwise).
PRODUCT_SOURCE_ROOT_DIRS += -kernel/platform
PRODUCT_SOURCE_ROOT_DIRS += -prebuilts/misc/protobuf_vendorcompat

# vendor/lineage/build/soong defines generator modules (kernel headers) whose commands
# contain $(KERNEL_...) variables. LineageOS builds export those variables to Soong in
# vendor/lineage/config/BoardConfigSoong.mk, which build/make includes only when
# LINEAGE_BUILD is set. Without them Soong stops with "unknown variable
# '$(KERNEL_BUILD_OUT_PREFIX)'" while it analyses the modules, even though an AOSP
# product never builds them. Define the variables (empty) so that the analysis passes.
$(foreach v, \
    KERNEL_ARCH \
    KERNEL_BUILD_OUT_PREFIX \
    KERNEL_CROSS_COMPILE \
    KERNEL_MAKE_CMD \
    KERNEL_MAKE_FLAGS \
    KERNEL_PATH \
    PATH_OVERRIDE_SOONG \
    TARGET_KERNEL_CONFIG \
    TARGET_KERNEL_SOURCE \
    TARGET_KERNEL_PLATFORM_TARGET \
    TARGET_MAX_PAGE_SIZE_SUPPORTED \
    TARGET_PREBUILT_KERNEL_HEADERS, \
    $(call soong_config_set,lineageVarsPlugin,$(v),))

# vendor/lineage/build/tasks/kernel.mk is read for every product, and it sets up an inline
# kernel build whenever the directory kernel/virt/virtio exists. The directory does exist
# (only its Makefile is hidden, see scripts/env.sh), and the rules then collide with the
# prebuilt kernel that the device copies ("overriding commands for target .../kernel").
# Switch that makefile off, as LineageOS's own GSI and Cuttlefish products do.
TARGET_NO_KERNEL_OVERRIDE := true

# The framework in this tree is LineageOS's fork, and it cannot run without the Lineage
# platform library: build/make/target/product/media_system.mk lists org.lineageos.platform
# as a system server jar for every product ("Missing compilation artifacts ...
# org.lineageos.platform.odex" otherwise), SystemServer loads its resources, and framework
# code reads LineageSettings. LineageOS products get these packages from
# vendor/lineage/config/common.mk and lineage_sdk_common.mk.
#
# Deliberately not taken from there: the org.lineageos.* feature declarations. They make
# the system server start LineageOS's own services, whose SELinux rules
# (device/lineage/sepolicy) build/make includes only when LINEAGE_BUILD is set. LineageOS's
# apps, branding, overlays and updater are not added either.
PRODUCT_PACKAGES += \
    org.lineageos.platform-res \
    org.lineageos.platform \
    LineageSettingsProvider

# The library has to live in /system (see lineage_sdk_common.mk)
PRODUCT_ARTIFACT_PATH_REQUIREMENT_ALLOWED_LIST += \
    system/framework/org.lineageos.platform-res.apk \
    system/framework/org.lineageos.platform.jar \
    system/framework/oat/%/org.lineageos.platform.odex \
    system/framework/oat/%/org.lineageos.platform.vdex
