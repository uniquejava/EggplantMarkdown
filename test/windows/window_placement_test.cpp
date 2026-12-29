// From a Visual Studio developer prompt at the repository root:
// cl /std:c++17 /EHsc /DNOMINMAX test\windows\window_placement_test.cpp user32.lib /Fo:build\placement.obj /Fe:build\placement.exe
// build\placement.exe
#include "../../windows/runner/window_placement.h"

#include <cassert>

namespace {

constexpr RECT kPrimary{0, 0, 1920, 1040};

bool OnPrimary(POINT point) {
  return PtInRect(&kPrimary, point);
}

bool OnEitherScreen(POINT point) {
  constexpr RECT secondary{1920, 0, 3840, 1040};
  return OnPrimary(point) || PtInRect(&secondary, point);
}

void CheckBounds(RECT actual, RECT expected) {
  assert(EqualRect(&actual, &expected));
}

}  // namespace

int main() {
  // Normal, small and very large displays, including negative coordinates.
  CheckBounds(InitialWindowBounds(kPrimary, 96), {144, 78, 1776, 962});
  CheckBounds(InitialWindowBounds({-1000, 40, 0, 740}, 144),
              {-970, 61, -30, 719});
  CheckBounds(InitialWindowBounds({0, 0, 3840, 2160}, 144),
              {600, 180, 3240, 1980});

  // Preserve a spanning window until the right display is disconnected.
  const SavedPlacement spanning{{1200, 80, 2400, 880}, kPrimary, 96, FALSE};
  CheckBounds(RestoreWindowBounds(spanning, kPrimary, 96, OnEitherScreen),
              spanning.normal);
  CheckBounds(RestoreWindowBounds(spanning, kPrimary, 96, OnPrimary),
              {720, 80, 1920, 880});

  // The outer snap border can legitimately extend beyond the work area.
  const SavedPlacement snapped{{960, 0, 1922, 1042}, kPrimary, 96, FALSE};
  CheckBounds(RestoreWindowBounds(snapped, kPrimary, 96, OnPrimary),
              snapped.normal);

  // Scale offsets and extents when the original monitor goes away.
  const SavedPlacement moved{{-1820, 120, -820, 720},
                             {-1920, 40, 0, 1080}, 96, TRUE};
  CheckBounds(RestoreWindowBounds(moved, kPrimary, 144, OnPrimary),
              {150, 120, 1650, 1020});
  CheckBounds(RestoreWindowBounds(moved, {0, 0, 800, 500}, 144, OnPrimary),
              {0, 0, 800, 500});
}
