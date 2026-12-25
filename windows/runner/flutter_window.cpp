#include "flutter_window.h"

#include <shellapi.h>

#include <flutter/standard_method_codec.h>

#include <optional>
#include <string>
#include <variant>

#include "flutter/generated_plugin_registrant.h"

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  SetupPlatformChannel();
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::SetupPlatformChannel() {
  platform_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "lan_iptv/platform",
          &flutter::StandardMethodCodec::GetInstance());

  platform_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        const auto* args =
            std::get_if<flutter::EncodableMap>(call.arguments());

        if (call.method_name() == "setFullscreen") {
          bool enabled = false;
          if (args) {
            auto it = args->find(flutter::EncodableValue("enabled"));
            if (it != args->end()) {
              if (const auto* val = std::get_if<bool>(&it->second)) {
                enabled = *val;
              }
            }
          }
          SetFullscreen(enabled);
          result->Success();
          return;
        }

        if (call.method_name() == "setAlwaysOnTop") {
          bool enabled = false;
          if (args) {
            auto it = args->find(flutter::EncodableValue("enabled"));
            if (it != args->end()) {
              if (const auto* val = std::get_if<bool>(&it->second)) {
                enabled = *val;
              }
            }
          }
          SetAlwaysOnTop(enabled);
          result->Success();
          return;
        }

        if (call.method_name() == "setWindowTitle") {
          if (args) {
            auto it = args->find(flutter::EncodableValue("title"));
            if (it != args->end()) {
              if (const auto* title = std::get_if<std::string>(&it->second)) {
                SetWindowTitleUtf8(*title);
              }
            }
          }
          result->Success();
          return;
        }

        if (call.method_name() == "getAppVersion") {
#if defined(FLUTTER_VERSION)
          std::string raw_version = FLUTTER_VERSION;
#else
          std::string raw_version;
#endif
          std::string version = raw_version;
          std::string build_number;
          const size_t plus_pos = raw_version.find('+');
          if (plus_pos != std::string::npos) {
            version = raw_version.substr(0, plus_pos);
            build_number = raw_version.substr(plus_pos + 1);
          }
#if defined(FLUTTER_VERSION_BUILD)
          if (build_number.empty()) {
            const int build_val = FLUTTER_VERSION_BUILD;
            if (build_val > 0) {
              build_number = std::to_string(build_val);
            }
          }
#endif
          flutter::EncodableMap info;
          info[flutter::EncodableValue("version")] =
              flutter::EncodableValue(version);
          info[flutter::EncodableValue("buildNumber")] =
              flutter::EncodableValue(build_number);
          info[flutter::EncodableValue("supportedAbis")] =
              flutter::EncodableValue(flutter::EncodableList{});
          result->Success(flutter::EncodableValue(info));
          return;
        }

        if (call.method_name() == "openUrl") {
          bool launched = false;
          if (args) {
            auto it = args->find(flutter::EncodableValue("url"));
            if (it != args->end()) {
              if (const auto* url = std::get_if<std::string>(&it->second)) {
                launched = OpenUrlUtf8(*url);
              }
            }
          }
          result->Success(flutter::EncodableValue(launched));
          return;
        }

        result->NotImplemented();
      });
}

void FlutterWindow::SetFullscreen(bool enabled) {
  HWND hwnd = GetHandle();
  if (!hwnd || is_fullscreen_ == enabled) {
    return;
  }

  if (enabled) {
    saved_style_ = ::GetWindowLong(hwnd, GWL_STYLE);
    saved_placement_.length = sizeof(WINDOWPLACEMENT);
    ::GetWindowPlacement(hwnd, &saved_placement_);
    MONITORINFO mi = {};
    mi.cbSize = sizeof(MONITORINFO);
    if (::GetMonitorInfo(::MonitorFromWindow(hwnd, MONITOR_DEFAULTTOPRIMARY),
                         &mi)) {
      ::SetWindowLong(hwnd, GWL_STYLE, saved_style_ & ~WS_OVERLAPPEDWINDOW);
      ::SetWindowPos(hwnd, HWND_TOP, mi.rcMonitor.left, mi.rcMonitor.top,
                     mi.rcMonitor.right - mi.rcMonitor.left,
                     mi.rcMonitor.bottom - mi.rcMonitor.top,
                     SWP_NOOWNERZORDER | SWP_FRAMECHANGED);
      is_fullscreen_ = true;
    }
  } else {
    ::SetWindowLong(hwnd, GWL_STYLE, saved_style_);
    ::SetWindowPlacement(hwnd, &saved_placement_);
    ::SetWindowPos(hwnd, nullptr, 0, 0, 0, 0,
                   SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER | SWP_NOOWNERZORDER |
                       SWP_FRAMECHANGED);
    is_fullscreen_ = false;
  }
}

void FlutterWindow::SetAlwaysOnTop(bool enabled) {
  HWND hwnd = GetHandle();
  if (!hwnd) {
    return;
  }
  ::SetWindowPos(hwnd, enabled ? HWND_TOPMOST : HWND_NOTOPMOST, 0, 0, 0, 0,
                 SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
}

void FlutterWindow::SetWindowTitleUtf8(const std::string& title_utf8) {
  HWND hwnd = GetHandle();
  if (!hwnd || title_utf8.empty()) {
    return;
  }
  int wide_len = ::MultiByteToWideChar(
      CP_UTF8, 0, title_utf8.c_str(), static_cast<int>(title_utf8.size()),
      nullptr, 0);
  if (wide_len <= 0) {
    return;
  }
  std::wstring wide_title(static_cast<size_t>(wide_len), L'\0');
  ::MultiByteToWideChar(CP_UTF8, 0, title_utf8.c_str(),
                        static_cast<int>(title_utf8.size()), wide_title.data(),
                        wide_len);
  ::SetWindowTextW(hwnd, wide_title.c_str());
}

bool FlutterWindow::OpenUrlUtf8(const std::string& url_utf8) {
  if (url_utf8.rfind("https://", 0) != 0 &&
      url_utf8.rfind("http://", 0) != 0) {
    return false;
  }
  int wide_len = ::MultiByteToWideChar(
      CP_UTF8, 0, url_utf8.c_str(), static_cast<int>(url_utf8.size()),
      nullptr, 0);
  if (wide_len <= 0) {
    return false;
  }
  std::wstring wide_url(static_cast<size_t>(wide_len), L'\0');
  ::MultiByteToWideChar(CP_UTF8, 0, url_utf8.c_str(),
                        static_cast<int>(url_utf8.size()), wide_url.data(),
                        wide_len);
  HINSTANCE res = ::ShellExecuteW(GetHandle(), L"open", wide_url.c_str(),
                                  nullptr, nullptr, SW_SHOWNORMAL);
  return reinterpret_cast<INT_PTR>(res) > 32;
}

void FlutterWindow::OnDestroy() {
  platform_channel_ = nullptr;
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
