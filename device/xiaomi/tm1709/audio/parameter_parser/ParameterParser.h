/*
 * Translates the microphone gain keys of AudioManager.setParameters / getParameters into
 * vendor parameters of the audio service's "default" module and back. Every other key, and
 * every other scope (streams, the r_submix and bluetooth modules), is left alone: audioserver
 * sends keys of its own through here too, and an error would reach their senders.
 *
 *   text key (app side)        vendor parameter ids (android.media.audio.common.Float, dB)
 *   mainline_mic_boost         mainline.mic_boost                      set and get
 *   mainline_mic_level         mainline.mic_level                      set and get
 *   mainline_mic_boost_range   mainline.mic_boost_{min,max,step}       get: "min,max,step"
 *   mainline_mic_level_range   mainline.mic_level_{min,max,step}       get: "min,max,step"
 */

#pragma once

#include <aidl/android/media/audio/BnHalAdapterVendorExtension.h>

namespace tm1709::audio {

class ParameterParser : public ::aidl::android::media::audio::BnHalAdapterVendorExtension {
  public:
    ParameterParser() = default;

  private:
    using ParameterScope =
            ::aidl::android::media::audio::IHalAdapterVendorExtension::ParameterScope;
    using VendorParameter = ::aidl::android::hardware::audio::core::VendorParameter;

    ::ndk::ScopedAStatus parseVendorParameterIds(const ParameterScope& in_scope,
                                                 const std::string& in_rawKeys,
                                                 std::vector<std::string>* _aidl_return) override;
    ::ndk::ScopedAStatus parseVendorParameters(
            const ParameterScope& in_scope, const std::string& in_rawKeysAndValues,
            std::vector<VendorParameter>* out_syncParameters,
            std::vector<VendorParameter>* out_asyncParameters) override;
    ::ndk::ScopedAStatus parseBluetoothA2dpReconfigureOffload(
            const std::string& in_rawValue, std::vector<VendorParameter>* _aidl_return) override;
    ::ndk::ScopedAStatus parseBluetoothLeReconfigureOffload(
            const std::string& in_rawValue, std::vector<VendorParameter>* _aidl_return) override;
    ::ndk::ScopedAStatus processVendorParameters(const ParameterScope& in_scope,
                                                 const std::vector<VendorParameter>& in_parameters,
                                                 std::string* _aidl_return) override;
};

}  // namespace tm1709::audio
