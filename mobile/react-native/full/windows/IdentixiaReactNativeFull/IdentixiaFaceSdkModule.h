#pragma once

#include "pch.h"
#include "NativeModules.h"

namespace winrt::Identixia::FaceSdk {

REACT_MODULE(IdentixiaFaceSdkModule, L"IdentixiaFaceSDK");
struct IdentixiaFaceSdkModule {
  REACT_METHOD(Setup, L"setup");
  void Setup(winrt::Microsoft::ReactNative::JSValueObject args, winrt::Microsoft::ReactNative::ReactPromise<winrt::Microsoft::ReactNative::JSValueObject> promise) noexcept;

  REACT_METHOD(Activate, L"activate");
  void Activate(winrt::Microsoft::ReactNative::JSValueObject args, winrt::Microsoft::ReactNative::ReactPromise<int> promise) noexcept;

  REACT_METHOD(Open, L"open");
  void Open(winrt::Microsoft::ReactNative::JSValueObject args, winrt::Microsoft::ReactNative::ReactPromise<void> promise) noexcept;

  REACT_METHOD(Execute, L"execute");
  void Execute(winrt::Microsoft::ReactNative::JSValueObject args, winrt::Microsoft::ReactNative::ReactPromise<std::string> promise) noexcept;
};

} // namespace winrt::Identixia::FaceSdk
