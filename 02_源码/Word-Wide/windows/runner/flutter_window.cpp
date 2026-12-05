#include "flutter_window.h"

#include <optional>
#include <algorithm>

#include "flutter/generated_plugin_registrant.h"

namespace {
constexpr wchar_t kWindowSettings[] = L"Software\\EnglishVocab\\Window";
constexpr wchar_t kPlacementValue[] = L"Placement";

int RestorePlacement(HWND hwnd) {
  WINDOWPLACEMENT placement{};
  DWORD size = sizeof(placement);
  if (RegGetValueW(HKEY_CURRENT_USER, kWindowSettings, kPlacementValue,
                   RRF_RT_REG_BINARY, nullptr, &placement, &size) !=
          ERROR_SUCCESS ||
      size != sizeof(placement)) {
    return SW_SHOWNORMAL;
  }
  const RECT& rect = placement.rcNormalPosition;
  if (rect.right - rect.left < 480 || rect.bottom - rect.top < 320) {
    return SW_SHOWNORMAL;
  }
  placement.length = sizeof(placement);
  placement.flags = 0;
  placement.showCmd =
      placement.showCmd == SW_SHOWMAXIMIZED ? SW_SHOWMAXIMIZED : SW_SHOWNORMAL;
  MONITORINFO monitor{};
  monitor.cbSize = sizeof(monitor);
  if (GetMonitorInfo(MonitorFromRect(&placement.rcNormalPosition,
                                    MONITOR_DEFAULTTONEAREST), &monitor)) {
    RECT& bounds = placement.rcNormalPosition;
    const RECT& work = monitor.rcWork;
    const int width = (std::min)(bounds.right - bounds.left, work.right - work.left);
    const int height = (std::min)(bounds.bottom - bounds.top, work.bottom - work.top);
    // WINDOWPLACEMENT uses workspace coordinates for normal top-level windows.
    const LONG left = work.left - (work.left - monitor.rcMonitor.left);
    const LONG top = work.top - (work.top - monitor.rcMonitor.top);
    bounds.left = (std::max)(left, (std::min)(bounds.left, left + work.right - work.left - width));
    bounds.top = (std::max)(top, (std::min)(bounds.top, top + work.bottom - work.top - height));
    bounds.right = bounds.left + width;
    bounds.bottom = bounds.top + height;
  }
  // Resolve monitor, maximized bounds and DPI before creating the Flutter view.
  if (!SetWindowPlacement(hwnd, &placement)) return SW_SHOWNORMAL;
  ShowWindow(hwnd, SW_HIDE);
  return placement.showCmd;
}

void SavePlacement(HWND hwnd) {
  WINDOWPLACEMENT placement{};
  placement.length = sizeof(placement);
  if (!GetWindowPlacement(hwnd, &placement)) {
    return;
  }
  if (placement.showCmd == SW_SHOWMINIMIZED &&
      (placement.flags & WPF_RESTORETOMAXIMIZED)) {
    placement.showCmd = SW_SHOWMAXIMIZED;
  }
  HKEY key = nullptr;
  if (RegCreateKeyExW(HKEY_CURRENT_USER, kWindowSettings, 0, nullptr, 0,
                      KEY_SET_VALUE, nullptr, &key, nullptr) == ERROR_SUCCESS) {
    RegSetValueExW(key, kPlacementValue, 0, REG_BINARY,
                   reinterpret_cast<const BYTE*>(&placement),
                   sizeof(placement));
    RegCloseKey(key);
  }
}
}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project, bool persist_placement)
    : persist_placement_(persist_placement), project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  const int show = persist_placement_ ? RestorePlacement(GetHandle()) : SW_SHOWNORMAL;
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
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  flutter_controller_->engine()->SetNextFrameCallback([this, show]() {
    ShowWindow(GetHandle(), show);
    // Windows may override the first ShowWindow with the launcher's SW_HIDE.
    // The first rendered app frame should still reveal its intended window.
    if (!IsWindowVisible(GetHandle())) ShowWindow(GetHandle(), show);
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
  if (message == WM_CLOSE && persist_placement_) {
    SavePlacement(hwnd);
  }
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
      if (!flutter_controller_) break;
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
