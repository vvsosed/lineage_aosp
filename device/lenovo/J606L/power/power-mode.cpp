/*
 * SPDX-FileCopyrightText: The LineageOS Project
 * SPDX-License-Identifier: Apache-2.0
 *
 * Double tap to wake (DOUBLE_TAP_TO_WAKE) on the Lenovo Tab P11.
 * Based on device/samsung/gta4l-common/power. Lenovo's Himax HX83102P driver
 * (drivers/lenovo/input/touchscreen/himax83102p) takes "1"/"0" in
 * /proc/android_touch/gesture_control (HIMAX_PROC_SMWP_FILE).
 */

#include <android-base/file.h>
#include <unistd.h>

#include <aidl/android/hardware/power/Mode.h>

using ::aidl::android::hardware::power::Mode;

// libperfmgr's namespace (hardware/lineage/interfaces/power-libperfmgr)
namespace aidl {
namespace google {
namespace hardware {
namespace power {
namespace impl {
namespace pixel {

// Known nodes; the variant with the Novatek NT36523W panel is still to be confirmed.
static constexpr const char* kTapToWakeNodes[] = {
        "/proc/android_touch/gesture_control",
};

static const char* findTapToWakeNode() {
    for (const char* node : kTapToWakeNodes) {
        if (access(node, W_OK) == 0) return node;
    }
    return nullptr;
}

bool isDeviceSpecificModeSupported(Mode type, bool* _aidl_return) {
    switch (type) {
        case Mode::DOUBLE_TAP_TO_WAKE:
            *_aidl_return = findTapToWakeNode() != nullptr;
            return true;
        default:
            return false;
    }
}

bool setDeviceSpecificMode(Mode type, bool enabled) {
    switch (type) {
        case Mode::DOUBLE_TAP_TO_WAKE: {
            const char* node = findTapToWakeNode();
            if (node != nullptr) {
                ::android::base::WriteStringToFile(enabled ? "1" : "0", node);
            }
            return true;
        }
        default:
            return false;
    }
}

}  // namespace pixel
}  // namespace impl
}  // namespace power
}  // namespace hardware
}  // namespace google
}  // namespace aidl
