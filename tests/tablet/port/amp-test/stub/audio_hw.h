/* Stand-in for the qcom-caf audio HAL's audio_hw.h and what it pulls in (cutils list, tinyalsa,
 * str_parms, audio_route), reduced to what the amplifier module uses. SND_CASES (from the test
 * script) is the module's own list of speaker devices, so the enum always has them. */
#pragma once
#include <limits.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <unistd.h>
#include <hardware/hardware.h>
#define __unused __attribute__((unused))
struct listnode { struct listnode *next, *prev; };
static inline void list_init(struct listnode *n) { n->next = n; n->prev = n; }
static inline void list_add_tail(struct listnode *head, struct listnode *item) {
    item->next = head; item->prev = head->prev; head->prev->next = item; head->prev = item;
}
static inline void list_remove(struct listnode *item) {
    item->next->prev = item->prev; item->prev->next = item->next;
}
#define list_for_each(node, list) for ((node) = (list)->next; (node) != (list); (node) = (node)->next)
#define node_to_item(node, container, member) ((container *)(((char *)(node)) - offsetof(container, member)))
typedef enum { SND_DEVICE_NONE = 0, SND_CASES SND_DEVICE_OUT_HEADPHONES, SND_DEVICE_IN_CAPTURE_VI_FEEDBACK, SND_DEVICE_MAX } snd_device_t;
typedef enum { USECASE_AUDIO_PLAYBACK_DEEP_BUFFER = 0, USECASE_VOICE_CALL = 1, USECASE_AUDIO_SPKR_CALIB_TX = 2,
               USECASE_AUDIO_PLAYBACK_LOW_LATENCY = 3, USECASE_AUDIO_PLAYBACK_OFFLOAD = 4 } audio_usecase_t;
typedef enum { PCM_PLAYBACK = 0, PCM_CAPTURE = 1 } usecase_type_t;
struct audio_route;
struct audio_usecase {
    struct listnode list;
    audio_usecase_t id;
    usecase_type_t type;
    struct listnode device_list;
    snd_device_t out_snd_device;
    snd_device_t in_snd_device;
};
struct audio_device { struct listnode usecase_list; int snd_card; struct audio_route *audio_route; };
struct audio_module { struct hw_module_t common; };
/* An output stream as the HAL keeps it: the public stream first, then (among much else) its usecase. */
struct audio_stream_out { int unused; };
struct stream_out { struct audio_stream_out stream; audio_usecase_t usecase; };
int enable_snd_device(struct audio_device *adev, snd_device_t snd_device);
int disable_snd_device(struct audio_device *adev, snd_device_t snd_device);
int enable_audio_route(struct audio_device *adev, struct audio_usecase *usecase);
int disable_audio_route(struct audio_device *adev, struct audio_usecase *usecase);
struct audio_usecase *get_usecase_from_list(const struct audio_device *adev, audio_usecase_t uc_id);
struct pcm;
enum pcm_format { PCM_FORMAT_S16_LE = 0 };
struct pcm_config {
    unsigned int channels, rate, period_size, period_count;
    enum pcm_format format;
    unsigned int start_threshold, stop_threshold, silence_threshold, silence_size;
    int avail_min;
};
#define PCM_IN 0x10000000
struct pcm *pcm_open(unsigned int card, unsigned int device, unsigned int flags, const struct pcm_config *config);
int pcm_is_ready(const struct pcm *pcm);
const char *pcm_get_error(const struct pcm *pcm);
int pcm_start(struct pcm *pcm);
int pcm_close(struct pcm *pcm);
struct str_parms;
int str_parms_get_int(struct str_parms *str_parms, const char *key, int *out_val);
int audio_route_apply_and_update_path(struct audio_route *ar, const char *name);
int audio_route_force_reset_and_update_path(struct audio_route *ar, const char *name);
