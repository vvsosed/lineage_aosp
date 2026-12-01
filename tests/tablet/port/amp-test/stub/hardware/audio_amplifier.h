/* Stand-in for libhardware's audio_amplifier.h: the members this module fills in, and
 * amplifier_device_close as the real header has it (line 162-165). */
#pragma once
#include <stdbool.h>
#include <hardware/hardware.h>
#define AMPLIFIER_HARDWARE_MODULE_ID "audio_amplifier"
#define AMPLIFIER_HARDWARE_INTERFACE "audio_amplifier_hw_if"
#define AMPLIFIER_MODULE_API_VERSION_0_1 HARDWARE_MODULE_API_VERSION(0, 1)
#define AMPLIFIER_DEVICE_API_VERSION_2_1 HARDWARE_DEVICE_API_VERSION(2, 1)
#define AMPLIFIER_DEVICE_API_VERSION_CURRENT AMPLIFIER_DEVICE_API_VERSION_2_1
struct str_parms;
struct audio_stream_out;
typedef struct amplifier_device {
    struct hw_device_t common;
    int (*set_parameters)(struct amplifier_device *device, struct str_parms *parms);
    int (*set_feedback)(struct amplifier_device *device, void *adev, uint32_t devices, bool enable);
    int (*calibrate)(struct amplifier_device *device, void *adev);
    int (*output_stream_start)(struct amplifier_device *device, struct audio_stream_out *stream, bool offload);
} amplifier_device_t;
static inline int amplifier_device_close(struct amplifier_device *device) {
    return device->common.close(&device->common);
}
