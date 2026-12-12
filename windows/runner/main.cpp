#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>
#include <gdiplus.h>

#include "flutter_window.h"
#include "transparent_splash.h"
#include "utils.h"

namespace {

Win32Window::Point CenteredLogicalOrigin(unsigned int logical_width,
                                         unsigned int logical_height) {
  POINT zero{0, 0};
  HMONITOR monitor = MonitorFromPoint(zero, MONITOR_DEFAULTTOPRIMARY);
  MONITORINFO mi{};
  mi.cbSize = sizeof(mi);
  RECT work{0, 0, GetSystemMetrics(SM_CXSCREEN), GetSystemMetrics(SM_CYSCREEN)};
  if (GetMonitorInfo(monitor, &mi)) {
    work = mi.rcWork;
  }
  HDC screen_dc = GetDC(nullptr);
  int dpi = screen_dc ? GetDeviceCaps(screen_dc, LOGPIXELSX) : 96;
  if (screen_dc) ReleaseDC(nullptr, screen_dc);
  double scale = dpi > 0 ? static_cast<double>(dpi) / 96.0 : 1.0;

  int work_w_logical = static_cast<int>((work.right - work.left) / scale);
  int work_h_logical = static_cast<int>((work.bottom - work.top) / scale);
  int left_logical = static_cast<int>(work.left / scale);
  int top_logical = static_cast<int>(work.top / scale);

  int x = left_logical + (work_w_logical - static_cast<int>(logical_width)) / 2;
  int y = top_logical + (work_h_logical - static_cast<int>(logical_height)) / 2;
  if (x < 0) x = 0;
  if (y < 0) y = 0;
  return Win32Window::Point(static_cast<unsigned int>(x),
                            static_cast<unsigned int>(y));
}

}  // namespace

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  ULONG_PTR gdiplus_token = 0;
  Gdiplus::GdiplusStartupInput gdiplus_input;
  const bool gdiplus_ok =
      Gdiplus::GdiplusStartup(&gdiplus_token, &gdiplus_input, nullptr) ==
      Gdiplus::Ok;

  flutter::DartProject project(L"data");

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  if (gdiplus_ok && command_line_arguments.size() >= 2 &&
      command_line_arguments[0] == "--preview-splash-dir") {
    const std::string& raw = command_line_arguments[1];
    int len = ::MultiByteToWideChar(CP_UTF8, 0, raw.c_str(), -1, nullptr, 0);
    std::wstring out_dir(len > 0 ? len - 1 : 0, L'\0');
    if (len > 1) {
      ::MultiByteToWideChar(CP_UTF8, 0, raw.c_str(), -1, out_dir.data(), len);
    }
    bool ok = TransparentSplash::ExportPreviewFrames(out_dir);
    Gdiplus::GdiplusShutdown(gdiplus_token);
    ::CoUninitialize();
    return ok ? EXIT_SUCCESS : EXIT_FAILURE;
  }

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  TransparentSplash splash;
  if (gdiplus_ok) {
    splash.Start([&window]() { window.ShowWithFade(); });
    window.SetSplash(&splash);
  }

  Win32Window::Size size(1280, 800);
  Win32Window::Point origin = CenteredLogicalOrigin(size.width, size.height);
  if (!window.Create(L"K\u0131stas", origin, size)) {
    splash.Destroy();
    if (gdiplus_ok) {
      Gdiplus::GdiplusShutdown(gdiplus_token);
    }
    ::CoUninitialize();
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  splash.Destroy();
  if (gdiplus_ok) {
    Gdiplus::GdiplusShutdown(gdiplus_token);
  }
  ::CoUninitialize();
  return EXIT_SUCCESS;
}
