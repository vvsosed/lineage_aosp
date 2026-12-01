/* Stand-in for libcutils' properties: the test sets test_props[] (name, value pairs). */
#pragma once
#include <stdint.h>
#include <string.h>
#define PROPERTY_VALUE_MAX 92
extern const char *test_prop_feedback;   /* debug.j606l.aw_feedback, NULL = unset */
static inline int8_t property_get_bool(const char *key, int8_t def) {
    if (strcmp(key, "debug.j606l.aw_feedback") != 0 || !test_prop_feedback) return def;
    if (!strcmp(test_prop_feedback, "1") || !strcmp(test_prop_feedback, "true") || !strcmp(test_prop_feedback, "y")) return 1;
    if (!strcmp(test_prop_feedback, "0") || !strcmp(test_prop_feedback, "false") || !strcmp(test_prop_feedback, "n")) return 0;
    return def;
}
