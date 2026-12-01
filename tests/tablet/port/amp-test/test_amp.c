/* Drives audio_amplifier.c (included, so its static functions are reachable) the way the
 * audio HAL does: open through HAL_MODULE_INFO_SYM, set_feedback on and off, close. */
#include "audio_amplifier.c"

const char *test_prop_feedback = NULL;

static int snd_on[SND_DEVICE_MAX], route_on, pcm_open_n, pcm_close_n, pcm_start_ret, pcm_id_ret = 7;
static int pcm_id_usecase = -1, pcm_id_type = -1, route_usecase = -1, route_type = -1, opened_device = -1;
static struct pcm { int unused; } the_pcm;
int enable_snd_device(struct audio_device *a, snd_device_t d) { (void)a; snd_on[d]++; return 0; }
int disable_snd_device(struct audio_device *a, snd_device_t d) { (void)a; snd_on[d]--; return 0; }
int enable_audio_route(struct audio_device *a, struct audio_usecase *u) { (void)a; route_usecase = u->id; route_type = u->type; route_on++; return 0; }
int disable_audio_route(struct audio_device *a, struct audio_usecase *u) { (void)a; (void)u; route_on--; return 0; }
struct audio_usecase *get_usecase_from_list(const struct audio_device *adev, audio_usecase_t id) {
    for (struct listnode *n = adev->usecase_list.next; n != &adev->usecase_list; n = n->next) {
        struct audio_usecase *u = node_to_item(n, struct audio_usecase, list);
        if (u->id == id) return u;
    }
    return NULL;
}
struct pcm *pcm_open(unsigned int c, unsigned int d, unsigned int f, const struct pcm_config *cf) {
    (void)c; (void)f; (void)cf; opened_device = d; pcm_open_n++; return &the_pcm;
}
int pcm_is_ready(const struct pcm *p) { (void)p; return 1; }
const char *pcm_get_error(const struct pcm *p) { (void)p; return "stand-in"; }
int pcm_start(struct pcm *p) { (void)p; return pcm_start_ret; }
int pcm_close(struct pcm *p) { (void)p; pcm_close_n++; return 0; }
int platform_get_pcm_device_id(audio_usecase_t u, int t) { pcm_id_usecase = u; pcm_id_type = t; return pcm_id_ret; }
/* The HAL's parameters: no "rotation" among them unless a test sets one. */
static int parm_rotation = -1;
int str_parms_get_int(struct str_parms *p, const char *k, int *v) {
    (void)p;
    if (parm_rotation < 0 || strcmp(k, "rotation")) return -1;
    *v = parm_rotation; return 0;
}
/* What reaches the mixer paths, in order: "apply NAME;" and "reset NAME;". */
static char route_log[256];
static void route_note(const char *what, const char *n) {
    snprintf(route_log + strlen(route_log), sizeof(route_log) - strlen(route_log), "%s %s;", what, n);
}
int audio_route_apply_and_update_path(struct audio_route *ar, const char *n) { (void)ar; route_note("apply", n); return 0; }
int audio_route_force_reset_and_update_path(struct audio_route *ar, const char *n) { (void)ar; route_note("reset", n); return 0; }

static int listed(struct audio_device *adev) {
    int n = 0;
    for (struct listnode *l = adev->usecase_list.next; l != &adev->usecase_list; l = l->next) n++;
    return n;
}
static int fails;
#define CHECK(c, ...) do { if (!(c)) { printf("FAIL " __VA_ARGS__); printf("\n"); fails++; } } while (0)

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);   /* a crash must not swallow the FAIL lines before it */
    struct hw_device_t *dev = NULL;
    int r = HAL_MODULE_INFO_SYM.common.methods->open(&HAL_MODULE_INFO_SYM.common,
                                                    AMPLIFIER_HARDWARE_INTERFACE, &dev);
    CHECK(r == 0 && dev, "open: %d", r);
    if (!dev) return 1;
    amplifier_device_t *amp = (amplifier_device_t *)dev;
    CHECK(dev->tag == HARDWARE_DEVICE_TAG, "open: device tag is %#x", dev->tag);
    CHECK(dev->module == &HAL_MODULE_INFO_SYM.common, "open: device names no module");
    CHECK(dev->close != NULL, "open: no close function (adev_close -> amplifier_close calls it)");

    struct audio_device adev = {0};
    list_init(&adev.usecase_list);
    const int VI = SND_DEVICE_IN_CAPTURE_VI_FEEDBACK;

    /* 0. The switch debug.j606l.aw_feedback is unset (every boot): the speakers get no feedback,
     *    and a stop with nothing started touches nothing. With the feedback running the tablet's
     *    speakers were silent (2026-11-30, boot 11), so it stays off until that is understood. */
    r = amp->set_feedback(amp, &adev, SND_DEVICE_OUT_SPEAKER, true);
    CHECK(r == 0 && pcm_open_n == 0 && listed(&adev) == 0 && snd_on[VI] == 0 && route_on == 0,
          "switch unset: start returned %d, %d open(s), %d usecase(s), VI device %d, route %d, want 0 0 0 0 0",
          r, pcm_open_n, listed(&adev), snd_on[VI], route_on);
    r = amp->set_feedback(amp, &adev, SND_DEVICE_OUT_SPEAKER, false);
    CHECK(r == 0 && pcm_close_n == 0 && snd_on[VI] == 0 && route_on == 0,
          "switch unset: stop returned %d, %d close(s), VI device %d, route %d, want 0 0 0 0", r, pcm_close_n, snd_on[VI], route_on);
    test_prop_feedback = "0";
    r = amp->set_feedback(amp, &adev, SND_DEVICE_OUT_SPEAKER, true);
    CHECK(pcm_open_n == 0 && listed(&adev) == 0, "switch 0: %d open(s), %d usecase(s), want none", pcm_open_n, listed(&adev));
    amp->set_feedback(amp, &adev, SND_DEVICE_OUT_SPEAKER, false);
    test_prop_feedback = "1";

    /* 1. A start that succeeds keeps the feedback running until it is stopped. */
    r = amp->set_feedback(amp, &adev, SND_DEVICE_OUT_SPEAKER, true);
    CHECK(r == 0, "start: returned %d", r);
    CHECK(pcm_close_n == 0, "start: the feedback stream was closed %d time(s) right after it started", pcm_close_n);
    CHECK(listed(&adev) == 1, "start: %d usecase(s) listed while the feedback runs, want 1", listed(&adev));
    CHECK(snd_on[VI] == 1 && route_on == 1, "start: VI device %d, route %d while running, want 1 and 1", snd_on[VI], route_on);
    /* Lenovo's own HAL runs the feedback as the speaker calibration capture (2026-11-30): the
     * voice-call usecase has another PCM and route ("pcm not ready" on the tablet), and a stop
     * that looks the feedback up as a voice call would take a real call's usecase out. */
    CHECK(route_usecase == USECASE_AUDIO_SPKR_CALIB_TX && route_type == PCM_CAPTURE,
          "start: route of usecase %d type %d, want USECASE_AUDIO_SPKR_CALIB_TX (%d), capture", route_usecase, route_type, USECASE_AUDIO_SPKR_CALIB_TX);
    CHECK(pcm_id_usecase == USECASE_AUDIO_SPKR_CALIB_TX && pcm_id_type == PCM_CAPTURE,
          "start: PCM id asked for usecase %d type %d, want USECASE_AUDIO_SPKR_CALIB_TX (%d), capture", pcm_id_usecase, pcm_id_type, USECASE_AUDIO_SPKR_CALIB_TX);
    CHECK(opened_device == pcm_id_ret, "start: opened PCM %d, the platform said %d", opened_device, pcm_id_ret);
    CHECK(get_usecase_from_list(&adev, USECASE_VOICE_CALL) == NULL, "start: the feedback is listed as a voice call");
    r = amp->set_feedback(amp, &adev, SND_DEVICE_OUT_SPEAKER, false);
    CHECK(pcm_close_n == 1, "stop: stream closed %d time(s), want 1", pcm_close_n);
    CHECK(listed(&adev) == 0 && snd_on[VI] == 0 && route_on == 0,
          "stop: %d usecase(s), VI device %d, route %d left, want 0 0 0", listed(&adev), snd_on[VI], route_on);

    /* 2. No PCM id for the feedback: nothing may be left behind. */
    pcm_id_ret = -1; pcm_close_n = 0;
    r = amp->set_feedback(amp, &adev, SND_DEVICE_OUT_SPEAKER, true);
    CHECK(r < 0, "no pcm id: returned %d", r);
    CHECK(listed(&adev) == 0 && snd_on[VI] == 0 && route_on == 0,
          "no pcm id: %d usecase(s), VI device %d, route %d left, want 0 0 0", listed(&adev), snd_on[VI], route_on);
    while (listed(&adev)) list_remove(adev.usecase_list.next);   /* keep the next case independent */
    snd_on[VI] = 0; route_on = 0;

    /* 3. pcm_start fails: the stream is closed and nothing is left behind. */
    pcm_id_ret = 7; pcm_start_ret = -5; pcm_close_n = 0;
    r = amp->set_feedback(amp, &adev, SND_DEVICE_OUT_SPEAKER, true);
    CHECK(r < 0 && pcm_close_n == 1, "start fails: returned %d, stream closed %d time(s)", r, pcm_close_n);
    CHECK(listed(&adev) == 0 && snd_on[VI] == 0 && route_on == 0,
          "start fails: %d usecase(s), VI device %d, route %d left", listed(&adev), snd_on[VI], route_on);
    pcm_start_ret = 0;

    /* 4. A device that is not a speaker gets no feedback. */
    r = amp->set_feedback(amp, &adev, SND_DEVICE_OUT_HEADPHONES, true);
    CHECK(r == 0 && listed(&adev) == 0 && pcm_open_n == 2, "headphones: returned %d, %d usecase(s), %d opens", r, listed(&adev), pcm_open_n);

    /* 4b. The switch goes off while the feedback runs: the stop still ends it. */
    pcm_close_n = 0;
    r = amp->set_feedback(amp, &adev, SND_DEVICE_OUT_SPEAKER, true);
    test_prop_feedback = NULL;
    amp->set_feedback(amp, &adev, SND_DEVICE_OUT_SPEAKER, false);
    CHECK(r == 0 && pcm_close_n == 1 && listed(&adev) == 0 && snd_on[VI] == 0 && route_on == 0,
          "switch off while running: start %d, %d close(s), %d usecase(s), VI device %d, route %d, want 0 1 0 0 0",
          r, pcm_close_n, listed(&adev), snd_on[VI], route_on);
    test_prop_feedback = "1";

    /* 5. A voice call is going on: the feedback starts and stops beside it and leaves the
     *    call's usecase where it is. */
    struct audio_usecase call = { .id = USECASE_VOICE_CALL, .type = PCM_CAPTURE };
    list_add_tail(&adev.usecase_list, &call.list);
    pcm_close_n = 0;
    r = amp->set_feedback(amp, &adev, SND_DEVICE_OUT_SPEAKER, true);
    CHECK(r == 0 && listed(&adev) == 2, "call: start returned %d, %d usecase(s), want 0 and 2", r, listed(&adev));
    r = amp->set_feedback(amp, &adev, SND_DEVICE_OUT_SPEAKER, false);
    CHECK(pcm_close_n == 1, "call: stop closed the stream %d time(s), want 1", pcm_close_n);
    CHECK(get_usecase_from_list(&adev, USECASE_VOICE_CALL) == &call && listed(&adev) == 1,
          "call: after the feedback stopped the call's usecase is %s, %d usecase(s) listed, want it and 1",
          get_usecase_from_list(&adev, USECASE_VOICE_CALL) == &call ? "listed" : "gone", listed(&adev));
    while (listed(&adev)) list_remove(adev.usecase_list.next);

    /* 7. The speakers' arrangement (aw882xx_spin_switch through the mixer paths speaker_spin_<n>).
     *    The amplifiers' DSP takes it only while the speakers play and starts every playback in
     *    the portrait arrangement (2026-12-01: both channels from the middle of the tablet held in
     *    landscape), so the last rotation is sent again, forced, when the speakers start. */
    CHECK(amp->output_stream_start != NULL, "arrangement: no output_stream_start (the HAL calls it after a stream's PCM is prepared)");
    if (amp->output_stream_start) {
        struct stream_out deep = { .usecase = USECASE_AUDIO_PLAYBACK_DEEP_BUFFER };
        struct stream_out fast = { .usecase = USECASE_AUDIO_PLAYBACK_LOW_LATENCY };
        struct stream_out offl = { .usecase = USECASE_AUDIO_PLAYBACK_OFFLOAD };
        struct audio_usecase u_deep = { .id = USECASE_AUDIO_PLAYBACK_DEEP_BUFFER, .type = PCM_PLAYBACK, .out_snd_device = SND_DEVICE_OUT_SPEAKER };
        struct audio_usecase u_fast = { .id = USECASE_AUDIO_PLAYBACK_LOW_LATENCY, .type = PCM_PLAYBACK, .out_snd_device = SND_DEVICE_OUT_SPEAKER };
        struct audio_usecase u_vi   = { .id = USECASE_AUDIO_SPKR_CALIB_TX, .type = PCM_CAPTURE, .out_snd_device = SND_DEVICE_OUT_SPEAKER };
        list_add_tail(&adev.usecase_list, &u_deep.list);

        /* a. No rotation has come from the HAL yet: the mixer paths are left alone. */
        route_log[0] = 0;
        r = amp->output_stream_start(amp, &deep.stream, false);
        CHECK(r == 0 && !route_log[0], "arrangement, no rotation yet: returned %d, mixer got '%s', want nothing", r, route_log);

        /* b. A rotation: stored, and applied at once for speakers that play (not forced). */
        parm_rotation = 90; route_log[0] = 0;
        r = amp->set_parameters(amp, NULL);
        CHECK(r == 0 && !strcmp(route_log, "apply speaker_spin_90;"), "rotation 90: returned %d, mixer got '%s', want 'apply speaker_spin_90;'", r, route_log);
        parm_rotation = -1;

        /* c. The first stream on the speakers starts: reset, then the arrangement, in that order
         *    (audio_route writes only values it takes for changed; the DSP has forgotten it). */
        route_log[0] = 0;
        r = amp->output_stream_start(amp, &deep.stream, false);
        CHECK(r == 0 && !strcmp(route_log, "reset speaker_spin_90;apply speaker_spin_90;"),
              "first speaker stream: returned %d, mixer got '%s', want 'reset speaker_spin_90;apply speaker_spin_90;'", r, route_log);

        /* d. Parameters without a rotation change nothing and send nothing. */
        route_log[0] = 0;
        r = amp->set_parameters(amp, NULL);
        CHECK(r == 0 && !route_log[0], "parameters without a rotation: returned %d, mixer got '%s'", r, route_log);

        /* e. The speaker feedback's capture is no second playback: the arrangement is still sent. */
        list_add_tail(&adev.usecase_list, &u_vi.list);
        route_log[0] = 0;
        amp->output_stream_start(amp, &deep.stream, false);
        CHECK(!strcmp(route_log, "reset speaker_spin_90;apply speaker_spin_90;"),
              "speaker stream beside the feedback capture: mixer got '%s', want reset and apply", route_log);
        list_remove(&u_vi.list);

        /* f. Another stream already plays on the speakers: the DSP runs and has the arrangement;
         *    a forced reset would put the portrait one in for a moment. */
        list_add_tail(&adev.usecase_list, &u_fast.list);
        route_log[0] = 0;
        amp->output_stream_start(amp, &deep.stream, false);
        amp->output_stream_start(amp, &fast.stream, false);
        CHECK(!route_log[0], "second speaker stream: mixer got '%s', want nothing", route_log);
        list_remove(&u_fast.list);

        /* g. A stream on headphones, and one whose usecase the HAL does not list: nothing. */
        u_deep.out_snd_device = SND_DEVICE_OUT_HEADPHONES;
        route_log[0] = 0;
        amp->output_stream_start(amp, &deep.stream, false);
        r = amp->output_stream_start(amp, &offl.stream, true);
        CHECK(r == 0 && !route_log[0], "headphones, unlisted usecase: returned %d, mixer got '%s', want nothing", r, route_log);
        u_deep.out_snd_device = SND_DEVICE_OUT_SPEAKER;

        /* h. A rotation that is no quarter turn is refused and the last good one stays. */
        parm_rotation = 45; route_log[0] = 0;
        r = amp->set_parameters(amp, NULL);
        CHECK(r < 0 && !route_log[0], "rotation 45: returned %d, mixer got '%s', want an error and nothing", r, route_log);
        parm_rotation = -1;
        amp->output_stream_start(amp, &deep.stream, false);
        CHECK(!strcmp(route_log, "reset speaker_spin_90;apply speaker_spin_90;"), "after the refused rotation: mixer got '%s', want 90 again", route_log);

        /* i. The tablet is turned back upright while nothing plays: the next start sends 0. */
        parm_rotation = 0; amp->set_parameters(amp, NULL); parm_rotation = -1;
        route_log[0] = 0;
        amp->output_stream_start(amp, &deep.stream, false);
        CHECK(!strcmp(route_log, "reset speaker_spin_0;apply speaker_spin_0;"), "rotation 0, next start: mixer got '%s'", route_log);
        list_remove(&u_deep.list);
    }

    /* 6. Closing the device, as adev_close does through amplifier_close. */
    if (dev->close) {
        r = amplifier_device_close(amp);
        CHECK(r == 0, "close: returned %d", r);
        CHECK(aw882xx_dev == NULL, "close: the module's state was not freed");
    }
    printf("failures: %d\n", fails);
    return fails;
}
