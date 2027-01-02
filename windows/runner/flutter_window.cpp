#include "flutter_window.h"

#include <commctrl.h>
#include <dwmapi.h>
#include <flutter/standard_method_codec.h>
#include <objbase.h>
#include <shlobj.h>
#include <windowsx.h>

#include <optional>
#include <string>

#include "flutter/generated_plugin_registrant.h"

namespace {

std::wstring Utf8ToWidePath(const std::string& path) {
  if (path.empty() || path.find('\0') != std::string::npos) return {};
  const int size = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS,
                                       path.c_str(), -1, nullptr, 0);
  if (size == 0) return {};
  std::wstring wide_path(size, L'\0');
  if (!MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, path.c_str(), -1,
                           wide_path.data(), size)) {
    return {};
  }
  wide_path.pop_back();  // The size includes the terminating null.
  return wide_path;
}

}  // namespace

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
  SetChildContent(flutter_controller_->view()->GetNativeWindow());
  SetUpTitleBar();
  SetUpStorageChannel();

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
  if (storage_channel_) {
    storage_channel_->SetMethodCallHandler(nullptr);
    storage_channel_.reset();
  }
  if (window_channel_) {
    window_channel_->SetMethodCallHandler(nullptr);
    window_channel_.reset();
  }
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

void FlutterWindow::SetUpStorageChannel() {
  storage_channel_ = std::make_unique<flutter::MethodChannel<>>(
      flutter_controller_->engine()->messenger(),
      "com.eggplant.markdown/storage",
      &flutter::StandardMethodCodec::GetInstance());
  storage_channel_->SetMethodCallHandler([](const auto& call, auto result) {
    if (call.method_name() != "revealInFileManager") {
      result->NotImplemented();
      return;
    }
    const auto* path = std::get_if<std::string>(call.arguments());
    const auto wide_path = path ? Utf8ToWidePath(*path) : std::wstring{};
    if (wide_path.empty()) {
      result->Error("reveal", "Invalid path");
      return;
    }
    if (GetFileAttributesW(wide_path.c_str()) == INVALID_FILE_ATTRIBUTES) {
      result->Success(flutter::EncodableValue(false));
      return;
    }
    PIDLIST_ABSOLUTE pidl = nullptr;
    HRESULT hr =
        SHParseDisplayName(wide_path.c_str(), nullptr, &pidl, 0, nullptr);
    if (SUCCEEDED(hr)) {
      hr = SHOpenFolderAndSelectItems(pidl, 0, nullptr, 0);
    }
    CoTaskMemFree(pidl);
    result->Success(flutter::EncodableValue(SUCCEEDED(hr)));
  });
}

void FlutterWindow::SetUpTitleBar() {
  SetWindowSubclass(flutter_controller_->view()->GetNativeWindow(), ViewProc,
                    1, reinterpret_cast<DWORD_PTR>(this));
  window_channel_ = std::make_unique<flutter::MethodChannel<>>(
      flutter_controller_->engine()->messenger(), "com.eggplant.markdown/window",
      &flutter::StandardMethodCodec::GetInstance());
  window_channel_->SetMethodCallHandler([this](const auto& call, auto result) {
    const auto& method = call.method_name();
    if (method == "layout") {
      const auto* bounds = std::get_if<flutter::EncodableMap>(call.arguments());
      const auto pixels = [bounds](const char* key) -> int {
        if (!bounds) return -1;
        const auto found = bounds->find(flutter::EncodableValue(key));
        if (found == bounds->end()) return -1;
        const auto* value = std::get_if<int32_t>(&found->second);
        return value ? *value : -1;
      };
      const int left = pixels("dragLeft");
      const int right = pixels("dragRight");
      const int height = pixels("height");
      const int left_inset = pixels("maximizeLeftInset");
      const int right_inset = pixels("maximizeRightInset");
      if (left < 0 || right < left || height <= 0 ||
          left_inset <= right_inset || right_inset < 0) {
        result->Error("layout", "Invalid caption or maximize button bounds");
        return;
      }
      // The DWM frame must cover the full maximize hit target for Snap
      // Layouts. Flutter reports physical pixels, including DPI changes.
      if (drag_area_.bottom != height) {
        const MARGINS margins{0, 0, height, 0};
        DwmExtendFrameIntoClientArea(GetHandle(), &margins);
      }
      drag_area_ = {left, 0, right, height};
      maximize_left_inset_ = left_inset;
      maximize_right_inset_ = right_inset;
    } else if (method == "minimize") {
      PostMessage(GetHandle(), WM_SYSCOMMAND, SC_MINIMIZE, 0);
    } else if (method == "toggleMaximize") {
      PostMessage(GetHandle(), WM_SYSCOMMAND,
                  IsZoomed(GetHandle()) ? SC_RESTORE : SC_MAXIMIZE, 0);
    } else if (method == "close") {
      PostMessage(GetHandle(), WM_CLOSE, 0, 0);
    } else {
      result->NotImplemented();
      return;
    }
    result->Success();
  });
}

LRESULT CALLBACK FlutterWindow::ViewProc(HWND view, UINT message, WPARAM wparam,
                                         LPARAM lparam, UINT_PTR id,
                                         DWORD_PTR data) {
  auto* window = reinterpret_cast<FlutterWindow*>(data);
  switch (message) {
    case WM_NCHITTEST: {
      // Snap Layouts queries the HWND directly under the cursor. Only pass
      // caption drags and resizing through to the parent window.
      const auto hit =
          window->HitTest({GET_X_LPARAM(lparam), GET_Y_LPARAM(lparam)});
      if (hit == HTMAXBUTTON) return hit;
      if (hit != HTCLIENT) return HTTRANSPARENT;
      break;
    }
    case WM_NCMOUSEMOVE:
      window->SetMaximizeHover(wparam == HTMAXBUTTON);
      break;
    case WM_NCMOUSELEAVE:
      window->SetMaximizeHover(false);
      break;
    case WM_NCLBUTTONDOWN:
      if (wparam == HTMAXBUTTON) {
        // Let the Flutter button capture the mouse and decide on release.
        POINT point{GET_X_LPARAM(lparam), GET_Y_LPARAM(lparam)};
        ScreenToClient(view, &point);
        return DefSubclassProc(view, WM_LBUTTONDOWN, MK_LBUTTON,
                               MAKELPARAM(point.x, point.y));
      }
      break;
    case WM_NCDESTROY:
      RemoveWindowSubclass(view, ViewProc, id);
      break;
  }
  return DefSubclassProc(view, message, wparam, lparam);
}

LRESULT FlutterWindow::HitTest(POINT point) {
  const HWND hwnd = GetHandle();
  ScreenToClient(hwnd, &point);
  const RECT client = GetClientArea();
  if (!PtInRect(&client, point)) {
    return HTNOWHERE;
  }
  if (!IsZoomed(hwnd) && point.y < MulDiv(5, GetDpiForWindow(hwnd), 96)) {
    const int corner = MulDiv(8, GetDpiForWindow(hwnd), 96);
    if (point.x < corner) return HTTOPLEFT;
    if (point.x >= client.right - corner) return HTTOPRIGHT;
    return HTTOP;
  }
  if (point.y < drag_area_.bottom &&
      point.x >= client.right - maximize_left_inset_ &&
      point.x < client.right - maximize_right_inset_) {
    return HTMAXBUTTON;
  }
  return PtInRect(&drag_area_, point) ? HTCAPTION : HTCLIENT;
}

void FlutterWindow::OnMaximizedChanged(bool maximized) {
  if (!window_channel_) return;
  window_channel_->InvokeMethod(
      "maximized", std::make_unique<flutter::EncodableValue>(maximized));
}

void FlutterWindow::SetMaximizeHover(bool hovered) {
  if (maximize_hovered_ == hovered || !window_channel_) return;
  maximize_hovered_ = hovered;
  if (hovered) {
    TRACKMOUSEEVENT track{sizeof(track), TME_LEAVE | TME_NONCLIENT,
                          flutter_controller_->view()->GetNativeWindow(), 0};
    TrackMouseEvent(&track);
  }
  window_channel_->InvokeMethod(
      "maximizeHover", std::make_unique<flutter::EncodableValue>(hovered));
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
    case WM_NCCALCSIZE: {
      // Keep Windows' side and bottom borders. When maximized, the top
      // resize border also lies outside the monitor's work area.
      RECT& client = wparam
                         ? reinterpret_cast<NCCALCSIZE_PARAMS*>(lparam)->rgrc[0]
                         : *reinterpret_cast<RECT*>(lparam);
      const RECT outer = client;
      DefWindowProc(hwnd, message, wparam, lparam);
      client.top = outer.top + (IsZoomed(hwnd) ? client.left - outer.left : 0);
      return 0;
    }
    case WM_NCHITTEST: {
      const auto hit = HitTest({GET_X_LPARAM(lparam), GET_Y_LPARAM(lparam)});
      if (hit != HTNOWHERE) return hit;
      break;
    }
    case WM_NCLBUTTONDBLCLK:
      // Maximizing can put the Flutter view under the still-pressed mouse.
      // Keep this caption gesture on the parent so Flutter doesn't interpret
      // WM_MOUSEMOVE with MK_LBUTTON as a new drag in the document.
      if (wparam == HTCAPTION) {
        const auto result =
            Win32Window::MessageHandler(hwnd, message, wparam, lparam);
        if (GetKeyState(VK_LBUTTON) < 0 && !GetCapture()) {
          SetCapture(hwnd);
        }
        return result;
      }
      break;
    case WM_LBUTTONUP:
      if (GetCapture() == hwnd) {
        ReleaseCapture();
      }
      break;
    case WM_GETMINMAXINFO: {
      // Keep enough client space for the compact toolbar and search controls.
      const UINT dpi = GetDpiForWindow(hwnd);
      RECT minimum = {0, 0, MulDiv(360, dpi, 96), MulDiv(320, dpi, 96)};
      AdjustWindowRectExForDpi(&minimum, WS_OVERLAPPEDWINDOW, FALSE, 0, dpi);
      auto limits = reinterpret_cast<MINMAXINFO*>(lparam);
      limits->ptMinTrackSize = {minimum.right - minimum.left, minimum.bottom};
      return 0;
    }
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
