#include "flutter_window.h"

#include <cmath>
#include <optional>

#include "flutter/generated_plugin_registrant.h"
#include "transparent_splash.h"

namespace {
constexpr UINT_PTR kFadeInTimerId = 4102;
constexpr UINT kFadeInIntervalMs = 16;
constexpr double kFadeInDurationSec = 0.22;
}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {
  QueryPerformanceFrequency(&fade_freq_);
}

FlutterWindow::~FlutterWindow() {}

void FlutterWindow::SetSplash(TransparentSplash* splash) {
  splash_ = splash;
}

void FlutterWindow::ShowWithFade() {
  HWND hwnd = GetHandle();
  if (!hwnd) return;

  LONG_PTR ex_style = GetWindowLongPtrW(hwnd, GWL_EXSTYLE);
  SetWindowLongPtrW(hwnd, GWL_EXSTYLE, ex_style | WS_EX_LAYERED);
  SetLayeredWindowAttributes(hwnd, 0, 0, LWA_ALPHA);

  Show();
  SetForegroundWindow(hwnd);

  QueryPerformanceCounter(&fade_start_ticks_);
  fade_in_active_ = true;
  SetTimer(hwnd, kFadeInTimerId, kFadeInIntervalMs, nullptr);
}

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
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    if (splash_ != nullptr) {
      splash_->NotifyAppReady();
    } else {
      this->Show();
    }
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  if (fade_in_active_ && GetHandle()) {
    KillTimer(GetHandle(), kFadeInTimerId);
    fade_in_active_ = false;
  }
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
    case WM_TIMER:
      if (wparam == kFadeInTimerId && fade_in_active_) {
        LARGE_INTEGER now{};
        QueryPerformanceCounter(&now);
        double elapsed =
            static_cast<double>(now.QuadPart - fade_start_ticks_.QuadPart) /
            static_cast<double>(fade_freq_.QuadPart);
        double t = elapsed / kFadeInDurationSec;
        if (t >= 1.0) {
          KillTimer(hwnd, kFadeInTimerId);
          fade_in_active_ = false;
          SetLayeredWindowAttributes(hwnd, 0, 255, LWA_ALPHA);
          LONG_PTR ex_style = GetWindowLongPtrW(hwnd, GWL_EXSTYLE);
          SetWindowLongPtrW(hwnd, GWL_EXSTYLE, ex_style & ~WS_EX_LAYERED);
          RedrawWindow(hwnd, nullptr, nullptr,
                       RDW_ERASE | RDW_INVALIDATE | RDW_FRAME |
                           RDW_ALLCHILDREN);
        } else {
          double inv = 1.0 - (t < 0.0 ? 0.0 : t);
          double eased = 1.0 - inv * inv * inv;
          BYTE alpha = static_cast<BYTE>(std::round(eased * 255.0));
          SetLayeredWindowAttributes(hwnd, 0, alpha, LWA_ALPHA);
        }
        return 0;
      }
      break;
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
