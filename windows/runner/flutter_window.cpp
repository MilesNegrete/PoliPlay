#include "flutter_window.h"
#include "music_player.h"

#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>
#include <shellapi.h>
#include <shlobj.h>
#include <winrt/base.h>

#include <optional>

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
  RegisterMusicPlayer(flutter_controller_->engine()->messenger(), GetHandle());
  using Value = flutter::EncodableValue;
  flutter::MethodChannel<Value> library(
      flutter_controller_->engine()->messenger(), "poliplay/library",
      &flutter::StandardMethodCodec::GetInstance());
  library.SetMethodCallHandler(
      [](const flutter::MethodCall<Value>& call,
         std::unique_ptr<flutter::MethodResult<Value>> result) {
        const auto& method = call.method_name();
        if (method != "revealNote" && method != "openNotesFolder") {
          result->NotImplemented();
          return;
        }
        const auto* path = call.arguments()
                               ? std::get_if<std::string>(call.arguments())
                               : nullptr;
        if (!path || path->empty()) {
          result->Error("missing_path", "Missing notes path");
          return;
        }
        const auto target = winrt::to_hstring(*path);
        if (method == "openNotesFolder") {
          if (reinterpret_cast<INT_PTR>(ShellExecuteW(
                  nullptr, L"open", target.c_str(), nullptr, nullptr, SW_SHOW)) <= 32) {
            result->Error("folder_access", "Could not open notes folder");
            return;
          }
        } else {
          PIDLIST_ABSOLUTE item = nullptr;
          HRESULT hr = SHParseDisplayName(target.c_str(), nullptr, &item, 0, nullptr);
          if (SUCCEEDED(hr)) {
            // With zero children the shell selects the item in its parent.
            hr = SHOpenFolderAndSelectItems(item, 0, nullptr, 0);
            CoTaskMemFree(item);
          }
          if (FAILED(hr)) {
            result->Error("folder_access", "Could not select note in File Explorer");
            return;
          }
        }
        result->Success();
      });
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

void FlutterWindow::OnDestroy() {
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
    case kMusicEvent:
      if (flutter_controller_) {
        DispatchMusicEvent(flutter_controller_->engine()->messenger(), wparam);
      }
      return 0;
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
