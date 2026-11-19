/*
 * See ParameterParser.h.
 */

#define LOG_TAG "tm1709_AudioParams"

#include "ParameterParser.h"

#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <map>
#include <optional>

#include <aidl/android/media/audio/common/Float.h>
#include <android-base/logging.h>
#include <media/AudioParameter.h>

namespace tm1709::audio {

namespace {

using ::aidl::android::hardware::audio::core::VendorParameter;
using ::aidl::android::media::audio::common::Float;
using ParameterScope = ::aidl::android::media::audio::IHalAdapterVendorExtension::ParameterScope;
using ScopeType = ::aidl::android::media::audio::IHalAdapterVendorExtension::ScopeType;

struct Control {
    const char* key;        // text key of a value, e.g. "mainline_mic_level"
    const char* range_key;  // text key of its range
    const char* id;         // vendor parameter id of the value, e.g. "mainline.mic_level"
};

constexpr Control kControls[] = {
        {"mainline_mic_boost", "mainline_mic_boost_range", "mainline.mic_boost"},
        {"mainline_mic_level", "mainline_mic_level_range", "mainline.mic_level"},
};

constexpr const char* kRangeParts[] = {"_min", "_max", "_step"};

// Only the audio service's main module has the controls.
bool IsMainModule(const ParameterScope& scope) {
    return scope.scope == ScopeType::MODULE && scope.instanceName == "default";
}

// At most two decimals, without trailing zeros: -17.25, 30, 0.75.
std::string FormatDb(float db) {
    char text[32];
    snprintf(text, sizeof(text), "%.2f", db);
    std::string s(text);
    s.erase(s.find_last_not_of('0') + 1);
    if (!s.empty() && s.back() == '.') s.pop_back();
    if (s == "-0") s = "0";
    return s;
}

// A finite number that takes the whole text, or nothing.
std::optional<float> ParseDb(const std::string& text) {
    if (text.empty()) return std::nullopt;
    char* end = nullptr;
    const float value = strtof(text.c_str(), &end);
    if (end == nullptr || *end != '\0' || !std::isfinite(value)) return std::nullopt;
    return value;
}

std::vector<std::pair<std::string, std::string>> Pairs(const std::string& raw) {
    std::vector<std::pair<std::string, std::string>> pairs;
    const ::android::AudioParameter params{::android::String8(raw.c_str())};
    for (size_t i = 0; i < params.size(); ++i) {
        ::android::String8 key, value;
        if (params.getAt(i, key, value) == ::android::OK) {
            pairs.emplace_back(key.c_str(), value.c_str());
        }
    }
    return pairs;
}

}  // namespace

::ndk::ScopedAStatus ParameterParser::parseVendorParameterIds(const ParameterScope& in_scope,
                                                              const std::string& in_rawKeys,
                                                              std::vector<std::string>* ids) {
    if (!IsMainModule(in_scope)) return ::ndk::ScopedAStatus::ok();
    for (const auto& [key, unused] : Pairs(in_rawKeys)) {
        for (const Control& c : kControls) {
            if (key == c.key) {
                ids->emplace_back(c.id);
            } else if (key == c.range_key) {
                for (const char* part : kRangeParts) ids->push_back(std::string(c.id) + part);
            }
        }
    }
    return ::ndk::ScopedAStatus::ok();
}

::ndk::ScopedAStatus ParameterParser::parseVendorParameters(
        const ParameterScope& in_scope, const std::string& in_rawKeysAndValues,
        std::vector<VendorParameter>* sync_parameters, std::vector<VendorParameter>*) {
    if (!IsMainModule(in_scope)) return ::ndk::ScopedAStatus::ok();
    for (const auto& [key, text] : Pairs(in_rawKeysAndValues)) {
        for (const Control& c : kControls) {
            if (key != c.key) continue;
            const std::optional<float> db = ParseDb(text);
            if (!db.has_value()) {
                LOG(WARNING) << "ignoring \"" << key << "=" << text << "\": not a number";
                continue;
            }
            VendorParameter parameter{.id = c.id};
            parameter.ext.setParcelable(Float{*db});
            sync_parameters->push_back(std::move(parameter));
        }
    }
    return ::ndk::ScopedAStatus::ok();
}

::ndk::ScopedAStatus ParameterParser::parseBluetoothA2dpReconfigureOffload(
        const std::string&, std::vector<VendorParameter>*) {
    return ::ndk::ScopedAStatus::ok();
}

::ndk::ScopedAStatus ParameterParser::parseBluetoothLeReconfigureOffload(
        const std::string&, std::vector<VendorParameter>*) {
    return ::ndk::ScopedAStatus::ok();
}

::ndk::ScopedAStatus ParameterParser::processVendorParameters(
        const ParameterScope& in_scope, const std::vector<VendorParameter>& in_parameters,
        std::string* key_value_pairs) {
    if (!IsMainModule(in_scope)) return ::ndk::ScopedAStatus::ok();
    std::map<std::string, float> values;
    for (const VendorParameter& p : in_parameters) {
        std::optional<Float> value;
        if (p.ext.getParcelable(&value) == STATUS_OK && value.has_value()) {
            values[p.id] = value->value;
        } else {
            LOG(WARNING) << "no value in the answer for \"" << p.id << "\"";
        }
    }
    ::android::AudioParameter result;
    for (const Control& c : kControls) {
        if (const auto it = values.find(c.id); it != values.end()) {
            result.add(::android::String8(c.key), ::android::String8(FormatDb(it->second).c_str()));
        }
        std::string range;
        bool complete = true;
        for (const char* part : kRangeParts) {
            const auto it = values.find(std::string(c.id) + part);
            if (it == values.end()) {
                complete = false;
                break;
            }
            range += (range.empty() ? "" : ",") + FormatDb(it->second);
        }
        if (complete) {
            result.add(::android::String8(c.range_key), ::android::String8(range.c_str()));
        }
    }
    *key_value_pairs = result.toString().c_str();
    return ::ndk::ScopedAStatus::ok();
}

}  // namespace tm1709::audio
