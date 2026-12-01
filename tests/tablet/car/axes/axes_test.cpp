// Host test of frameworks/native/services/sensorservice/SensorAxesTurn.h (this project's patch
// frameworks/native/0001): the sensor service turns the motion sensors' axes by
// debug.sensors.axes_turn. Built by axes-test.sh against the header in the source tree.
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <random>

#include "SensorAxesTurn.h"

using android::SensorAxesTurn::apply;
using android::SensorAxesTurn::isValidTurn;

static int failures = 0;
static void check(bool ok, const char* what) {
    std::printf("%s  %s\n", ok ? "ok  " : "FAIL", what);
    if (!ok) failures++;
}
static bool near(float a, float b, float eps = 1e-4f) { return std::fabs(a - b) <= eps; }

static sensors_event_t ev(int type, std::initializer_list<float> v) {
    sensors_event_t e{};
    e.version = sizeof(sensors_event_t);
    e.type = type;
    int i = 0;
    for (float f : v) e.data[i++] = f;
    return e;
}

// Android's SensorManager.getRotationMatrixFromVector: R maps device coordinates to world ones.
static void matrixOf(const float* q, float R[9]) {
    float x = q[0], y = q[1], z = q[2], w = q[3];
    R[0] = 1 - 2 * y * y - 2 * z * z; R[1] = 2 * x * y - 2 * z * w;     R[2] = 2 * x * z + 2 * y * w;
    R[3] = 2 * x * y + 2 * z * w;     R[4] = 1 - 2 * x * x - 2 * z * z; R[5] = 2 * y * z - 2 * x * w;
    R[6] = 2 * x * z - 2 * y * w;     R[7] = 2 * y * z + 2 * x * w;     R[8] = 1 - 2 * x * x - 2 * y * y;
}
// device = R^T world
static void toDevice(const float R[9], const float w[3], float d[3]) {
    for (int i = 0; i < 3; i++) d[i] = R[i] * w[0] + R[3 + i] * w[1] + R[6 + i] * w[2];
}

int main() {
    // The reading of 2026-12-01 in landscape (the UI upright): gravity on the panel's +x.
    // With the turn the device's natural orientation sets, Android must see it on +y.
    {
        auto e = ev(SENSOR_TYPE_ACCELEROMETER, {9.4f, 0.2f, 2.0f});
        apply(e, 90);
        check(near(e.data[0], -0.2f) && near(e.data[1], 9.4f) && near(e.data[2], 2.0f),
              "accelerometer, turn 90: landscape reading (9.4, 0.2, 2.0) -> (-0.2, 9.4, 2.0)");
    }
    {
        auto a = ev(SENSOR_TYPE_GYROSCOPE, {1, 2, 3});
        auto b = a, c = a, d = a;
        apply(b, 180); apply(c, 270); apply(d, 0);
        check(near(b.data[0], -1) && near(b.data[1], -2) && near(b.data[2], 3), "gyroscope, turn 180: (-x, -y, z)");
        check(near(c.data[0], 2) && near(c.data[1], -1) && near(c.data[2], 3), "gyroscope, turn 270: (y, -x, z)");
        check(near(d.data[0], 1) && near(d.data[1], 2) && near(d.data[2], 3), "turn 0 changes nothing");
    }
    {
        // the status byte after the three values (sensors_vec_t.status) stays
        auto e = ev(SENSOR_TYPE_ACCELEROMETER, {1, 2, 3});
        e.acceleration.status = SENSOR_STATUS_ACCURACY_HIGH;
        apply(e, 90);
        check(e.acceleration.status == SENSOR_STATUS_ACCURACY_HIGH, "accelerometer status byte kept");
    }
    for (int t : {SENSOR_TYPE_GYROSCOPE_UNCALIBRATED, SENSOR_TYPE_ACCELEROMETER_UNCALIBRATED,
                  SENSOR_TYPE_MAGNETIC_FIELD_UNCALIBRATED}) {
        auto e = ev(t, {1, 2, 3, 4, 5, 6});
        apply(e, 90);
        char msg[96];
        std::snprintf(msg, sizeof msg, "uncalibrated type %d, turn 90: values and bias turned", t);
        check(near(e.data[0], -2) && near(e.data[1], 1) && near(e.data[2], 3) &&
              near(e.data[3], -5) && near(e.data[4], 4) && near(e.data[5], 6), msg);
    }
    {
        auto e = ev(SENSOR_TYPE_ACCELEROMETER_LIMITED_AXES, {1, 2, 3, 1, 0, 1});
        apply(e, 90);
        check(near(e.data[0], -2) && near(e.data[1], 1) && near(e.data[2], 3) &&
              near(e.data[3], 0) && near(e.data[4], 1) && near(e.data[5], 1),
              "limited axes, turn 90: values turned, x/y support flags swapped");
        auto u = ev(SENSOR_TYPE_GYROSCOPE_LIMITED_AXES_UNCALIBRATED, {1, 2, 3, 4, 5, 6, 1, 0, 1});
        apply(u, 270);
        check(near(u.data[0], 2) && near(u.data[1], -1) && near(u.data[3], 5) && near(u.data[4], -4) &&
              near(u.data[6], 0) && near(u.data[7], 1) && near(u.data[8], 1),
              "limited axes uncalibrated, turn 270: values, bias turned, flags swapped");
    }
    {
        // 0: natural orientation, 1: turned 90 degrees counterclockwise from it (+x up), ...
        // The landscape hold is 1 in the panel's frame and must be 0 after the turn.
        bool ok = true;
        const int expect90[4] = {3, 0, 1, 2};
        for (int v = 0; v < 4; v++) {
            auto e = ev(SENSOR_TYPE_DEVICE_ORIENTATION, {float(v)});
            apply(e, 90);
            ok = ok && near(e.data[0], float(expect90[v]));
        }
        check(ok, "device orientation, turn 90: 0->3, 1->0, 2->1, 3->2");
    }
    for (int t : {int(SENSOR_TYPE_LIGHT), int(SENSOR_TYPE_PROXIMITY), int(SENSOR_TYPE_STEP_COUNTER),
                  int(SENSOR_TYPE_META_DATA), int(SENSOR_TYPE_ADDITIONAL_INFO), 33171006}) {
        auto e = ev(t, {1, 2, 3, 4, 5, 6, 7, 8, 9});
        auto before = e;
        apply(e, 90);
        char msg[64];
        std::snprintf(msg, sizeof msg, "type %d left alone", t);
        check(std::memcmp(&e, &before, sizeof e) == 0, msg);
    }
    check(isValidTurn(0) && isValidTurn(90) && isValidTurn(180) && isValidTurn(270) &&
          !isValidTurn(45) && !isValidTurn(-90) && !isValidTurn(360), "valid turns: 0, 90, 180, 270");

    // Rotation vectors against the vector sensors: for random orientations the turned quaternion
    // must map world gravity and world north to exactly the turned accelerometer and magnetometer
    // readings, and keep w >= 0 (apps that read three values compute w as a positive root).
    std::mt19937 rng(1);
    std::normal_distribution<float> nd;
    for (int turn : {90, 180, 270}) {
        bool ok = true, wpos = true, acc = true;
        for (int n = 0; n < 2000; n++) {
            float q[4] = {nd(rng), nd(rng), nd(rng), nd(rng)};
            float len = std::sqrt(q[0] * q[0] + q[1] * q[1] + q[2] * q[2] + q[3] * q[3]);
            for (float& f : q) f /= len;
            if (q[3] < 0) for (float& f : q) f = -f;
            float R[9];
            matrixOf(q, R);
            const float g[3] = {0, 0, 9.81f}, north[3] = {0, 30, -20};
            float dg[3], dn[3];
            toDevice(R, g, dg);
            toDevice(R, north, dn);
            auto accel = ev(SENSOR_TYPE_ACCELEROMETER, {dg[0], dg[1], dg[2]});
            auto mag = ev(SENSOR_TYPE_MAGNETIC_FIELD, {dn[0], dn[1], dn[2]});
            for (int t : {SENSOR_TYPE_GAME_ROTATION_VECTOR, SENSOR_TYPE_ROTATION_VECTOR,
                          SENSOR_TYPE_GEOMAGNETIC_ROTATION_VECTOR}) {
                auto rv = ev(t, {q[0], q[1], q[2], q[3], 0.25f});
                apply(rv, turn);
                if (rv.data[3] < 0) wpos = false;
                if (t != SENSOR_TYPE_GAME_ROTATION_VECTOR && !near(rv.data[4], 0.25f)) acc = false;
                float R2[9], g2[3], n2[3];
                matrixOf(rv.data, R2);
                toDevice(R2, g, g2);
                toDevice(R2, north, n2);
                auto a2 = accel, m2 = mag;
                apply(a2, turn);
                apply(m2, turn);
                for (int i = 0; i < 3; i++) {
                    if (!near(g2[i], a2.data[i], 2e-3f) || !near(n2[i], m2.data[i], 5e-3f)) ok = false;
                }
            }
        }
        char msg[112];
        std::snprintf(msg, sizeof msg, "rotation vectors, turn %d: agree with the turned accelerometer and magnetometer", turn);
        check(ok, msg);
        std::snprintf(msg, sizeof msg, "rotation vectors, turn %d: w >= 0 after the turn", turn);
        check(wpos, msg);
        std::snprintf(msg, sizeof msg, "rotation vectors, turn %d: heading accuracy kept", turn);
        check(acc, msg);
    }

    std::printf("%s: %d failure(s)\n", failures ? "FAILED" : "PASSED", failures);
    return failures ? 1 : 0;
}
