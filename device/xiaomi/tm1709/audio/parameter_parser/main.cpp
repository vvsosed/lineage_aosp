/*
 * Registers the parameter parser of this device as
 * android.media.audio.IHalAdapterVendorExtension/default (see Android.bp).
 */

#define LOG_TAG "tm1709_AudioParams"

#include <android-base/logging.h>
#include <android/binder_manager.h>
#include <android/binder_process.h>

#include "ParameterParser.h"

int main() {
    android::base::InitLogging(nullptr, android::base::LogdLogger(android::base::MAIN));
    const std::string name =
            std::string(::aidl::android::media::audio::IHalAdapterVendorExtension::descriptor) +
            "/default";
    auto parser = ndk::SharedRefBase::make<tm1709::audio::ParameterParser>();
    const binder_status_t status = AServiceManager_addService(parser->asBinder().get(), name.c_str());
    if (status != STATUS_OK) {
        LOG(FATAL) << "failed to register \"" << name << "\": " << status;
    }
    LOG(INFO) << "registered \"" << name << "\"";
    ABinderProcess_joinThreadPool();
    return 1;  // joinThreadPool does not return
}
