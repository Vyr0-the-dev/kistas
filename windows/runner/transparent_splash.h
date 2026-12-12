#ifndef RUNNER_TRANSPARENT_SPLASH_H_
#define RUNNER_TRANSPARENT_SPLASH_H_

#include <windows.h>

#include <functional>
#include <string>

class TransparentSplash {
 public:
  TransparentSplash();
  ~TransparentSplash();

  TransparentSplash(const TransparentSplash&) = delete;
  TransparentSplash& operator=(const TransparentSplash&) = delete;

  // Starts the boxless per-pixel alpha floating splash centered on the primary
  // monitor. |on_handoff| is invoked once right as the splash starts dissolving
  // into the main window.
  bool Start(std::function<void()> on_handoff);

  // Signals that the Flutter main window has painted its first frame.
  void NotifyAppReady();

  // Immediately tears down the splash window if still alive.
  void Destroy();

  // Renders sample animation frames over simulated dark/light wallpapers to
  // PNG files in |output_dir| for visual QA verification.
  static bool ExportPreviewFrames(const std::wstring& output_dir);

 private:
  static LRESULT CALLBACK WndProc(HWND hwnd, UINT message, WPARAM wparam,
                                  LPARAM lparam) noexcept;
  LRESULT HandleMessage(UINT message, WPARAM wparam, LPARAM lparam) noexcept;

  void EnsureSurface();
  void ReleaseSurface();
  void OnTick();
  void RenderFrame(double intro_sec, double exit_t);

  static void DrawScene(void* argb_bits, int width_px, int height_px,
                        double scale, bool is_dark, double intro_sec,
                        double exit_t);
  static bool DetectSystemDarkMode();

  HWND scrim_hwnd_ = nullptr;
  HWND hwnd_ = nullptr;
  HDC mem_dc_ = nullptr;
  HBITMAP dib_bitmap_ = nullptr;
  HBITMAP old_bitmap_ = nullptr;
  void* dib_bits_ = nullptr;

  int width_px_ = 0;
  int height_px_ = 0;
  int origin_x_ = 0;
  int origin_y_ = 0;
  RECT monitor_rect_{};
  double scale_ = 1.0;
  bool is_dark_ = false;

  LARGE_INTEGER freq_{};
  LARGE_INTEGER start_ticks_{};
  LARGE_INTEGER exit_start_ticks_{};
  bool timer_started_ = false;
  bool app_ready_ = false;
  bool exiting_ = false;
  bool handoff_called_ = false;

  std::function<void()> on_handoff_;
};

#endif  // RUNNER_TRANSPARENT_SPLASH_H_
