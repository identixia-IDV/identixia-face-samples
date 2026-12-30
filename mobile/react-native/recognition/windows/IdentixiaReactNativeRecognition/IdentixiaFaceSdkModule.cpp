#include "pch.h"
#include "IdentixiaFaceSdkModule.h"
#include "NativeModules.h"

#include <windows.h>

#include <filesystem>
#include <fstream>
#include <map>
#include <mutex>
#include <sstream>
#include <stdexcept>
#include <string>
#include <vector>

namespace fs = std::filesystem;
using winrt::Microsoft::ReactNative::JSValue;
using winrt::Microsoft::ReactNative::JSValueObject;
using winrt::Microsoft::ReactNative::JSValueType;
using winrt::Microsoft::ReactNative::ReactPromise;

namespace winrt::Identixia::FaceSdk {
namespace {

struct ix_face_bytes {
  const uint8_t *ptr;
  size_t len;
};
struct ix_face_part {
  ix_face_bytes name;
  ix_face_bytes data;
};
struct ix_face_request {
  uint32_t struct_size;
  ix_face_bytes json;
  const ix_face_part *parts;
  size_t part_count;
};

using AbiFn = uint32_t(__cdecl *)();
using CreateFn = int32_t(__cdecl *)(const ix_face_request *, void **, void **);
using ExecuteFn = int32_t(__cdecl *)(void *, const ix_face_request *, void **);
using JsonFn = ix_face_bytes(__cdecl *)(const void *);
using ReleaseFn = void(__cdecl *)(void *);
using DestroyFn = void(__cdecl *)(void *);
using ActivateFn = int(__cdecl *)(const char *);

HMODULE gLibrary = nullptr;
AbiFn gAbi = nullptr;
CreateFn gCreate = nullptr;
ExecuteFn gExecute = nullptr;
JsonFn gJson = nullptr;
ReleaseFn gRelease = nullptr;
DestroyFn gDestroy = nullptr;
ActivateFn gActivate = nullptr;

std::mutex gLock;
void *gContext = nullptr;
std::map<std::string, void *> gContexts;
fs::path gDesktop;
fs::path gGrantPath;

std::string FailMessage(const std::string &message) { return message; }

std::string ArgString(const JSValueObject &args, const char *key, const std::string &fallback) {
  auto it = args.find(key);
  if (it == args.end() || it->second.IsNull()) return fallback;
  if (it->second.Type() == JSValueType::String) return it->second.AsString();
  return fallback;
}

std::string ReadFile(const fs::path &path) {
  std::ifstream in(path, std::ios::binary);
  if (!in) throw std::runtime_error("The Identixia file could not be read: " + path.string());
  std::ostringstream out;
  out << in.rdbuf();
  return out.str();
}

void WriteFile(const fs::path &path, const std::string &text) {
  fs::create_directories(path.parent_path());
  std::ofstream out(path, std::ios::binary | std::ios::trunc);
  if (!out) throw std::runtime_error("The Identixia file could not be written: " + path.string());
  out.write(text.data(), static_cast<std::streamsize>(text.size()));
}

std::wstring ModuleDir() {
  wchar_t buffer[MAX_PATH];
  DWORD n = GetModuleFileNameW(nullptr, buffer, MAX_PATH);
  if (!n) return L".";
  return fs::path(buffer).parent_path().wstring();
}

fs::path DesktopRoot() {
  const fs::path exe = ModuleDir();
  const fs::path candidates[] = {
      exe / "desktop" / "windows",
      exe / "resources" / "desktop" / "windows",
      fs::current_path() / "desktop" / "windows",
  };
  for (const auto &root : candidates) {
    if (fs::exists(root / "grant.json")) return root;
  }
  throw std::runtime_error(
      "The app has no Identixia desktop runtime. Bundle desktop/windows with models, the library, the license, and grant.json.");
}

std::string TakeResult(void *result) {
  if (!result || !gJson || !gRelease) return "";
  ix_face_bytes json = gJson(result);
  std::string text;
  if (json.ptr && json.len) text.assign(reinterpret_cast<const char *>(json.ptr), json.len);
  gRelease(result);
  return text;
}

void LoadLibraryAt(const fs::path &library) {
  if (gLibrary) return;
  SetDllDirectoryW(library.parent_path().wstring().c_str());
  gLibrary = LoadLibraryW(library.wstring().c_str());
  if (!gLibrary) throw std::runtime_error("The Identixia library could not be opened: " + library.string());
  gAbi = reinterpret_cast<AbiFn>(GetProcAddress(gLibrary, "ix_face_abi_version"));
  gCreate = reinterpret_cast<CreateFn>(GetProcAddress(gLibrary, "ix_face_create"));
  gExecute = reinterpret_cast<ExecuteFn>(GetProcAddress(gLibrary, "ix_face_execute"));
  gJson = reinterpret_cast<JsonFn>(GetProcAddress(gLibrary, "ix_face_result_json"));
  gRelease = reinterpret_cast<ReleaseFn>(GetProcAddress(gLibrary, "ix_face_result_release"));
  gDestroy = reinterpret_cast<DestroyFn>(GetProcAddress(gLibrary, "ix_face_destroy"));
  gActivate = reinterpret_cast<ActivateFn>(GetProcAddress(gLibrary, "ix_face_activate"));
  if (!gAbi || !gCreate || !gExecute || !gJson || !gRelease || !gDestroy || !gActivate) {
    throw std::runtime_error("The Identixia library is missing the C ABI.");
  }
}

std::vector<uint8_t> DecodeBase64(const std::string &text) {
  static const int8_t table[256] = {
      -1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,
      -1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,62,-1,-1,-1,63,52,53,54,55,56,57,58,59,60,61,-1,-1,-1,-1,-1,-1,
      -1,0,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,-1,-1,-1,-1,-1,
      -1,26,27,28,29,30,31,32,33,34,35,36,37,38,39,40,41,42,43,44,45,46,47,48,49,50,51,-1,-1,-1,-1,-1};
  std::vector<uint8_t> out;
  int val = 0, bits = -8;
  for (unsigned char c : text) {
    if (c == '=' || c == '\n' || c == '\r' || c == ' ') continue;
    int8_t d = c < 128 ? table[c] : -1;
    if (d < 0) throw std::runtime_error("A request part is not base64.");
    val = (val << 6) + d;
    bits += 6;
    if (bits >= 0) {
      out.push_back(static_cast<uint8_t>((val >> bits) & 0xFF));
      bits -= 8;
    }
  }
  return out;
}

std::string PipelineOf(const std::string &config) {
  auto key = config.find("\"pipeline\"");
  if (key == std::string::npos) return "default";
  auto colon = config.find(':', key);
  auto quote = config.find('"', colon);
  if (colon == std::string::npos || quote == std::string::npos) return "default";
  auto end = config.find('"', quote + 1);
  if (end == std::string::npos) return "default";
  return config.substr(quote + 1, end - quote - 1);
}

void *CreateContext(const std::string &config) {
  if (!gCreate || !gAbi) throw std::runtime_error("The SDK is not set up.");
  if ((gAbi() >> 16) != 1) throw std::runtime_error("ABI major is not 1");
  ix_face_request request{};
  request.struct_size = sizeof(ix_face_request);
  request.json.ptr = reinterpret_cast<const uint8_t *>(config.data());
  request.json.len = config.size();
  void *ctx = nullptr;
  void *result = nullptr;
  int32_t status = gCreate(&request, &ctx, &result);
  std::string reason = TakeResult(result);
  if (status != 0 || !ctx) {
    throw std::runtime_error("open failed (status " + std::to_string(status) + ")" + (reason.empty() ? "" : " " + reason));
  }
  return ctx;
}

std::string ExecuteContext(void *ctx, const std::string &requestText, const JSValueObject *parts) {
  if (!ctx || !gExecute) throw std::runtime_error("context is not open");
  std::vector<std::string> names;
  std::vector<std::vector<uint8_t>> blobs;
  std::vector<ix_face_part> built;
  if (parts) {
    for (const auto &entry : *parts) {
      names.push_back(entry.first);
      blobs.push_back(DecodeBase64(entry.second.AsString()));
    }
    built.resize(names.size());
    for (size_t i = 0; i < names.size(); ++i) {
      built[i].name.ptr = reinterpret_cast<const uint8_t *>(names[i].data());
      built[i].name.len = names[i].size();
      built[i].data.ptr = blobs[i].data();
      built[i].data.len = blobs[i].size();
    }
  }
  ix_face_request request{};
  request.struct_size = sizeof(ix_face_request);
  request.json.ptr = reinterpret_cast<const uint8_t *>(requestText.data());
  request.json.len = requestText.size();
  request.parts = built.empty() ? nullptr : built.data();
  request.part_count = built.size();
  void *result = nullptr;
  gExecute(ctx, &request, &result);
  if (!result) throw std::runtime_error("The SDK returned no result.");
  return TakeResult(result);
}

// FaceSDK 2.0.4 on Windows needs an ASCII alias for non-ASCII file paths.
std::string SdkPath(const std::wstring& path) {
  std::wstring name = path;
  bool ascii = true;
  for (auto ch : name) if (ch > 127) ascii = false;
  if (!ascii) {
    const DWORD count = GetShortPathNameW(path.c_str(), nullptr, 0);
    if (count) {
      std::wstring alias(count, L'\0');
      const DWORD length = GetShortPathNameW(path.c_str(), alias.data(), count);
      if (length > 0 && length < count) name.assign(alias.data(), length);
    }
  }
  const int n = WideCharToMultiByte(CP_UTF8, 0, name.c_str(), -1, nullptr, 0, nullptr, nullptr);
  if (n <= 1) return {};
  std::string utf8(n, '\0');
  if (!WideCharToMultiByte(CP_UTF8, 0, name.c_str(), -1, utf8.data(), n, nullptr, nullptr)) return {};
  utf8.resize(n - 1);
  return utf8;
}

JSValueObject SetupSdk(const std::string &grant) {
  gDesktop = DesktopRoot();
  fs::path models = gDesktop / "models";
  if (!fs::exists(models / "catalog.ixm")) {
    throw std::runtime_error("The app has no Identixia models. Bundle catalog.ixm and the licensed model files as desktop/windows/models.");
  }
  fs::path library = gDesktop / "lib" / "identixia_face.dll";
  if (!fs::exists(library)) throw std::runtime_error("The desktop SDK library is missing: " + library.string());
  wchar_t local[MAX_PATH];
  DWORD n = GetEnvironmentVariableW(L"LOCALAPPDATA", local, MAX_PATH);
  fs::path support = (n ? fs::path(local) : fs::temp_directory_path()) / "identixia";
  gGrantPath = support / "grant.json";
  fs::path bundled = gDesktop / "grant.json";
  if (fs::exists(bundled)) WriteFile(gGrantPath, ReadFile(bundled));
  else WriteFile(gGrantPath, grant);
  LoadLibraryAt(library);
  JSValueObject info;
  info["modelRoot"] = SdkPath(models.wstring());
  info["grantPath"] = SdkPath(gGrantPath.wstring());
  info["platform"] = "windows";
  return info;
}

} // namespace

void IdentixiaFaceSdkModule::Setup(JSValueObject args, ReactPromise<JSValueObject> promise) noexcept {
  try {
    std::lock_guard<std::mutex> lock(gLock);
    promise.Resolve(SetupSdk(ArgString(args, "grant", "")));
  } catch (const std::exception &error) {
    promise.Reject(error.what());
  }
}

void IdentixiaFaceSdkModule::Activate(JSValueObject args, ReactPromise<int> promise) noexcept {
  try {
    std::lock_guard<std::mutex> lock(gLock);
    if (!gActivate) throw std::runtime_error("The SDK is not set up.");
    int status = gActivate(ArgString(args, "license", "").c_str());
    if (status != 0) throw std::runtime_error("The license was not accepted (status " + std::to_string(status) + ").");
    promise.Resolve(0);
  } catch (const std::exception &error) {
    promise.Reject(error.what());
  }
}

void IdentixiaFaceSdkModule::Open(JSValueObject args, ReactPromise<void> promise) noexcept {
  try {
    std::lock_guard<std::mutex> lock(gLock);
    std::string config = ArgString(args, "config", "{}");
    std::string pipeline = PipelineOf(config);
    auto existing = gContexts.find(pipeline);
    if (existing != gContexts.end()) {
      gContext = existing->second;
      promise.Resolve();
      return;
    }
    void *opened = CreateContext(config);
    gContexts[pipeline] = opened;
    gContext = opened;
    promise.Resolve();
  } catch (const std::exception &error) {
    promise.Reject(error.what());
  }
}

void IdentixiaFaceSdkModule::Execute(JSValueObject args, ReactPromise<std::string> promise) noexcept {
  try {
    std::lock_guard<std::mutex> lock(gLock);
    const JSValueObject *parts = nullptr;
    auto it = args.find("parts");
    if (it != args.end() && it->second.Type() == JSValueType::Object) parts = &it->second.AsObject();
    promise.Resolve(ExecuteContext(gContext, ArgString(args, "request", "{}"), parts));
  } catch (const std::exception &error) {
    promise.Reject(error.what());
  }
}

} // namespace winrt::Identixia::FaceSdk
