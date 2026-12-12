#include "transparent_splash.h"

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <gdiplus.h>

namespace {

constexpr const wchar_t kSplashClassName[] = L"KISTAS_TRANSPARENT_SPLASH_WND";
constexpr UINT_PTR kAnimTimerId = 4101;
constexpr UINT kAnimIntervalMs = 16;  // ~60 FPS

constexpr double kMinDisplaySeconds = 1.15;
constexpr double kMaxWaitSeconds = 3.20;
constexpr double kExitDurationSeconds = 0.24;

constexpr int kLogicalWidth = 480;
constexpr int kLogicalHeight = 272;

double Clamp01(double v) {
  return v < 0.0 ? 0.0 : (v > 1.0 ? 1.0 : v);
}

double EaseOutCubic(double t) {
  t = Clamp01(t);
  double inv = 1.0 - t;
  return 1.0 - inv * inv * inv;
}

double EaseInOutCubic(double t) {
  t = Clamp01(t);
  return t < 0.5 ? 4.0 * t * t * t
                 : 1.0 - std::pow(-2.0 * t + 2.0, 3.0) / 2.0;
}

double EaseOutBack(double t) {
  t = Clamp01(t);
  constexpr double c1 = 1.25;
  constexpr double c3 = c1 + 1.0;
  double x = t - 1.0;
  return 1.0 + c3 * x * x * x + c1 * x * x;
}

void AddRoundedRectPath(Gdiplus::GraphicsPath& path, Gdiplus::REAL x,
                        Gdiplus::REAL y, Gdiplus::REAL w, Gdiplus::REAL h,
                        Gdiplus::REAL r) {
  Gdiplus::REAL d = r * 2.0f;
  if (d > w) d = w;
  if (d > h) d = h;
  path.AddArc(x, y, d, d, 180.0f, 90.0f);
  path.AddArc(x + w - d, y, d, d, 270.0f, 90.0f);
  path.AddArc(x + w - d, y + h - d, d, d, 0.0f, 90.0f);
  path.AddArc(x, y + h - d, d, d, 90.0f, 90.0f);
  path.CloseFigure();
}

Gdiplus::Color MakeColor(double alpha_factor, uint8_t a, uint8_t r, uint8_t g,
                         uint8_t b) {
  int scaled_a = static_cast<int>(std::round(static_cast<double>(a) *
                                             Clamp01(alpha_factor)));
  if (scaled_a < 0) scaled_a = 0;
  if (scaled_a > 255) scaled_a = 255;
  return Gdiplus::Color(static_cast<BYTE>(scaled_a), r, g, b);
}

double GetPrimaryMonitorScale(RECT& work_area) {
  POINT zero{0, 0};
  HMONITOR monitor = MonitorFromPoint(zero, MONITOR_DEFAULTTOPRIMARY);
  MONITORINFO mi{};
  mi.cbSize = sizeof(mi);
  if (GetMonitorInfo(monitor, &mi)) {
    work_area = mi.rcWork;
  } else {
    work_area = {0, 0, GetSystemMetrics(SM_CXSCREEN),
                 GetSystemMetrics(SM_CYSCREEN)};
  }

  HDC screen_dc = GetDC(nullptr);
  int dpi = screen_dc ? GetDeviceCaps(screen_dc, LOGPIXELSX) : 96;
  if (screen_dc) ReleaseDC(nullptr, screen_dc);
  return dpi > 0 ? static_cast<double>(dpi) / 96.0 : 1.0;
}

}  // namespace

TransparentSplash::TransparentSplash() {
  QueryPerformanceFrequency(&freq_);
}

TransparentSplash::~TransparentSplash() {
  Destroy();
}

bool TransparentSplash::DetectSystemDarkMode() {
  DWORD light_mode = 1;
  DWORD size = sizeof(light_mode);
  LSTATUS status = RegGetValueW(
      HKEY_CURRENT_USER,
      L"Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize",
      L"AppsUseLightTheme", RRF_RT_REG_DWORD, nullptr, &light_mode, &size);
  if (status == ERROR_SUCCESS) {
    return light_mode == 0;
  }
  return false;
}

bool TransparentSplash::Start(std::function<void()> on_handoff) {
  Destroy();

  on_handoff_ = std::move(on_handoff);
  is_dark_ = DetectSystemDarkMode();

  HINSTANCE instance = GetModuleHandle(nullptr);
  WNDCLASSEXW wc{};
  wc.cbSize = sizeof(wc);
  wc.lpfnWndProc = TransparentSplash::WndProc;
  wc.hInstance = instance;
  wc.hCursor = LoadCursor(nullptr, IDC_ARROW);
  wc.lpszClassName = kSplashClassName;
  RegisterClassExW(&wc);

  RECT work_area{};
  scale_ = GetPrimaryMonitorScale(work_area);
  width_px_ = static_cast<int>(std::round(kLogicalWidth * scale_));
  height_px_ = static_cast<int>(std::round(kLogicalHeight * scale_));
  origin_x_ =
      work_area.left + ((work_area.right - work_area.left) - width_px_) / 2;
  origin_y_ =
      work_area.top + ((work_area.bottom - work_area.top) - height_px_) / 2;

  DWORD ex_style =
      WS_EX_LAYERED | WS_EX_TOOLWINDOW | WS_EX_TOPMOST | WS_EX_NOACTIVATE;
  hwnd_ = CreateWindowExW(ex_style, kSplashClassName, L"", WS_POPUP, origin_x_,
                          origin_y_, width_px_, height_px_, nullptr, nullptr,
                          instance, this);
  if (!hwnd_) {
    return false;
  }

  EnsureSurface();
  RenderFrame(0.0, 0.0);
  ShowWindow(hwnd_, SW_SHOWNOACTIVATE);

  timer_started_ = false;
  app_ready_ = false;
  exiting_ = false;
  handoff_called_ = false;
  SetTimer(hwnd_, kAnimTimerId, kAnimIntervalMs, nullptr);
  return true;
}

void TransparentSplash::NotifyAppReady() {
  app_ready_ = true;
}

void TransparentSplash::Destroy() {
  if (hwnd_) {
    KillTimer(hwnd_, kAnimTimerId);
    HWND handle = hwnd_;
    hwnd_ = nullptr;
    DestroyWindow(handle);
  }
  ReleaseSurface();
}

void TransparentSplash::EnsureSurface() {
  if (mem_dc_ && dib_bitmap_) return;

  HDC screen_dc = GetDC(nullptr);
  mem_dc_ = CreateCompatibleDC(screen_dc);

  BITMAPINFO bmi{};
  bmi.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
  bmi.bmiHeader.biWidth = width_px_;
  bmi.bmiHeader.biHeight = -height_px_;  // Top-down 32-bit BGRA
  bmi.bmiHeader.biPlanes = 1;
  bmi.bmiHeader.biBitCount = 32;
  bmi.bmiHeader.biCompression = BI_RGB;

  dib_bitmap_ = CreateDIBSection(screen_dc, &bmi, DIB_RGB_COLORS, &dib_bits_,
                                 nullptr, 0);
  if (dib_bitmap_) {
    old_bitmap_ = static_cast<HBITMAP>(SelectObject(mem_dc_, dib_bitmap_));
  }
  if (screen_dc) ReleaseDC(nullptr, screen_dc);
}

void TransparentSplash::ReleaseSurface() {
  if (mem_dc_) {
    if (old_bitmap_) {
      SelectObject(mem_dc_, old_bitmap_);
      old_bitmap_ = nullptr;
    }
    DeleteDC(mem_dc_);
    mem_dc_ = nullptr;
  }
  if (dib_bitmap_) {
    DeleteObject(dib_bitmap_);
    dib_bitmap_ = nullptr;
    dib_bits_ = nullptr;
  }
}

// static
LRESULT CALLBACK TransparentSplash::WndProc(HWND hwnd, UINT message,
                                            WPARAM wparam,
                                            LPARAM lparam) noexcept {
  if (message == WM_NCCREATE) {
    auto* cs = reinterpret_cast<CREATESTRUCTW*>(lparam);
    SetWindowLongPtrW(hwnd, GWLP_USERDATA,
                      reinterpret_cast<LONG_PTR>(cs->lpCreateParams));
    return TRUE;
  }
  auto* self = reinterpret_cast<TransparentSplash*>(
      GetWindowLongPtrW(hwnd, GWLP_USERDATA));
  if (self) {
    return self->HandleMessage(message, wparam, lparam);
  }
  return DefWindowProcW(hwnd, message, wparam, lparam);
}

LRESULT TransparentSplash::HandleMessage(UINT message, WPARAM wparam,
                                         LPARAM lparam) noexcept {
  switch (message) {
    case WM_TIMER:
      if (wparam == kAnimTimerId) {
        OnTick();
        return 0;
      }
      break;
    case WM_NCHITTEST:
      return HTTRANSPARENT;
    case WM_DESTROY:
      KillTimer(hwnd_, kAnimTimerId);
      hwnd_ = nullptr;
      return 0;
  }
  return DefWindowProcW(hwnd_, message, wparam, lparam);
}

void TransparentSplash::OnTick() {
  if (!hwnd_) return;

  LARGE_INTEGER now{};
  QueryPerformanceCounter(&now);
  if (!timer_started_) {
    start_ticks_ = now;
    timer_started_ = true;
  }

  double elapsed = static_cast<double>(now.QuadPart - start_ticks_.QuadPart) /
                   static_cast<double>(freq_.QuadPart);

  if (!exiting_) {
    bool min_elapsed = elapsed >= kMinDisplaySeconds;
    bool timed_out = elapsed >= kMaxWaitSeconds;
    if ((app_ready_ && min_elapsed) || timed_out) {
      exiting_ = true;
      exit_start_ticks_ = now;
      if (!handoff_called_ && on_handoff_) {
        handoff_called_ = true;
        on_handoff_();
      }
    }
    RenderFrame(elapsed, 0.0);
    return;
  }

  double exit_elapsed =
      static_cast<double>(now.QuadPart - exit_start_ticks_.QuadPart) /
      static_cast<double>(freq_.QuadPart);
  double exit_t = Clamp01(exit_elapsed / kExitDurationSeconds);
  RenderFrame(elapsed, exit_t);

  if (exit_t >= 1.0) {
    Destroy();
  }
}

void TransparentSplash::RenderFrame(double intro_sec, double exit_t) {
  if (!hwnd_ || !mem_dc_ || !dib_bits_) return;

  // Clear entire 32-bit ARGB buffer to 100% transparent.
  std::memset(dib_bits_, 0,
              static_cast<size_t>(width_px_) * static_cast<size_t>(height_px_) *
                  4);

  const double enter_t = EaseOutCubic(intro_sec / 0.36);
  const double exit_eased = EaseOutCubic(exit_t);
  const double master_alpha = enter_t * (1.0 - exit_eased);
  if (master_alpha <= 0.002) {
    POINT pt_src{0, 0};
    POINT pt_dst{origin_x_, origin_y_};
    SIZE wnd_size{width_px_, height_px_};
    BLENDFUNCTION bf{AC_SRC_OVER, 0, 0, AC_SRC_ALPHA};
    UpdateLayeredWindow(hwnd_, nullptr, &pt_dst, &wnd_size, mem_dc_, &pt_src, 0,
                        &bf, ULW_ALPHA);
    return;
  }

  Gdiplus::Bitmap surface(width_px_, height_px_, width_px_ * 4,
                          PixelFormat32bppPARGB,
                          static_cast<BYTE*>(dib_bits_));
  Gdiplus::Graphics g(&surface);
  g.SetSmoothingMode(Gdiplus::SmoothingModeHighQuality);
  g.SetTextRenderingHint(Gdiplus::TextRenderingHintAntiAliasGridFit);
  g.SetPixelOffsetMode(Gdiplus::PixelOffsetModeHighQuality);
  g.ScaleTransform(static_cast<Gdiplus::REAL>(scale_),
                   static_cast<Gdiplus::REAL>(scale_));

  // Subtle floating lift on entrance and gentle expand-dissolve on exit.
  const double y_offset = (1.0 - enter_t) * 14.0 - exit_eased * 6.0;
  const double card_scale =
      (0.95 + 0.05 * enter_t) * (1.0 + 0.025 * exit_eased);

  const Gdiplus::REAL cx = kLogicalWidth * 0.5f;
  const Gdiplus::REAL cy = kLogicalHeight * 0.5f;
  g.TranslateTransform(cx, cy + static_cast<Gdiplus::REAL>(y_offset));
  g.ScaleTransform(static_cast<Gdiplus::REAL>(card_scale),
                   static_cast<Gdiplus::REAL>(card_scale));
  g.TranslateTransform(-cx, -cy);

  // Floating translucent "Atölye Kâğıdı" card bounds inside transparent margin.
  constexpr Gdiplus::REAL card_w = 368.0f;
  constexpr Gdiplus::REAL card_h = 168.0f;
  const Gdiplus::REAL card_x = (kLogicalWidth - card_w) * 0.5f;
  const Gdiplus::REAL card_y = (kLogicalHeight - card_h) * 0.5f;
  constexpr Gdiplus::REAL card_r = 24.0f;

  // 1. Multi-layer feathered ambient drop shadow (pure per-pixel alpha).
  for (int i = 5; i >= 1; --i) {
    Gdiplus::REAL spread = static_cast<Gdiplus::REAL>(i) * 4.5f;
    Gdiplus::REAL dy = static_cast<Gdiplus::REAL>(i) * 2.2f + 2.0f;
    uint8_t base_a = is_dark_ ? static_cast<uint8_t>(22 - i * 3)
                              : static_cast<uint8_t>(14 - i * 2);
    Gdiplus::GraphicsPath shadow_path;
    AddRoundedRectPath(shadow_path, card_x - spread * 0.55f,
                       card_y - spread * 0.25f + dy, card_w + spread * 1.1f,
                       card_h + spread * 0.85f, card_r + spread * 0.45f);
    Gdiplus::SolidBrush shadow_brush(MakeColor(master_alpha, base_a, 14, 12, 9));
    g.FillPath(&shadow_brush, &shadow_path);
  }

  // 2. Translucent frosted paper / obsidian body.
  Gdiplus::GraphicsPath card_path;
  AddRoundedRectPath(card_path, card_x, card_y, card_w, card_h, card_r);

  if (is_dark_) {
    Gdiplus::LinearGradientBrush card_fill(
        Gdiplus::PointF(card_x, card_y),
        Gdiplus::PointF(card_x, card_y + card_h),
        MakeColor(master_alpha, 232, 31, 29, 25),
        MakeColor(master_alpha, 224, 21, 19, 16));
    g.FillPath(&card_fill, &card_path);
  } else {
    Gdiplus::LinearGradientBrush card_fill(
        Gdiplus::PointF(card_x, card_y),
        Gdiplus::PointF(card_x, card_y + card_h),
        MakeColor(master_alpha, 236, 252, 250, 245),
        MakeColor(master_alpha, 228, 244, 239, 230));
    g.FillPath(&card_fill, &card_path);
  }

  // Subtle top specular hairline highlight.
  Gdiplus::GraphicsPath inner_path;
  AddRoundedRectPath(inner_path, card_x + 1.0f, card_y + 1.0f, card_w - 2.0f,
                     card_h - 2.0f, card_r - 1.0f);
  Gdiplus::Pen inner_sheen(
      is_dark_ ? MakeColor(master_alpha, 26, 255, 250, 240)
               : MakeColor(master_alpha, 175, 255, 255, 255),
      1.0f);
  g.DrawPath(&inner_sheen, &inner_path);

  // Outer 1px hairline border.
  Gdiplus::Pen border_pen(
      is_dark_ ? MakeColor(master_alpha, 215, 58, 53, 45)
               : MakeColor(master_alpha, 210, 218, 210, 196),
      1.0f);
  g.DrawPath(&border_pen, &card_path);

  // 3. Emblem badge (animated drafting ruler / caliper scale).
  const double badge_t = EaseOutBack((intro_sec - 0.06) / 0.38);
  const double badge_alpha = master_alpha * Clamp01((intro_sec - 0.04) / 0.24);
  constexpr Gdiplus::REAL badge_size = 54.0f;
  const Gdiplus::REAL badge_x = card_x + 34.0f;
  const Gdiplus::REAL badge_y = card_y + 42.0f;

  Gdiplus::GraphicsState badge_state = g.Save();
  {
    const Gdiplus::REAL bcx = badge_x + badge_size * 0.5f;
    const Gdiplus::REAL bcy = badge_y + badge_size * 0.5f;
    const Gdiplus::REAL bscale =
        static_cast<Gdiplus::REAL>(0.84 + 0.16 * badge_t);
    g.TranslateTransform(bcx, bcy);
    g.ScaleTransform(bscale, bscale);
    g.TranslateTransform(-bcx, -bcy);

    Gdiplus::GraphicsPath badge_path;
    AddRoundedRectPath(badge_path, badge_x, badge_y, badge_size, badge_size,
                       15.0f);
    Gdiplus::SolidBrush badge_bg(
        is_dark_ ? MakeColor(badge_alpha, 245, 25, 56, 48)
                 : MakeColor(badge_alpha, 248, 14, 98, 81));
    g.FillPath(&badge_bg, &badge_path);

    if (is_dark_) {
      Gdiplus::Pen badge_border(MakeColor(badge_alpha, 160, 66, 184, 160),
                                1.1f);
      g.DrawPath(&badge_border, &badge_path);
    }

    // Minimalist horizontal ruler bar with 5 animated scale ticks.
    const Gdiplus::Color ink =
        is_dark_ ? MakeColor(badge_alpha, 255, 66, 184, 160)
                 : MakeColor(badge_alpha, 255, 246, 243, 236);
    Gdiplus::Pen ruler_pen(ink, 2.0f);
    ruler_pen.SetStartCap(Gdiplus::LineCapRound);
    ruler_pen.SetEndCap(Gdiplus::LineCapRound);

    const double bar_p = EaseOutCubic((intro_sec - 0.14) / 0.34);
    const Gdiplus::REAL rx0 = badge_x + 12.0f;
    const Gdiplus::REAL rx1 = rx0 + static_cast<Gdiplus::REAL>(30.0 * bar_p);
    const Gdiplus::REAL ry = badge_y + 33.0f;
    if (bar_p > 0.02) {
      g.DrawLine(&ruler_pen, rx0, ry, rx1, ry);
    }

    // 5 vertical architect graduation marks drawing sequentially.
    const float tick_heights[5] = {12.0f, 7.5f, 15.0f, 7.5f, 12.0f};
    for (int i = 0; i < 5; ++i) {
      double tp = EaseOutCubic((intro_sec - (0.20 + i * 0.055)) / 0.22);
      if (tp <= 0.01) continue;
      Gdiplus::REAL tx = badge_x + 13.0f + i * 7.0f;
      Gdiplus::REAL th = static_cast<Gdiplus::REAL>(tick_heights[i] * tp);
      g.DrawLine(&ruler_pen, tx, ry, tx, ry - th);
    }
  }
  g.Restore(badge_state);

  // 4. Editorial "Kıstas" serif wordmark + calm subtitle.
  const double text_t = EaseOutCubic((intro_sec - 0.14) / 0.38);
  const double text_alpha = master_alpha * text_t;
  const Gdiplus::REAL text_x = badge_x + badge_size + 20.0f;
  const Gdiplus::REAL text_y =
      badge_y + 2.0f + static_cast<Gdiplus::REAL>((1.0 - text_t) * 6.0);

  Gdiplus::FontFamily serif_family(L"Georgia");
  Gdiplus::Font title_font(&serif_family, 28.0f, Gdiplus::FontStyleRegular,
                           Gdiplus::UnitPixel);
  Gdiplus::SolidBrush title_brush(
      is_dark_ ? MakeColor(text_alpha, 255, 243, 239, 230)
               : MakeColor(text_alpha, 255, 26, 25, 22));
  Gdiplus::StringFormat left_fmt;
  left_fmt.SetAlignment(Gdiplus::StringAlignmentNear);
  left_fmt.SetLineAlignment(Gdiplus::StringAlignmentNear);
  g.DrawString(L"K\u0131stas", -1, &title_font,
               Gdiplus::PointF(text_x, text_y), &left_fmt, &title_brush);

  const double sub_t = EaseOutCubic((intro_sec - 0.28) / 0.36);
  const double sub_alpha = master_alpha * sub_t;
  Gdiplus::FontFamily ui_family(L"Segoe UI");
  Gdiplus::Font sub_font(&ui_family, 12.5f, Gdiplus::FontStyleRegular,
                         Gdiplus::UnitPixel);
  Gdiplus::SolidBrush sub_brush(
      is_dark_ ? MakeColor(sub_alpha, 235, 169, 162, 150)
               : MakeColor(sub_alpha, 235, 93, 89, 82));
  g.DrawString(L"\u00C7al\u0131\u015Fma Masas\u0131 \u00B7 Yerel Senkron", -1,
               &sub_font,
               Gdiplus::PointF(
                   text_x + 2.0f,
                   text_y + 34.0f +
                       static_cast<Gdiplus::REAL>((1.0 - sub_t) * 4.0)),
               &left_fmt, &sub_brush);

  // 5. Hairline measuring-scale ink progress rule along lower third.
  const Gdiplus::REAL track_x = card_x + 34.0f;
  const Gdiplus::REAL track_w = card_w - 68.0f;
  const Gdiplus::REAL track_y = card_y + card_h - 32.0f;

  // Base hairline track.
  Gdiplus::Pen track_pen(
      is_dark_ ? MakeColor(master_alpha, 165, 54, 49, 42)
               : MakeColor(master_alpha, 175, 223, 216, 203),
      2.0f);
  track_pen.SetStartCap(Gdiplus::LineCapRound);
  track_pen.SetEndCap(Gdiplus::LineCapRound);
  g.DrawLine(&track_pen, track_x, track_y, track_x + track_w, track_y);

  // Smooth ink fill progress (sweeps smoothly to 100% by handoff).
  const double raw_prog =
      app_ready_
          ? Clamp01((intro_sec - 0.18) / (kMinDisplaySeconds - 0.22))
          : Clamp01((intro_sec - 0.18) / 1.45) * 0.86;
  const double prog = EaseInOutCubic(raw_prog);

  if (prog > 0.005) {
    const Gdiplus::REAL fill_w =
        static_cast<Gdiplus::REAL>(track_w * prog);
    Gdiplus::Pen ink_pen(
        is_dark_ ? MakeColor(master_alpha, 255, 66, 184, 160)
                 : MakeColor(master_alpha, 255, 14, 98, 81),
        2.4f);
    ink_pen.SetStartCap(Gdiplus::LineCapRound);
    ink_pen.SetEndCap(Gdiplus::LineCapRound);
    g.DrawLine(&ink_pen, track_x, track_y, track_x + fill_w, track_y);

    // Tiny subtle glow dot at ink tip.
    Gdiplus::SolidBrush tip_glow(
        is_dark_ ? MakeColor(master_alpha, 95, 66, 184, 160)
                 : MakeColor(master_alpha, 70, 14, 98, 81));
    g.FillEllipse(&tip_glow, track_x + fill_w - 5.0f, track_y - 5.0f, 10.0f,
                  10.0f);
  }

  // Subtle calibration ticks above track that light up as ink passes.
  constexpr int kTickCount = 13;
  for (int i = 0; i < kTickCount; ++i) {
    double frac = static_cast<double>(i) / static_cast<double>(kTickCount - 1);
    bool lit = frac <= prog + 0.01;
    Gdiplus::REAL tx = track_x + static_cast<Gdiplus::REAL>(track_w * frac);
    Gdiplus::REAL th = (i % 4 == 0) ? 5.5f : 3.0f;
    Gdiplus::Pen tick_pen(
        lit ? (is_dark_ ? MakeColor(master_alpha, 220, 66, 184, 160)
                        : MakeColor(master_alpha, 210, 14, 98, 81))
            : (is_dark_ ? MakeColor(master_alpha, 95, 78, 72, 62)
                        : MakeColor(master_alpha, 115, 200, 192, 178)),
        1.0f);
    g.DrawLine(&tick_pen, tx, track_y - 5.0f, tx, track_y - 5.0f - th);
  }

  // Push premultiplied ARGB surface directly to DWM via UpdateLayeredWindow.
  POINT pt_src{0, 0};
  POINT pt_dst{origin_x_, origin_y_};
  SIZE wnd_size{width_px_, height_px_};
  BLENDFUNCTION bf{};
  bf.BlendOp = AC_SRC_OVER;
  bf.BlendFlags = 0;
  bf.SourceConstantAlpha = 255;
  bf.AlphaFormat = AC_SRC_ALPHA;
  UpdateLayeredWindow(hwnd_, nullptr, &pt_dst, &wnd_size, mem_dc_, &pt_src, 0,
                      &bf, ULW_ALPHA);
}
