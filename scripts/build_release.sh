#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

APP_NAME="EggplantMarkdown"
OUT_DIR="$ROOT_DIR/build/release"

PLATFORM="macos"
PLATFORM_SET=0
CLEAN=0
RUN_PUB_GET=1
PACKAGE_DMG=1
ANDROID_FORMAT="apk"
SPLIT_PER_ABI=0
DRY_RUN=0

usage() {
  cat <<'EOF'
用法:
  ./scripts/build_release.sh [平台] [选项]

平台（省略时默认 macos）:
  macos | mac | darwin     构建 macOS Release (.app + .dmg)
  android | apk | aab      构建 Android Release (.apk，指定 aab 或 --aab 时构建 .aab)
  windows | win            构建 Windows Release（需在 Windows 环境且项目已适配 windows/）

选项:
  -p, --platform <name>    显式指定目标平台 (macos / android / windows)
  --clean                  构建前执行 flutter clean
  --no-pub                 跳过 flutter pub get
  --no-dmg                 macOS 仅生成 .app，不打包 .dmg
  --aab                    Android 输出 App Bundle (.aab)
  --split-per-abi          Android APK 按 ABI 分包（仅 --apk 模式有效）
  --dry-run                仅打印将要执行的构建命令与环境检查结果
  -h, --help               显示帮助信息

示例:
  ./scripts/build_release.sh
  ./scripts/build_release.sh macos --no-dmg
  ./scripts/build_release.sh android
  ./scripts/build_release.sh android --split-per-abi
  ./scripts/build_release.sh -p windows
EOF
}

log() {
  printf '[build-release] %s\n' "$*"
}

die() {
  printf '[build-release] 错误: %s\n' "$*" >&2
  exit 1
}

normalize_platform() {
  local raw
  raw="$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]')"
  case "$raw" in
    macos|mac|osx|darwin)
      echo "macos"
      ;;
    android|apk)
      echo "android"
      ;;
    aab|appbundle)
      ANDROID_FORMAT="aab"
      echo "android"
      ;;
    windows|win|win32|exe)
      echo "windows"
      ;;
    *)
      die "不支持的平台 '$1'。可选值: macos, android, windows"
      ;;
  esac
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    -h|--help)
      usage
      exit 0
      ;;
    -p|--platform)
      [[ $# -ge 2 ]] || die "$1 需要一个平台参数"
      PLATFORM="$(normalize_platform "$2")"
      PLATFORM_SET=1
      shift 2
      ;;
    --clean)
      CLEAN=1
      shift
      ;;
    --no-pub)
      RUN_PUB_GET=0
      shift
      ;;
    --no-dmg)
      PACKAGE_DMG=0
      shift
      ;;
    --aab)
      ANDROID_FORMAT="aab"
      shift
      ;;
    --split-per-abi)
      SPLIT_PER_ABI=1
      shift
      ;;
    --dry-run)
      DRY_RUN=1
      shift
      ;;
    -*)
      die "未知选项: $1（使用 --help 查看用法）"
      ;;
    *)
      if [[ "$PLATFORM_SET" -eq 1 ]]; then
        die "重复指定平台参数: $1"
      fi
      PLATFORM="$(normalize_platform "$1")"
      PLATFORM_SET=1
      shift
      ;;
  esac
done

read_pubspec_version() {
  local raw
  raw="$(awk '/^version:[[:space:]]*/ { print $2; exit }' "$ROOT_DIR/pubspec.yaml" | tr -d '"'\''\r')"
  if [[ -z "$raw" ]]; then
    echo "0.0.0"
  else
    echo "$raw"
  fi
}

VERSION_FULL="$(read_pubspec_version)"
VERSION_NAME="${VERSION_FULL%%+*}"
HOST_OS="$(uname -s)"

run_cmd() {
  if [[ "$DRY_RUN" -eq 1 ]]; then
    printf '[dry-run] %s\n' "$*"
  else
    "$@"
  fi
}

ensure_flutter() {
  command -v flutter >/dev/null 2>&1 || die "未找到 flutter 命令，请先将 Flutter 加入 PATH。"
}

prepare_project() {
  if [[ "$CLEAN" -eq 1 ]]; then
    log "清理旧构建缓存 (flutter clean)..."
    run_cmd flutter clean
  fi
  if [[ "$RUN_PUB_GET" -eq 1 ]]; then
    log "同步依赖 (flutter pub get)..."
    run_cmd flutter pub get
  fi
  run_cmd mkdir -p "$OUT_DIR"
}

build_macos() {
  [[ "$HOST_OS" == "Darwin" ]] || die "macOS Release 构建只能在 macOS 主机上执行（当前系统: $HOST_OS）。"
  [[ -d "$ROOT_DIR/macos" ]] || die "当前仓库缺少 macos/ 目录。"

  ensure_flutter
  prepare_project

  log "开始构建 macOS Release ($VERSION_FULL)..."
  run_cmd flutter build macos --release

  local app_path="$ROOT_DIR/build/macos/Build/Products/Release/$APP_NAME.app"
  if [[ "$DRY_RUN" -eq 0 && ! -d "$app_path" ]]; then
    die "构建完成但未找到产物: $app_path"
  fi

  log "macOS .app 产物: $app_path"

  if [[ "$PACKAGE_DMG" -eq 1 ]]; then
    command -v hdiutil >/dev/null 2>&1 || die "未找到 hdiutil，无法打包 .dmg（可加 --no-dmg 跳过）。"
    local dmg_path="$OUT_DIR/${APP_NAME}-${VERSION_NAME}-macos.dmg"
    local stage_dir="$ROOT_DIR/build/dmg_staging"

    log "正在打包 DMG: $dmg_path"
    if [[ "$DRY_RUN" -eq 1 ]]; then
      printf '[dry-run] rm -rf %q && mkdir -p %q\n' "$stage_dir" "$stage_dir"
      printf '[dry-run] ditto %q %q\n' "$app_path" "$stage_dir/$APP_NAME.app"
      printf '[dry-run] ln -s /Applications %q\n' "$stage_dir/Applications"
      printf '[dry-run] hdiutil create -volname %q -srcfolder %q -ov -format UDZO %q\n' "$APP_NAME" "$stage_dir" "$dmg_path"
      printf '[dry-run] rm -rf %q\n' "$stage_dir"
    else
      rm -rf "$stage_dir" "$dmg_path"
      mkdir -p "$stage_dir"
      ditto "$app_path" "$stage_dir/$APP_NAME.app"
      ln -s /Applications "$stage_dir/Applications"
      hdiutil create -volname "$APP_NAME" -srcfolder "$stage_dir" -ov -format UDZO "$dmg_path" >/dev/null
      rm -rf "$stage_dir"
      log "macOS DMG 产物: $dmg_path"
    fi
  fi
}

build_android() {
  [[ -d "$ROOT_DIR/android" ]] || die "当前仓库缺少 android/ 目录。"

  ensure_flutter
  prepare_project

  if grep -q 'signingConfigs.getByName("debug")' "$ROOT_DIR/android/app/build.gradle.kts" 2>/dev/null; then
    log "提示: android/app/build.gradle.kts 的 release 当前使用 debug 签名，仅适合本地/测试安装，上架商店前请配置正式 keystore。"
  fi

  if [[ "$ANDROID_FORMAT" == "aab" ]]; then
    log "开始构建 Android App Bundle Release ($VERSION_FULL)..."
    run_cmd flutter build appbundle --release
    local aab_src="$ROOT_DIR/build/app/outputs/bundle/release/app-release.aab"
    local aab_dst="$OUT_DIR/${APP_NAME}-${VERSION_NAME}-android.aab"
    if [[ "$DRY_RUN" -eq 1 ]]; then
      printf '[dry-run] cp %q %q\n' "$aab_src" "$aab_dst"
    else
      [[ -f "$aab_src" ]] || die "构建完成但未找到产物: $aab_src"
      cp -f "$aab_src" "$aab_dst"
      log "Android AAB 产物: $aab_dst"
    fi
    return
  fi

  log "开始构建 Android APK Release ($VERSION_FULL)..."
  if [[ "$SPLIT_PER_ABI" -eq 1 ]]; then
    run_cmd flutter build apk --release --split-per-abi
    local apk_dir="$ROOT_DIR/build/app/outputs/flutter-apk"
    if [[ "$DRY_RUN" -eq 1 ]]; then
      printf '[dry-run] copy split APKs from %q to %q\n' "$apk_dir" "$OUT_DIR"
    else
      local copied=0
      for apk in "$apk_dir"/app-*-release.apk; do
        [[ -f "$apk" ]] || continue
        local base
        base="$(basename "$apk")"
        cp -f "$apk" "$OUT_DIR/${APP_NAME}-${VERSION_NAME}-${base}"
        log "Android APK 产物: $OUT_DIR/${APP_NAME}-${VERSION_NAME}-${base}"
        copied=1
      done
      [[ "$copied" -eq 1 ]] || die "未在 $apk_dir 找到分包 APK 产物。"
    fi
  else
    run_cmd flutter build apk --release
    local apk_src="$ROOT_DIR/build/app/outputs/flutter-apk/app-release.apk"
    local apk_dst="$OUT_DIR/${APP_NAME}-${VERSION_NAME}-android.apk"
    if [[ "$DRY_RUN" -eq 1 ]]; then
      printf '[dry-run] cp %q %q\n' "$apk_src" "$apk_dst"
    else
      [[ -f "$apk_src" ]] || die "构建完成但未找到产物: $apk_src"
      cp -f "$apk_src" "$apk_dst"
      log "Android APK 产物: $apk_dst"
    fi
  fi
}

build_windows() {
  if [[ ! -d "$ROOT_DIR/windows" ]]; then
    die "当前仓库尚未包含 windows/ 原生工程（目前仅适配 macOS 与 Android，且 pubspec.yaml 中的 webview_flutter 尚无 Windows 端实现）。需先完成 Windows 适配并执行 'flutter create --platforms=windows .'。"
  fi

  case "$HOST_OS" in
    MINGW*|MSYS*|CYGWIN*)
      ;;
    *)
      die "Flutter 不支持在 $HOST_OS 上交叉编译 Windows Release 包。请在 Windows（Git Bash）或 Windows CI Runner 上运行此脚本。"
      ;;
  esac

  ensure_flutter
  prepare_project

  log "开始构建 Windows Release ($VERSION_FULL)..."
  run_cmd flutter build windows --release

  local win_release_dir=""
  for arch in x64 arm64; do
    if [[ -d "$ROOT_DIR/build/windows/$arch/runner/Release" ]]; then
      win_release_dir="$ROOT_DIR/build/windows/$arch/runner/Release"
      break
    fi
  done

  if [[ "$DRY_RUN" -eq 1 ]]; then
    printf '[dry-run] archive build/windows/<arch>/runner/Release -> %q\n' "$OUT_DIR/${APP_NAME}-${VERSION_NAME}-windows.zip"
    return
  fi

  [[ -n "$win_release_dir" ]] || die "构建完成但未找到 Windows Release 目录。"
  local zip_dst="$OUT_DIR/${APP_NAME}-${VERSION_NAME}-windows.zip"
  if command -v zip >/dev/null 2>&1; then
    (cd "$win_release_dir" && zip -qr "$zip_dst" .)
    log "Windows ZIP 产物: $zip_dst"
  elif command -v powershell.exe >/dev/null 2>&1; then
    powershell.exe -NoProfile -Command "Compress-Archive -Path '$win_release_dir\\*' -DestinationPath '$zip_dst' -Force"
    log "Windows ZIP 产物: $zip_dst"
  else
    log "Windows Release 目录: $win_release_dir（未找到 zip 或 powershell.exe，跳过压缩）"
  fi
}

log "目标平台: $PLATFORM | 版本: $VERSION_FULL | 宿主机: $HOST_OS"

case "$PLATFORM" in
  macos)
    build_macos
    ;;
  android)
    build_android
    ;;
  windows)
    build_windows
    ;;
esac
