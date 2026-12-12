#include "transparent_splash.h"

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <vector>
#include <gdiplus.h>

namespace {

constexpr const wchar_t kSplashClassName[] = L"KISTAS_TRANSPARENT_SPLASH_WND";
constexpr const wchar_t kScrimClassName[] = L"KISTAS_SPLASH_SCRIM_WND";
constexpr UINT_PTR kAnimTimerId = 4101;
constexpr UINT kAnimIntervalMs = 16;  // ~60 FPS
constexpr BYTE kScrimPeakAlpha = 168;  // ~66% smooth cinema vignette over folders

constexpr double kMinDisplaySeconds = 1.52;
constexpr double kMaxWaitSeconds = 3.50;
constexpr double kExitDurationSeconds = 0.28;

// Generous completely transparent canvas so ambient glow and soft drop shadows
// never clip against any window edge. ZERO background box is ever drawn.
constexpr int kLogicalWidth = 660;
constexpr int kLogicalHeight = 320;

// Exact SVG bounding metrics from assets/images/KISTAS.svg (viewBox 0..375).
constexpr float kLogoOriginX = 22.80f;
constexpr float kLogoWidth = 325.20f;
constexpr float kLogoCenterX = kLogoOriginX + kLogoWidth * 0.5f;  // 185.40
constexpr float kLogoCenterY = 186.80f;
constexpr float kLogoScale = 1.30f;

double Clamp01(double v) {
  return v < 0.0 ? 0.0 : (v > 1.0 ? 1.0 : v);
}

double EaseOutCubic(double t) {
  t = Clamp01(t);
  double inv = 1.0 - t;
  return 1.0 - inv * inv * inv;
}

double EaseOutQuint(double t) {
  t = Clamp01(t);
  double inv = 1.0 - t;
  return 1.0 - inv * inv * inv * inv * inv;
}

double EaseInOutCubic(double t) {
  t = Clamp01(t);
  return t < 0.5 ? 4.0 * t * t * t
                 : 1.0 - std::pow(-2.0 * t + 2.0, 3.0) / 2.0;
}

double EaseOutBack(double t) {
  t = Clamp01(t);
  constexpr double c1 = 1.38;
  constexpr double c3 = c1 + 1.0;
  double x = t - 1.0;
  return 1.0 + c3 * x * x * x + c1 * x * x;
}

Gdiplus::Color MakeColor(double alpha_factor, uint8_t a, uint8_t r, uint8_t g,
                         uint8_t b) {
  int scaled_a = static_cast<int>(
      std::round(static_cast<double>(a) * Clamp01(alpha_factor)));
  if (scaled_a < 0) scaled_a = 0;
  if (scaled_a > 255) scaled_a = 255;
  return Gdiplus::Color(static_cast<BYTE>(scaled_a), r, g, b);
}

LRESULT CALLBACK ScrimWndProc(HWND hwnd, UINT message, WPARAM wparam,
                              LPARAM lparam) noexcept {
  switch (message) {
    case WM_NCHITTEST:
      return HTTRANSPARENT;
    case WM_PAINT: {
      PAINTSTRUCT ps{};
      HDC hdc = BeginPaint(hwnd, &ps);
      RECT rc{};
      GetClientRect(hwnd, &rc);
      const int w = rc.right - rc.left;
      const int h = rc.bottom - rc.top;
      if (w > 0 && h > 0) {
        Gdiplus::Graphics g(hdc);
        g.SetSmoothingMode(Gdiplus::SmoothingModeHighQuality);
        Gdiplus::SolidBrush base_brush(Gdiplus::Color(255, 11, 14, 15));
        g.FillRectangle(&base_brush, 0, 0, w, h);

        Gdiplus::GraphicsPath radial_path;
        radial_path.AddEllipse(-w * 0.25f, -h * 0.25f, w * 1.5f, h * 1.5f);
        Gdiplus::PathGradientBrush spotlight(&radial_path);
        spotlight.SetCenterPoint(Gdiplus::PointF(w * 0.5f, h * 0.5f));
        spotlight.SetCenterColor(Gdiplus::Color(255, 16, 26, 24));
        Gdiplus::Color edge_color(255, 8, 10, 11);
        INT count = 1;
        spotlight.SetSurroundColors(&edge_color, &count);
        g.FillRectangle(&spotlight, 0, 0, w, h);
      }
      EndPaint(hwnd, &ps);
      return 0;
    }
    case WM_ERASEBKGND:
      return 1;
  }
  return DefWindowProcW(hwnd, message, wparam, lparam);
}

double GetPrimaryMonitorScale(RECT& work_area, RECT& full_monitor) {
  POINT zero{0, 0};
  HMONITOR monitor = MonitorFromPoint(zero, MONITOR_DEFAULTTOPRIMARY);
  MONITORINFO mi{};
  mi.cbSize = sizeof(mi);
  if (GetMonitorInfo(monitor, &mi)) {
    work_area = mi.rcWork;
    full_monitor = mi.rcMonitor;
  } else {
    work_area = {0, 0, GetSystemMetrics(SM_CXSCREEN),
                 GetSystemMetrics(SM_CYSCREEN)};
    full_monitor = work_area;
  }

  HDC screen_dc = GetDC(nullptr);
  int dpi = screen_dc ? GetDeviceCaps(screen_dc, LOGPIXELSX) : 96;
  if (screen_dc) ReleaseDC(nullptr, screen_dc);
  return dpi > 0 ? static_cast<double>(dpi) / 96.0 : 1.0;
}

// --- EXACT VECTOR GEOMETRY FROM assets/images/KISTAS.svg ---

void BuildArrowPath(Gdiplus::GraphicsPath& path) {
  path.SetFillMode(Gdiplus::FillModeWinding);
  const Gdiplus::PointF pts[] = {
      {80.7773f, 158.3711f}, {80.7773f, 216.3438f}, {62.6484f, 216.3438f},
      {62.6484f, 189.3203f}, {35.6250f, 216.3438f}, {22.8047f, 203.5234f},
      {49.8281f, 176.5000f}, {22.8047f, 176.5000f}, {22.8047f, 158.3711f},
  };
  path.AddPolygon(pts, static_cast<INT>(sizeof(pts) / sizeof(pts[0])));
}

void BuildLetterK(Gdiplus::GraphicsPath& path) {
  constexpr float ox = 85.2792f;
  constexpr float oy = 215.6250f;
  path.SetFillMode(Gdiplus::FillModeWinding);
  const Gdiplus::PointF pts[] = {
      {ox + 4.3594f, oy + 0.0f},       {ox + 4.3594f, oy - 57.5781f},
      {ox + 18.2813f, oy - 57.5781f},  {ox + 18.2813f, oy - 33.2344f},
      {ox + 19.0313f, oy - 33.2344f},  {ox + 38.0625f, oy - 57.5781f},
      {ox + 54.4531f, oy - 57.5781f},  {ox + 34.0469f, oy - 31.8750f},
      {ox + 54.8281f, oy + 0.0f},      {ox + 38.1875f, oy + 0.0f},
      {ox + 23.8438f, oy - 22.6250f},  {ox + 18.2813f, oy - 15.6094f},
      {ox + 18.2813f, oy + 0.0f},
  };
  path.AddPolygon(pts, static_cast<INT>(sizeof(pts) / sizeof(pts[0])));
}

void BuildLetterI(Gdiplus::GraphicsPath& path) {
  constexpr float ox = 134.4411f;
  constexpr float oy = 215.6250f;
  path.SetFillMode(Gdiplus::FillModeWinding);
  const Gdiplus::PointF pts[] = {
      {ox + 18.2813f, oy - 57.5781f},
      {ox + 18.2813f, oy + 0.0f},
      {ox + 4.3594f, oy + 0.0f},
      {ox + 4.3594f, oy - 57.5781f},
  };
  path.AddPolygon(pts, static_cast<INT>(sizeof(pts) / sizeof(pts[0])));
}

void BuildLetterS(Gdiplus::GraphicsPath& path, float ox, float oy) {
  path.SetFillMode(Gdiplus::FillModeWinding);
  struct Seg {
    bool is_cubic;
    float x1, y1, x2, y2, x3, y3;
  };
  const Seg segs[] = {
      {true, 35.2969f, -42.3750f, 34.4609f, -43.9844f, 32.9844f, -45.1406f},
      {true, 31.5156f, -46.2969f, 29.4219f, -46.8750f, 26.7031f, -46.8750f},
      {true, 24.9102f, -46.8750f, 23.4102f, -46.6406f, 22.2031f, -46.1719f},
      {true, 21.0039f, -45.7031f, 20.1016f, -45.0547f, 19.5000f, -44.2344f},
      {true, 18.9063f, -43.4219f, 18.5977f, -42.4883f, 18.5781f, -41.4375f},
      {true, 18.5469f, -40.5703f, 18.7227f, -39.8125f, 19.1094f, -39.1563f},
      {true, 19.4922f, -38.5078f, 20.0547f, -37.9375f, 20.7969f, -37.4375f},
      {true, 21.5352f, -36.9375f, 22.4258f, -36.5000f, 23.4688f, -36.1250f},
      {true, 24.5195f, -35.7500f, 25.7031f, -35.4219f, 27.0156f, -35.1406f},
      {false, 0, 0, 0, 0, 31.9688f, -34.0156f},
      {true, 34.8125f, -33.3984f, 37.3281f, -32.5781f, 39.5156f, -31.5469f},
      {true, 41.7031f, -30.5156f, 43.5391f, -29.2852f, 45.0313f, -27.8594f},
      {true, 46.5195f, -26.4297f, 47.6445f, -24.7891f, 48.4063f, -22.9375f},
      {true, 49.1758f, -21.0820f, 49.5703f, -19.0039f, 49.5938f, -16.7031f},
      {true, 49.5703f, -13.0664f, 48.6484f, -9.9453f, 46.8281f, -7.3438f},
      {true, 45.0156f, -4.7383f, 42.4063f, -2.7383f, 39.0000f, -1.3438f},
      {true, 35.6016f, 0.0391f, 31.5039f, 0.7344f, 26.7031f, 0.7344f},
      {true, 21.8906f, 0.7344f, 17.6914f, 0.0156f, 14.1094f, -1.4219f},
      {true, 10.5352f, -2.8672f, 7.7539f, -5.0625f, 5.7656f, -8.0000f},
      {true, 3.7734f, -10.9453f, 2.7539f, -14.6719f, 2.7031f, -19.1719f},
      {false, 0, 0, 0, 0, 16.0313f, -19.1719f},
      {true, 16.1328f, -17.3164f, 16.6289f, -15.7695f, 17.5156f, -14.5313f},
      {true, 18.3984f, -13.3008f, 19.6133f, -12.3633f, 21.1563f, -11.7188f},
      {true, 22.6953f, -11.0820f, 24.4922f, -10.7656f, 26.5469f, -10.7656f},
      {true, 28.4219f, -10.7656f, 30.0156f, -11.0156f, 31.3281f, -11.5156f},
      {true, 32.6484f, -12.0234f, 33.6641f, -12.7266f, 34.3750f, -13.6250f},
      {true, 35.0938f, -14.5313f, 35.4609f, -15.5664f, 35.4844f, -16.7344f},
      {true, 35.4609f, -17.8164f, 35.1250f, -18.7422f, 34.4688f, -19.5156f},
      {true, 33.8125f, -20.2969f, 32.8008f, -20.9727f, 31.4375f, -21.5469f},
      {true, 30.0820f, -22.1172f, 28.3594f, -22.6484f, 26.2656f, -23.1406f},
      {false, 0, 0, 0, 0, 20.2500f, -24.5469f},
      {true, 15.2578f, -25.6914f, 11.3281f, -27.5391f, 8.4531f, -30.0938f},
      {true, 5.5859f, -32.6563f, 4.1641f, -36.1172f, 4.1875f, -40.4844f},
      {true, 4.1641f, -44.0469f, 5.1172f, -47.1641f, 7.0469f, -49.8438f},
      {true, 8.9844f, -52.5313f, 11.6563f, -54.6172f, 15.0625f, -56.1094f},
      {true, 18.4766f, -57.6094f, 22.3672f, -58.3594f, 26.7344f, -58.3594f},
      {true, 31.1914f, -58.3594f, 35.0664f, -57.6016f, 38.3594f, -56.0938f},
      {true, 41.6484f, -54.5938f, 44.2031f, -52.4844f, 46.0156f, -49.7656f},
      {true, 47.8359f, -47.0469f, 48.7695f, -43.8945f, 48.8125f, -40.3125f},
  };

  float cx = 35.4844f;
  float cy = -40.3125f;
  path.StartFigure();
  for (const auto& s : segs) {
    if (s.is_cubic) {
      path.AddBezier(ox + cx, oy + cy, ox + s.x1, oy + s.y1, ox + s.x2,
                     oy + s.y2, ox + s.x3, oy + s.y3);
    } else {
      path.AddLine(ox + cx, oy + cy, ox + s.x3, oy + s.y3);
    }
    cx = s.x3;
    cy = s.y3;
  }
  path.CloseFigure();
}

void BuildLetterT(Gdiplus::GraphicsPath& path) {
  constexpr float ox = 196.5301f;
  constexpr float oy = 215.6250f;
  path.SetFillMode(Gdiplus::FillModeWinding);
  const Gdiplus::PointF pts[] = {
      {ox + 2.4688f, oy - 46.2813f},  {ox + 2.4688f, oy - 57.5781f},
      {ox + 51.1406f, oy - 57.5781f}, {ox + 51.1406f, oy - 46.2813f},
      {ox + 33.6875f, oy - 46.2813f}, {ox + 33.6875f, oy + 0.0f},
      {ox + 19.9688f, oy + 0.0f},     {ox + 19.9688f, oy - 46.2813f},
  };
  path.AddPolygon(pts, static_cast<INT>(sizeof(pts) / sizeof(pts[0])));
}

void BuildLetterA(Gdiplus::GraphicsPath& path) {
  constexpr float ox = 243.7243f;
  constexpr float oy = 215.6250f;
  // Single non-overlapping outer silhouette + inner counter triangle so fills
  // and rims have zero internal crossbar seam artifacts.
  path.SetFillMode(Gdiplus::FillModeAlternate);
  const Gdiplus::PointF outer[] = {
      {ox + 1.8594f, oy + 0.0f},       {ox + 21.2813f, oy - 57.5781f},
      {ox + 39.8125f, oy - 57.5781f},  {ox + 59.2344f, oy + 0.0f},
      {ox + 44.2813f, oy + 0.0f},      {ox + 40.4869f, oy - 12.0938f},
      {ox + 20.6025f, oy - 12.0938f},  {ox + 16.8125f, oy + 0.0f},
  };
  const Gdiplus::PointF counter[] = {
      {ox + 23.9130f, oy - 22.6563f},
      {ox + 30.3125f, oy - 43.0781f},
      {ox + 30.7656f, oy - 43.0781f},
      {ox + 37.1726f, oy - 22.6563f},
  };
  path.AddPolygon(outer, static_cast<INT>(sizeof(outer) / sizeof(outer[0])));
  path.AddPolygon(counter,
                  static_cast<INT>(sizeof(counter) / sizeof(counter[0])));
}

// Pass 1 helper: renders only the soft multi-layer drop shadow of a glyph so
// neighbor glyphs never cast shadows on top of each other's crisp faces.
void DrawGlyphShadow(Gdiplus::Graphics& g, const Gdiplus::GraphicsPath& path,
                     double alpha, bool is_dark) {
  if (alpha <= 0.004) return;
  struct ShadowLayer {
    float dy;
    float width;
    uint8_t a;
  };
  const ShadowLayer shadows[] = {
      {7.5f, 9.0f, is_dark ? uint8_t(16) : uint8_t(9)},
      {5.5f, 6.2f, is_dark ? uint8_t(24) : uint8_t(14)},
      {3.8f, 4.0f, is_dark ? uint8_t(34) : uint8_t(19)},
      {2.2f, 2.0f, is_dark ? uint8_t(46) : uint8_t(25)},
      {1.0f, 0.8f, is_dark ? uint8_t(56) : uint8_t(30)},
  };
  for (const auto& s : shadows) {
    Gdiplus::GraphicsState st = g.Save();
    g.TranslateTransform(0.0f, s.dy);
    Gdiplus::Pen glow_pen(MakeColor(alpha, s.a, 8, 11, 10), s.width);
    glow_pen.SetLineJoin(Gdiplus::LineJoinRound);
    g.DrawPath(&glow_pen, &path);
    Gdiplus::SolidBrush shadow_fill(MakeColor(alpha, s.a, 8, 11, 10));
    g.FillPath(&shadow_fill, &path);
    g.Restore(st);
  }
}

// Pass 2 helper: renders the crisp gradient glyph face, subtle bevel rim, and
// clipped diagonal specular satin sweep inside the exact vector silhouette.
void DrawGlyphFace(Gdiplus::Graphics& g, const Gdiplus::GraphicsPath& path,
                   const Gdiplus::Color& fill_top,
                   const Gdiplus::Color& fill_bottom,
                   const Gdiplus::Color& rim_color, double alpha, bool is_dark,
                   double shimmer_x_world, double shimmer_alpha) {
  if (alpha <= 0.004) return;

  Gdiplus::RectF bounds;
  path.GetBounds(&bounds);

  // 1. Crisp gradient vector fill.
  Gdiplus::LinearGradientBrush grad(
      Gdiplus::PointF(bounds.X, bounds.Y - 2.0f),
      Gdiplus::PointF(bounds.X, bounds.Y + bounds.Height + 2.0f), fill_top,
      fill_bottom);
  g.FillPath(&grad, &path);

  // 2. Hairline bevel rim (ultra-delicate, never a thick outline).
  Gdiplus::Pen rim_pen(rim_color, 0.75f);
  rim_pen.SetLineJoin(Gdiplus::LineJoinRound);
  g.DrawPath(&rim_pen, &path);

  // 3. Clipped diagonal satin light sweep inside the exact glyph silhouette.
  if (shimmer_alpha > 0.01) {
    Gdiplus::GraphicsState clip_state = g.Save();
    g.SetClip(&path, Gdiplus::CombineModeIntersect);

    const float sx = static_cast<float>(shimmer_x_world);
    const float band_w = 62.0f;
    const float slant = 30.0f;
    Gdiplus::PointF quad[] = {
        {sx - band_w * 0.5f + slant, bounds.Y - 12.0f},
        {sx + band_w * 0.5f + slant, bounds.Y - 12.0f},
        {sx + band_w * 0.5f - slant, bounds.Y + bounds.Height + 12.0f},
        {sx - band_w * 0.5f - slant, bounds.Y + bounds.Height + 12.0f},
    };
    Gdiplus::GraphicsPath beam_path;
    beam_path.AddPolygon(quad, 4);

    Gdiplus::LinearGradientBrush beam_brush(
        Gdiplus::PointF(sx - band_w * 0.55f, bounds.Y),
        Gdiplus::PointF(sx + band_w * 0.55f, bounds.Y + 24.0f),
        MakeColor(0.0, 0, 255, 255, 255), MakeColor(0.0, 0, 255, 255, 255));
    const uint8_t peak = is_dark ? uint8_t(215) : uint8_t(155);
    Gdiplus::Color colors[3] = {
        MakeColor(0.0, 0, 255, 255, 255),
        MakeColor(alpha * shimmer_alpha, peak, 255, 255, 255),
        MakeColor(0.0, 0, 255, 255, 255),
    };
    Gdiplus::REAL positions[3] = {0.0f, 0.5f, 1.0f};
    beam_brush.SetInterpolationColors(colors, positions, 3);
    g.FillPath(&beam_brush, &beam_path);
    g.Restore(clip_state);
  }
}

bool GetPngEncoderClsid(CLSID& clsid) {
  UINT num = 0;
  UINT size = 0;
  Gdiplus::GetImageEncodersSize(&num, &size);
  if (size == 0) return false;
  std::vector<uint8_t> buf(size);
  auto* codecs = reinterpret_cast<Gdiplus::ImageCodecInfo*>(buf.data());
  if (Gdiplus::GetImageEncoders(num, size, codecs) != Gdiplus::Ok) {
    return false;
  }
  for (UINT i = 0; i < num; ++i) {
    if (std::wcscmp(codecs[i].MimeType, L"image/png") == 0) {
      clsid = codecs[i].Clsid;
      return true;
    }
  }
  return false;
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
  // Smooth cinema spotlight scrim dims any bright folder/window behind the
  // logo, so the luminous ivory + emerald-teal emblem pops cleanly everywhere.
  is_dark_ = true;

  HINSTANCE instance = GetModuleHandle(nullptr);
  WNDCLASSEXW scrim_wc{};
  scrim_wc.cbSize = sizeof(scrim_wc);
  scrim_wc.lpfnWndProc = ScrimWndProc;
  scrim_wc.hInstance = instance;
  scrim_wc.hCursor = LoadCursor(nullptr, IDC_ARROW);
  scrim_wc.lpszClassName = kScrimClassName;
  RegisterClassExW(&scrim_wc);

  WNDCLASSEXW wc{};
  wc.cbSize = sizeof(wc);
  wc.lpfnWndProc = TransparentSplash::WndProc;
  wc.hInstance = instance;
  wc.hCursor = LoadCursor(nullptr, IDC_ARROW);
  wc.lpszClassName = kSplashClassName;
  RegisterClassExW(&wc);

  RECT work_area{};
  scale_ = GetPrimaryMonitorScale(work_area, monitor_rect_);
  width_px_ = static_cast<int>(std::round(kLogicalWidth * scale_));
  height_px_ = static_cast<int>(std::round(kLogicalHeight * scale_));
  origin_x_ =
      work_area.left + ((work_area.right - work_area.left) - width_px_) / 2;
  origin_y_ =
      work_area.top + ((work_area.bottom - work_area.top) - height_px_) / 2;

  DWORD ex_style =
      WS_EX_LAYERED | WS_EX_TOOLWINDOW | WS_EX_TOPMOST | WS_EX_NOACTIVATE;

  scrim_hwnd_ = CreateWindowExW(
      ex_style | WS_EX_TRANSPARENT, kScrimClassName, L"", WS_POPUP,
      monitor_rect_.left, monitor_rect_.top,
      monitor_rect_.right - monitor_rect_.left,
      monitor_rect_.bottom - monitor_rect_.top, nullptr, nullptr, instance,
      nullptr);
  if (scrim_hwnd_) {
    SetLayeredWindowAttributes(scrim_hwnd_, 0, 0, LWA_ALPHA);
    ShowWindow(scrim_hwnd_, SW_SHOWNOACTIVATE);
  }

  hwnd_ = CreateWindowExW(ex_style, kSplashClassName, L"", WS_POPUP, origin_x_,
                          origin_y_, width_px_, height_px_, nullptr, nullptr,
                          instance, this);
  if (!hwnd_) {
    Destroy();
    return false;
  }

  EnsureSurface();
  RenderFrame(0.0, 0.0);
  ShowWindow(hwnd_, SW_SHOWNOACTIVATE);
  if (scrim_hwnd_) {
    SetWindowPos(hwnd_, HWND_TOPMOST, 0, 0, 0, 0,
                 SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
  }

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
  if (scrim_hwnd_) {
    HWND handle = scrim_hwnd_;
    scrim_hwnd_ = nullptr;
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

// static
void TransparentSplash::DrawScene(void* argb_bits, int width_px, int height_px,
                                  double scale, bool is_dark, double intro_sec,
                                  double exit_t) {
  std::memset(argb_bits, 0,
              static_cast<size_t>(width_px) * static_cast<size_t>(height_px) *
                  4);

  const double exit_eased = EaseOutCubic(exit_t);
  const double master_alpha = 1.0 - exit_eased;
  if (master_alpha <= 0.002) return;

  Gdiplus::Bitmap surface(width_px, height_px, width_px * 4,
                          PixelFormat32bppPARGB,
                          static_cast<BYTE*>(argb_bits));
  Gdiplus::Graphics g(&surface);
  g.SetSmoothingMode(Gdiplus::SmoothingModeHighQuality);
  g.SetTextRenderingHint(Gdiplus::TextRenderingHintAntiAliasGridFit);
  g.SetPixelOffsetMode(Gdiplus::PixelOffsetModeHighQuality);
  g.ScaleTransform(static_cast<Gdiplus::REAL>(scale),
                   static_cast<Gdiplus::REAL>(scale));

  const float cx = kLogicalWidth * 0.5f;
  const float cy = kLogicalHeight * 0.5f - 8.0f;

  // Gentle forward breath during exit dissolve.
  const float exit_scale = static_cast<float>(1.0 + 0.075 * exit_eased);
  g.TranslateTransform(cx, cy);
  g.ScaleTransform(exit_scale, exit_scale);
  g.TranslateTransform(-cx, -cy);

  // --- 1. Soft atmospheric radial aura behind the floating mark (NO BOX) ---
  const double aura_in = EaseOutCubic(intro_sec / 0.50);
  const double aura_alpha = master_alpha * aura_in;
  if (aura_alpha > 0.01) {
    // Aura follows the arrow from center to full lockup smoothly.
    const double slide_t = EaseOutQuint((intro_sec - 0.34) / 0.52);
    const float aura_w = static_cast<float>(220.0 + 340.0 * slide_t);
    const float aura_h = static_cast<float>(170.0 + 40.0 * slide_t);
    Gdiplus::GraphicsPath aura_path;
    aura_path.AddEllipse(cx - aura_w * 0.5f, cy - aura_h * 0.5f, aura_w,
                         aura_h);
    Gdiplus::PathGradientBrush aura_brush(&aura_path);
    aura_brush.SetCenterPoint(Gdiplus::PointF(cx, cy));
    if (is_dark) {
      aura_brush.SetCenterColor(MakeColor(aura_alpha, 82, 34, 152, 128));
    } else {
      aura_brush.SetCenterColor(MakeColor(aura_alpha, 78, 14, 98, 81));
    }
    Gdiplus::Color surround = MakeColor(0.0, 0, 14, 98, 81);
    INT count = 1;
    aura_brush.SetSurroundColors(&surround, &count);
    g.FillPath(&aura_brush, &aura_path);
  }

  // Transform into centered SVG coordinate space (scale 1.30x).
  Gdiplus::GraphicsState svg_state = g.Save();
  g.TranslateTransform(cx, cy);
  g.ScaleTransform(kLogoScale, kLogoScale);
  g.TranslateTransform(-kLogoCenterX, -kLogoCenterY);

  // Specular foil glint sweeps left -> right across entire logo (0.84s..1.38s).
  const double glint_t = EaseInOutCubic((intro_sec - 0.84) / 0.54);
  const double glint_vis =
      (intro_sec >= 0.82 && intro_sec <= 1.42)
          ? std::sin(Clamp01((intro_sec - 0.82) / 0.60) * 3.14159265)
          : 0.0;
  const double shimmer_x = -20.0 + glint_t * 420.0;

  // --- 2. Beat 1 & 2: Iconic `↗` Arrow launches diagonally then glides left ---
  const double arrow_enter = EaseOutBack(intro_sec / 0.40);
  const double arrow_alpha = master_alpha * EaseOutCubic(intro_sec / 0.22);
  const double arrow_slide = EaseOutQuint((intro_sec - 0.34) / 0.48);

  // Starts dead-center of the lockup (+133.6 in SVG units), shoots along its
  // own 45° diagonal vector, then glides cleanly left to x=0.
  const float center_offset_x = 133.6f * static_cast<float>(1.0 - arrow_slide);
  const float launch_diag = static_cast<float>((1.0 - arrow_enter) * 36.0);
  const float arrow_scale = static_cast<float>(
      0.78 + 0.22 * arrow_enter + 0.12 * (1.0 - arrow_slide) * arrow_enter);

  Gdiplus::GraphicsPath arrow_path;
  BuildArrowPath(arrow_path);

  // Subtle kinetic motion ghost trailing behind the diagonal launch!
  if (intro_sec < 0.44 && arrow_alpha > 0.02) {
    const double trail_alpha =
        master_alpha * (1.0 - Clamp01(intro_sec / 0.42)) * 0.42;
    for (int i = 1; i <= 2; ++i) {
      Gdiplus::GraphicsState ts = g.Save();
      const float lag = static_cast<float>(i) * 11.0f;
      g.TranslateTransform(center_offset_x - launch_diag - lag,
                           launch_diag + lag);
      Gdiplus::SolidBrush ghost_brush(
          is_dark ? MakeColor(trail_alpha / i, 145, 66, 184, 160)
                  : MakeColor(trail_alpha / i, 130, 14, 98, 81));
      g.FillPath(&ghost_brush, &arrow_path);
      g.Restore(ts);
    }
  }

  // Prepare all 6 letter paths and per-letter kinematics up front so shadows
  // render in Pass 1 and crisp faces render cleanly above them in Pass 2.
  Gdiplus::GraphicsPath letters[6];
  BuildLetterK(letters[0]);
  BuildLetterI(letters[1]);
  BuildLetterS(letters[2], 150.6572f, 215.6250f);
  BuildLetterT(letters[3]);
  BuildLetterA(letters[4]);
  BuildLetterS(letters[5], 298.3959f, 215.6250f);

  double letter_a[6];
  float letter_dx[6];
  float letter_dy[6];
  for (int i = 0; i < 6; ++i) {
    const double start_t = 0.42 + i * 0.058;
    const double t = EaseOutQuint((intro_sec - start_t) / 0.40);
    letter_a[i] = master_alpha * EaseOutCubic((intro_sec - start_t) / 0.26);
    letter_dy[i] = static_cast<float>((1.0 - t) * 18.0);
    letter_dx[i] = static_cast<float>((1.0 - t) * -10.0);
  }

  // PASS 1: All drop shadows first (zero shadow bleed onto neighbor letters).
  {
    Gdiplus::GraphicsState as = g.Save();
    constexpr float acx = 51.79f;
    constexpr float acy = 187.36f;
    g.TranslateTransform(acx + center_offset_x - launch_diag,
                         acy + launch_diag);
    g.ScaleTransform(arrow_scale, arrow_scale);
    g.TranslateTransform(-acx, -acy);
    DrawGlyphShadow(g, arrow_path, arrow_alpha, is_dark);
    g.Restore(as);
  }
  for (int i = 0; i < 6; ++i) {
    if (letter_a[i] <= 0.004) continue;
    Gdiplus::GraphicsState ls = g.Save();
    g.TranslateTransform(letter_dx[i], letter_dy[i]);
    DrawGlyphShadow(g, letters[i], letter_a[i], is_dark);
    g.Restore(ls);
  }

  // PASS 2: Crisp vector faces, delicate bevel rim, and clipped satin glint.
  {
    Gdiplus::GraphicsState as = g.Save();
    constexpr float acx = 51.79f;
    constexpr float acy = 187.36f;
    g.TranslateTransform(acx + center_offset_x - launch_diag,
                         acy + launch_diag);
    g.ScaleTransform(arrow_scale, arrow_scale);
    g.TranslateTransform(-acx, -acy);

    const double arrow_local_glint =
        (intro_sec >= 0.26 && intro_sec <= 0.62)
            ? std::sin(Clamp01((intro_sec - 0.26) / 0.36) * 3.14159265) * 0.9
            : 0.0;
    const double use_shimmer_x =
        arrow_local_glint > glint_vis
            ? (10.0 + EaseInOutCubic((intro_sec - 0.26) / 0.36) * 90.0)
            : shimmer_x;
    const double use_shimmer_a = std::max(arrow_local_glint, glint_vis);

    const Gdiplus::Color arrow_top =
        is_dark ? MakeColor(arrow_alpha, 255, 88, 214, 188)
                : MakeColor(arrow_alpha, 255, 22, 136, 112);
    const Gdiplus::Color arrow_bot =
        is_dark ? MakeColor(arrow_alpha, 255, 42, 158, 134)
                : MakeColor(arrow_alpha, 255, 11, 82, 68);
    const Gdiplus::Color arrow_rim =
        is_dark ? MakeColor(arrow_alpha, 120, 185, 248, 234)
                : MakeColor(arrow_alpha, 85, 246, 243, 236);

    DrawGlyphFace(g, arrow_path, arrow_top, arrow_bot, arrow_rim, arrow_alpha,
                  is_dark, use_shimmer_x, use_shimmer_a);
    g.Restore(as);
  }

  for (int i = 0; i < 6; ++i) {
    const double a = letter_a[i];
    if (a <= 0.004) continue;

    Gdiplus::GraphicsState ls = g.Save();
    g.TranslateTransform(letter_dx[i], letter_dy[i]);

    const Gdiplus::Color letter_top =
        is_dark ? MakeColor(a, 255, 252, 249, 242)
                : MakeColor(a, 255, 36, 34, 30);
    const Gdiplus::Color letter_bot =
        is_dark ? MakeColor(a, 255, 224, 217, 204)
                : MakeColor(a, 255, 18, 17, 15);
    const Gdiplus::Color letter_rim =
        is_dark ? MakeColor(a, 65, 255, 255, 255)
                : MakeColor(a, 75, 246, 243, 236);

    DrawGlyphFace(g, letters[i], letter_top, letter_bot, letter_rim, a, is_dark,
                  shimmer_x, glint_vis);
    g.Restore(ls);
  }

  g.Restore(svg_state);

  // --- 4. Beat 3: Precision center-outward emerald rule + calm tagline ---
  const double rule_t = EaseOutQuint((intro_sec - 0.72) / 0.46);
  const double rule_alpha = master_alpha * EaseOutCubic((intro_sec - 0.72) / 0.28);
  if (rule_alpha > 0.01) {
    const float rule_y = cy + 56.0f;
    const float half_w = static_cast<float>(165.0 * rule_t);
    if (half_w > 1.0f) {
      Gdiplus::LinearGradientBrush rule_brush(
          Gdiplus::PointF(cx - half_w, rule_y),
          Gdiplus::PointF(cx + half_w, rule_y),
          MakeColor(0.0, 0, 66, 184, 160), MakeColor(0.0, 0, 66, 184, 160));
      Gdiplus::Color rc[3] = {
          MakeColor(0.0, 0, 66, 184, 160),
          is_dark ? MakeColor(rule_alpha, 235, 66, 184, 160)
                  : MakeColor(rule_alpha, 225, 14, 98, 81),
          MakeColor(0.0, 0, 66, 184, 160),
      };
      Gdiplus::REAL rp[3] = {0.0f, 0.5f, 1.0f};
      rule_brush.SetInterpolationColors(rc, rp, 3);
      Gdiplus::Pen rule_pen(&rule_brush, 2.0f);
      g.DrawLine(&rule_pen, cx - half_w, rule_y, cx + half_w, rule_y);
    }

    const double tag_t = EaseOutCubic((intro_sec - 0.86) / 0.36);
    const double tag_alpha = master_alpha * tag_t;
    if (tag_alpha > 0.01) {
      Gdiplus::FontFamily ui_family(L"Segoe UI");
      Gdiplus::Font tag_font(&ui_family, 12.5f, Gdiplus::FontStyleBold,
                             Gdiplus::UnitPixel);
      Gdiplus::StringFormat center_fmt;
      center_fmt.SetAlignment(Gdiplus::StringAlignmentCenter);
      center_fmt.SetLineAlignment(Gdiplus::StringAlignmentNear);

      const wchar_t* tag =
          L"\u00C7 A L I \u015E M A   M A S A S I";
      const float ty =
          rule_y + 11.0f + static_cast<float>((1.0 - tag_t) * 6.0);

      // Soft shadow beneath floating subtitle for universal legibility.
      Gdiplus::SolidBrush tag_shadow(MakeColor(tag_alpha, 130, 8, 10, 9));
      g.DrawString(tag, -1, &tag_font, Gdiplus::PointF(cx, ty + 1.5f),
                   &center_fmt, &tag_shadow);

      Gdiplus::SolidBrush tag_brush(
          is_dark ? MakeColor(tag_alpha, 235, 228, 222, 210)
                  : MakeColor(tag_alpha, 240, 32, 31, 28));
      g.DrawString(tag, -1, &tag_font, Gdiplus::PointF(cx, ty), &center_fmt,
                   &tag_brush);
    }
  }
}

void TransparentSplash::RenderFrame(double intro_sec, double exit_t) {
  if (!hwnd_ || !mem_dc_ || !dib_bits_) return;

  if (scrim_hwnd_) {
    const double scrim_in = EaseOutCubic(intro_sec / 0.24);
    const double scrim_out = 1.0 - EaseOutCubic(exit_t);
    const BYTE scrim_alpha = static_cast<BYTE>(
        std::round(static_cast<double>(kScrimPeakAlpha) * scrim_in * scrim_out));
    SetLayeredWindowAttributes(scrim_hwnd_, 0, scrim_alpha, LWA_ALPHA);
  }

  DrawScene(dib_bits_, width_px_, height_px_, scale_, is_dark_, intro_sec,
            exit_t);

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

// static
bool TransparentSplash::ExportPreviewFrames(const std::wstring& output_dir) {
  CLSID png_clsid{};
  if (!GetPngEncoderClsid(png_clsid)) return false;

  constexpr double scale = 2.0;
  const int w = static_cast<int>(kLogicalWidth * scale);
  const int h = static_cast<int>(kLogicalHeight * scale);
  std::vector<uint8_t> overlay_bits(static_cast<size_t>(w) *
                                    static_cast<size_t>(h) * 4);

  struct Sample {
    const wchar_t* name;
    bool is_dark;
    double intro_sec;
  };
  const Sample samples[] = {
      {L"splash_v2_dark_beat1_launch.png", true, 0.28},
      {L"splash_v2_dark_beat2_reveal.png", true, 0.72},
      {L"splash_v2_dark_beat3_glint.png", true, 1.12},
      {L"splash_v2_light_beat3_glint.png", false, 1.12},
  };

  for (const auto& s : samples) {
    DrawScene(overlay_bits.data(), w, h, scale, s.is_dark, s.intro_sec, 0.0);

    // Composite over simulated real Windows desktop wallpaper so we can verify
    // true transparency & legibility over non-uniform backgrounds.
    Gdiplus::Bitmap out_bmp(w, h, PixelFormat32bppARGB);
    Gdiplus::Graphics g(&out_bmp);
    Gdiplus::LinearGradientBrush wallpaper(
        Gdiplus::Point(0, 0), Gdiplus::Point(w, h),
        s.is_dark ? Gdiplus::Color(255, 19, 24, 34)
                  : Gdiplus::Color(255, 226, 232, 238),
        s.is_dark ? Gdiplus::Color(255, 32, 42, 54)
                  : Gdiplus::Color(255, 198, 212, 224));
    g.FillRectangle(&wallpaper, 0, 0, w, h);

    Gdiplus::Bitmap overlay_bmp(w, h, w * 4, PixelFormat32bppPARGB,
                                overlay_bits.data());
    g.DrawImage(&overlay_bmp, 0, 0);

    std::wstring path = output_dir + L"\\" + s.name;
    if (out_bmp.Save(path.c_str(), &png_clsid, nullptr) != Gdiplus::Ok) {
      return false;
    }
  }

  {
    DrawScene(overlay_bits.data(), w, h, scale, true, 1.12, 0.0);
    Gdiplus::Bitmap out_bmp(w, h, PixelFormat32bppARGB);
    Gdiplus::Graphics g(&out_bmp);
    Gdiplus::SolidBrush white_bg(Gdiplus::Color(255, 250, 250, 250));
    g.FillRectangle(&white_bg, 0, 0, w, h);
    Gdiplus::SolidBrush toolbar(Gdiplus::Color(255, 236, 239, 244));
    g.FillRectangle(&toolbar, 0, 0, w, 96);
    Gdiplus::SolidBrush folder_yellow(Gdiplus::Color(255, 240, 196, 65));
    Gdiplus::SolidBrush text_gray(Gdiplus::Color(255, 90, 96, 108));
    for (int row = 0; row < 7; ++row) {
      int ry = 128 + row * 72;
      g.FillRectangle(&folder_yellow, 90, ry, 42, 32);
      g.FillRectangle(&text_gray, 152, ry + 10, 320 + (row % 3) * 90, 12);
      g.FillRectangle(&folder_yellow, 680, ry, 42, 32);
      g.FillRectangle(&text_gray, 742, ry + 10, 280 + (row % 2) * 110, 12);
    }
    Gdiplus::SolidBrush scrim_fill(Gdiplus::Color(kScrimPeakAlpha, 12, 18, 17));
    g.FillRectangle(&scrim_fill, 0, 0, w, h);

    Gdiplus::Bitmap overlay_bmp(w, h, w * 4, PixelFormat32bppPARGB,
                                overlay_bits.data());
    g.DrawImage(&overlay_bmp, 0, 0);
    std::wstring path = output_dir + L"\\splash_v3_over_white_explorer.png";
    out_bmp.Save(path.c_str(), &png_clsid, nullptr);
  }
  return true;
}
