#
# Android Automotive for the QEMU virtual machine: the virtio_x86_64 board, unchanged.
# The device makefiles switch to their car settings on PRODUCT_IS_AUTOMOTIVE, which the
# product sets.
#

include device/virt/virtio_x86_64/BoardConfig.mk
include device/shared/products/BoardConfigLocalApps.mk
