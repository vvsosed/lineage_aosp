#
# Xiaomi Mi Laptop 15.6 (TIMI TM1709), booted from an SSD in its internal M.2 slot (SATA).
#
# This is LineageOS's virtio_x86_64 device (a generic UEFI PC with Intel graphics
# support) plus what the notebook needs. Product makefiles are read parent first:
# everything set here is visible to the files inherited below, and anything those
# files assign with ":=" cannot be changed from here.
#

# Disk layout: the two-slot (A/B) one, which is the default of the virtio device
# (virt-common.mk has "AB_OTA_UPDATER ?= true"): a 13 GiB image with a 12 GiB "super"
# partition and the boot partitions twice. A new build can then be written into the unused
# slot while Android runs. Until 2026-11-16 this device set "AB_OTA_UPDATER := false" here
# (single slot, 5 GiB image, with a cache and a recovery partition), chosen for a 32 GB
# SD card; the fstab, the SELinux labels and the boot log service of this directory have
# since been changed for two slots and would have to be changed back with it.

# Own prebuilt kernel directory (device/virt/kernel-virtio/6.18-tm1709/...), so the
# notebook kernel does not replace the one built for the virtual machine.
TARGET_PREBUILT_KERNEL_USE := 6.18-tm1709

# The system modules (APEX) stay uncompressed in the system partition; by default 27 of
# them are compressed and unpacked to /data at the first boot of a build. This was set for
# the SD card of the first days (2026-11-15), and it has to stay for another reason:
# Android 17's module service mounts every module before /data once a build without
# compressed modules has completed a boot. It leaves the marker
# /metadata/apex/config/mount_before_data, init then starts with one mount namespace
# (ro.init.mnt_ns.count=1), and nothing ever removes the marker. The notebook's SSD has
# it. A build with compressed modules that is installed over adb on such a disk does not
# start: the compressed modules cannot be unpacked before /data is there, so they are not
# mounted at all, and init restarts the machine at "load-bpf-programs" (restart reason
# "netbpfload-missing": that loader is in the tethering module). Tried in the VM on
# 2026-11-17: three attempts of the new slot, then GRUB returned to the old one.
PRODUCT_COMPRESSED_APEX := false

# Battery: the health service that reads the kernel's power supplies (the battery BAT1 and
# the mains adapter ACAD). The family says "no battery" (TARGET_HAS_BATTERY := false in
# virt-common.mk, which cannot be changed from here) and so takes the stand-in made for
# virtual machines, health-service.cuttlefish: always 85 %, charging. The choice itself is
# made with "?=" (device/mainline/common/optional/options.mk) and is taken here, before
# the inherit line. The service may read only files with the label sysfs_batteryinfo:
# sepolicy/vendor/genfs_contexts gives it to the two devices. In a VM, which has neither,
# this service reports "no battery, level 0", and Android does not shut down for that.
TARGET_HEALTH_HAL := default-aidl

# Camera: the built-in webcam (XiaoMi USB 2.0 Webcam, 05c8:03c9, a USB video class device
# on the internal USB bus; the kernel has it as /dev/video0). The family carries AOSP's
# service for USB cameras as an option (device/mainline/common/optional/
# external-camera-provider-hal_default-aidl, with its SELinux rules and the owner of
# /dev/video*), switched on by this variable, which options.mk reads; no device of the tree
# sets it, so until 2026-11-19 Android had no camera service to ask. The service takes
# Motion-JPEG only, which the webcam has up to 1280x720 at 30 pictures a second, and
# reports every camera as "external" (not front or back). Its settings file is the
# family's example, /vendor/etc/external_camera_config.xml, which
# patches/device/mainline/common/0001 changes to allow 30 pictures a second at 1280x720
# (a file of this device at that path stops the build; the patch says why).
# A car product also needs ENABLE_CAMERA_SERVICE (device/x86_64_pc/tm1709_car).
TARGET_SUPPORTS_EXTERNAL_CAMERAS := true

# Video decoding on the Intel GPU (UHD 620): LineageOS's Codec2 service on FFmpeg
# (external/ffmpeg_codec2, APEX com.android.hardware.media.c2.ffmpeg), which the family has
# as an option (device/mainline/common/optional/media-c2-hal_ffmpeg, read through this
# variable), with FFmpeg built for x86_64 with VA-API and Intel's VA-API driver for this
# GPU, i965 (external/intel-vaapi-driver, inside the APEX). The three projects come from
# manifests/lineage_aosp.xml; the patches in patches/external/ say what each change does.
# The service lists a video codec only when the GPU decodes it (H.264, HEVC 8 and 10 bit,
# VP8, VP9 profiles 0 and 2, MPEG-2 here; not AV1), so a VM, which has no such GPU, keeps
# Android's own decoders. Frames are copied out of the GPU, converted to 8-bit YV12 there.
# The driver needs one SELinux rule more than the family gives the codec domain
# (sepolicy/vendor/mediacodec.te); without it the first build of 2026-11-20 crashed the
# service and left Android with no codecs at all.
TARGET_MEDIA_C2_HAL := ffmpeg

# Resource values of this device (overlay/): the screen timeout of a new data partition
# and the lowest position of the brightness slider. Listed before the family's own
# directories, which the inherited files add below: the first directory with a value wins.
DEVICE_PACKAGE_OVERLAYS += \
    device/x86_64_pc/tm1709/overlay

$(call inherit-product, device/virt/virtio_x86_64/device.mk)

TM1709_PATH := device/x86_64_pc/tm1709

PRODUCT_SOONG_NAMESPACES += \
    $(TM1709_PATH)

# Storage: fstab with /data on the "userdata" partition of the system disk
# (selected with androidboot.fstab_suffix, see BoardConfig.mk)
PRODUCT_PACKAGES += \
    fstab.tm1709 \
    fstab.tm1709.vendor_ramdisk

# Kernel log and logcat of the last three boots, kept on the unencrypted "bootlog"
# partition so that a boot that fails can be examined on another machine
# (configs/bootlog/bootlog.sh; read with scripts/card-check.py)
PRODUCT_PACKAGES += \
    tm1709_bootlog

# The notebook's 2.5" hard disk (one NTFS partition with the owner's data) is mounted by
# vold like a USB stick and shows in the Files app, to read and to write: the fstab's line
# for SATA disks. Until 2026-11-19 a boot-time guard (configs/diskguard, removed) detached
# that disk instead, and nothing could reach it.
# This kernel has no NTFS driver. The driver is ntfs-3g, a program (mount.ntfs, with a
# FUSE mount), as in LineageOS's own products, where vendor/lineage/config/common.mk adds
# these three; vold calls NTFS supported only when all three are there
# (system/vold/fs/Ntfs.cpp). A USB stick with NTFS is mounted by the same means.
PRODUCT_PACKAGES += \
    fsck.ntfs \
    mkfs.ntfs \
    mount.ntfs

# Android's own directories in the Files app, as the storage "Android system": a root
# service shows "/" once more as a FUSE mount that the Files app's storage provider can
# read and write (rootfiles/rootfiles.cpp says what is shown and what is left out), and
# patches/frameworks/base/0006 makes the provider list the path this property names.
# The service runs in the su domain: userdebug and eng builds only.
PRODUCT_PACKAGES += \
    tm1709-rootfiles
PRODUCT_PRODUCT_PROPERTIES += \
    debug.externalstorage.system_view=/mnt/media_rw/android

# Screen brightness: the owner of the backlight device's files, so that the composer can
# write them (configs/ueventd/ueventd.tm1709.rc, installed as ueventd.virtio.rc; the
# SELinux rules are in sepolicy/vendor/hal_graphics_composer_default.te)
PRODUCT_PACKAGES += \
    tm1709_ueventd

# Screen brightness: the lowest level the composer passes on to the panel. It turns
# Android's level (0 to 1) into the backlight value 1 + 7499 x HLG(level), so level 0 is
# value 1 of 7500, an unlit panel, and Android does send 0: for the dimmed state of a low
# setting, and for the slider's lowest position (overlay/: setting 1). With this floor
# level 0 is 504 of 7500. Read at every change: "su 0 setprop" tries another value.
PRODUCT_VENDOR_PROPERTIES += \
    vendor.hwc.drm.min_display_brightness=0.0015

# FFmpeg's Codec2 service (TARGET_MEDIA_C2_HAL above): which of its decoders Android uses
# is decided by its codec list, media_codecs_ffmpeg_c2.xml (a component is listed only when
# that file names it). patches/device/mainline/common/0003 leaves only the sound formats
# that Android has no decoder of its own for (AC-3, ALAC, MPEG audio layer II) and MPEG-4
# Part 2 in software; AAC, MP3, FLAC and Vorbis stay with Android's decoders. Until
# 2026-11-20 the property persist.vendor.ffmpeg_codec2.rank.audio=0xFFFFFFFF ("not listed")
# kept every FFmpeg sound decoder out, and films with AC-3 sound played silent.
# To give video back to Android's software decoders: "su 0 setprop
# persist.vendor.ffmpeg_codec2.rank.video 0xFFFFFFFF" and a restart (the codec list is made
# at boot); the same with ...rank.audio for the three sound decoders.

# Battery level in the top bar of the car interface, which shows none of its own
# (patches/packages/apps/Car/SystemUI/0002). Set here and not for every car product: the VM
# products run the stand-in battery service, and its made-up 85 % does not belong in a bar.
# And a system monitor left of it (patches/packages/apps/Car/SystemUI/0003): processor load
# and temperature and memory in use, every 2 s while the screen is on. It needs the rules of
# sepolicy/system_ext/private/systembar_monitor.te and the thermal labels of
# sepolicy/vendor/genfs_contexts.
PRODUCT_PRODUCT_PROPERTIES += \
    debug.systembar.battery=1 \
    debug.systembar.monitor=1

# Voice notes: LineageOS's Recorder (packages/apps/Recorder, org.lineageos.recorder), which
# the AOSP products leave out; it needs none of LineageOS's services. It records from the
# built-in microphone into Recordings/Sound records on shared storage. It records only with
# the microphone, notification and phone state permissions, which it holds from its first
# start (configs/recorder/default-permissions.xml). A phone-style app: the car interface
# allows such apps while the car is parked, which this machine always is.
PRODUCT_PACKAGES += \
    Recorder \
    tm1709_recorder_default_permissions

# Camera app: LineageOS's Aperture (packages/apps/Aperture, org.lineageos.aperture), which
# shows external cameras and needs none of LineageOS's services. It holds the camera and
# microphone permissions from its first start (configs/camera/default-permissions.xml);
# it asks for the location itself, for tagging pictures with a place.
PRODUCT_PACKAGES += \
    Aperture \
    tm1709_aperture_default_permissions

# Pictures and videos: LineageOS's gallery Glimpse (packages/apps/Glimpse,
# org.lineageos.glimpse, "Gallery" in the list of apps), which needs none of LineageOS's
# services. Without it nothing in the image opens a picture or a video: the Gallery2 of
# this tree is only a picture editor (its viewer activities are switched off), and a car
# product has stand-ins that say "no app for this". It is what the camera app's button for
# the last picture opens, and what the Files app opens pictures and videos with (the Files
# app is in every car image, CarDocumentsUI; patches/packages/services/Car/0003 gives it
# its place in the list of apps). It holds its three permissions from its first start
# (configs/gallery/default-permissions.xml).
PRODUCT_PACKAGES += \
    Glimpse \
    tm1709_glimpse_default_permissions

# Microphone gain (the Recorder's settings: built-in microphone boost and recording level).
# An app sends AudioManager.setParameters("mainline_mic_level=24.75"); audioserver hands keys
# it does not know to the service android.media.audio.IHalAdapterVendorExtension/default, here
# audio/parameter_parser, which turns them into vendor parameters of the audio service; the
# audio service (patches/hardware/mainline/common) writes the mixer and keeps the values in
# persist.vendor.audio.mainline.mic_*_db. The property and the service go together: with the
# property set, audioserver asks the service at every start and gives up after a few seconds
# (it aborts and starts again), so without the service there would be no sound.
PRODUCT_PACKAGES += \
    tm1709_audio_parameters
PRODUCT_SYSTEM_EXT_PROPERTIES += \
    ro.audio.ihaladaptervendorextension_enabled=true

# Firmware, installed to /vendor/firmware. The kernel asks ueventd for firmware
# (dlkm_loader_mainline.rc sets force_sysfs_fallback), and ueventd looks there.
#   Wi-Fi     rtw88/rtw8821c_fw.bin              (external/linux-firmware-mainline)
#   Ethernet  rtl_nic/rtl8168*.fw                (external/linux-firmware-mainline)
#   Bluetooth rtl_bt/rtl8821c_{fw,config}.bin    (this directory, see firmware/README.md)
#   Graphics  i915/kbl_dmc_ver1_04.bin           (this directory, see firmware/README.md)
PRODUCT_PACKAGES += \
    linux_firmware_rtw88-rtw8821c \
    linux_firmware_r8168 \
    tm1709_firmware_bluetooth \
    tm1709_firmware_i915

# Firmware for other Intel PCs, the Intel NUCs: this image is theirs too
$(call inherit-product, device/x86_64_pc/intel_pc/intel_pc.mk)
