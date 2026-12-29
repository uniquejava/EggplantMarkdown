#ifndef RUNNER_WINDOW_PLACEMENT_H_
#define RUNNER_WINDOW_PLACEMENT_H_

#include <windows.h>

#include <algorithm>

struct SavedPlacement {
  RECT normal;
  RECT work;
  UINT dpi;
  BOOL maximized;
};

inline RECT InitialWindowBounds(const RECT& work, UINT dpi) {
  // Work area and origin are already physical pixels. Scale only the preferred
  // size limits, leaving room for both sidebars without filling a small screen.
  const auto extent = [dpi](int available, int preferred, int maximum) {
    const int target = std::clamp(MulDiv(available, 85, 100),
                                  MulDiv(preferred, dpi, 96),
                                  MulDiv(maximum, dpi, 96));
    return std::min(target, MulDiv(available, 94, 100));
  };
  const int width = extent(work.right - work.left, 1280, 1760);
  const int height = extent(work.bottom - work.top, 720, 1200);
  const LONG left = work.left + (work.right - work.left - width) / 2;
  const LONG top = work.top + (work.bottom - work.top - height) / 2;
  return {left, top, left + width, top + height};
}

inline RECT RestoreWindowBounds(const SavedPlacement& saved, const RECT& work,
                                UINT dpi, bool (*is_visible)(POINT)) {
  const RECT& normal = saved.normal;
  // A neighbouring display may have disappeared even if this work area is
  // unchanged. Check both ends of the title bar, inside the snap borders.
  const int frame = GetSystemMetricsForDpi(SM_CXSIZEFRAME, dpi) +
                    GetSystemMetricsForDpi(SM_CXPADDEDBORDER, dpi);
  const LONG bottom = normal.top + MulDiv(44, dpi, 96) - 1;
  if (dpi == saved.dpi && EqualRect(&work, &saved.work) &&
      is_visible({normal.left + frame, normal.top}) &&
      is_visible({normal.left + frame, bottom}) &&
      is_visible({normal.right - frame - 1, normal.top}) &&
      is_visible({normal.right - frame - 1, bottom})) {
    return normal;
  }
  const auto scale = [&](LONG pixels) { return MulDiv(pixels, dpi, saved.dpi); };
  const int width = std::min<int>(work.right - work.left,
                                  scale(normal.right - normal.left));
  const int height = std::min<int>(work.bottom - work.top,
                                   scale(normal.bottom - normal.top));
  const LONG x = std::clamp(work.left + scale(normal.left - saved.work.left),
                            work.left, work.right - width);
  const LONG y = std::clamp(work.top + scale(normal.top - saved.work.top),
                            work.top, work.bottom - height);
  return {x, y, x + width, y + height};
}

#endif  // RUNNER_WINDOW_PLACEMENT_H_
