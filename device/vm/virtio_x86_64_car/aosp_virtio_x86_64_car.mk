#
# Android Automotive (AOSP) for the QEMU virtual machine.
#
# The same virtual hardware as aosp_vm_x86_64 (LineageOS's virtio_x86_64 device), with
# AOSP's car product in place of the PC/tablet one. It is a device of its own
# (virtio_x86_64_car) only so that its build output gets its own directory,
# out/target/product/virtio_x86_64_car, next to the PC build. LineageOS does the same for
# its "go" variant (device/virt/virtio_x86_64/virtio_x86_64_go).
#

# Has to be the first line; device/shared/products/aosp_car.mk explains why.
PRODUCT_IS_AUTOMOTIVE := true

$(call inherit-product, $(SRC_TARGET_DIR)/product/core_64_bit_only.mk)

# Android Automotive, in place of full_base.mk
$(call inherit-product, device/shared/products/aosp_car.mk)

# Settings an AOSP product needs in the LineageOS tree
$(call inherit-product, device/shared/products/aosp_in_lineage_tree.mk)

# Inherit from device
$(call inherit-product, device/virt/virtio_x86_64/device.mk)

PRODUCT_NAME := aosp_virtio_x86_64_car
PRODUCT_DEVICE := virtio_x86_64_car
PRODUCT_BRAND := VirtIO
PRODUCT_MANUFACTURER := VirtIO
PRODUCT_MODEL := VirtIO x86_64 Car

PRODUCT_VENDOR_PROPERTIES += \
    ro.soc.manufacturer=$(PRODUCT_MANUFACTURER) \
    ro.soc.model=$(PRODUCT_DEVICE)
