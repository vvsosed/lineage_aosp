#
# AOSP product for the QEMU virtual machine: LineageOS's aosp_virtio_x86_64, unchanged,
# plus the settings an AOSP product needs in the LineageOS tree. Upstream's product does
# not build in the lineage-24.0 tree as synced on 2026-11-14 (duplicate module definitions).
#

$(call inherit-product, device/shared/products/aosp_in_lineage_tree.mk)
$(call inherit-product, device/virt/virtio_x86_64/aosp_virtio_x86_64.mk)

PRODUCT_NAME := aosp_vm_x86_64
